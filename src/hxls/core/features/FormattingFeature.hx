package hxls.core.features;

import formatter.Formatter;
import formatter.codedata.FormatterInputData.FormatterInputRange;
import formatter.config.Config as FormatterConfig;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;

/**
 * Formats a document, or a range of it, with the formatter of Haxe and
 * the `hxformat.json` that is the closest above the file.
 */
class FormattingFeature {

    static inline final CONFIG_FILE:String = 'hxformat.json';

    final server:Server;

    /** The settings that were read last for the files of each folder. */
    final known:Map<String, FormatterConfig> = new Map();

    /** The folders whose files have an `hxformat.json` above them. */
    final configured:Map<String, Bool> = new Map();

    public function new(server:Server) {
        this.server = server;
        // Read ahead: what formats a piece of code right away (a code action) finds the settings of an open document
        server.documents.onOpen.push(document -> if (document.path != null) loadConfig(document.path, _ -> {}));
        server.documents.onSave.push(document -> if (document.path != null) loadConfig(document.path, _ -> {}));
        server.protocol.onRequest(DocumentFormattingRequest.type,
            (params, token, resolve, reject) -> format(params.textDocument.uri, null, params.options, resolve, reject));
        server.protocol.onRequest(DocumentRangeFormattingRequest.type,
            (params, token, resolve, reject) -> format(params.textDocument.uri, params.range, params.options, resolve, reject));
    }

    /**
     * The settings of the formatter for a file: the first `hxformat.json`
     * found in its folder or in a folder above, the defaults when there is none.
     */
    public function loadConfig(path:Null<String>, then:(config:FormatterConfig) -> Void):Void {
        final config = new FormatterConfig();
        if (path == null) {
            then(config);
            return;
        }
        var folder = haxe.io.Path.directory(path.replace('\\', '/'));
        final asked = folder;
        configured.remove(asked);
        final found = then;
        then = result -> {
            known.set(asked, result);
            found(result);
        };
        var look:() -> Void = () -> {};
        look = () -> {
            final file = folder + '/' + CONFIG_FILE;
            server.backend.fileSystem.readText(file, text -> {
                if (text != null) {
                    configured.set(asked, true);
                    try {
                        config.readConfigFromString(text, file);
                    }
                    catch (e:haxe.Exception) {
                        server.log('$file could not be read: ${e.message}');
                    }
                    then(config);
                    return;
                }
                final parent = haxe.io.Path.directory(folder);
                if (parent == folder || parent == '' || folder == '/') {
                    then(config);
                    return;
                }
                folder = parent;
                look();
            });
        };
        look();
    }

    /** The settings last read for a file, without waiting: the defaults when they were never read. */
    public function configFor(path:Null<String>):FormatterConfig {
        if (path != null) {
            final config = known.get(haxe.io.Path.directory(path.replace('\\', '/')));
            if (config != null) return config;
        }
        return new FormatterConfig();
    }

    /** Whether the settings of a file come from an `hxformat.json`, as last read. */
    function isConfigured(path:Null<String>):Bool {
        return path != null && configured.exists(haxe.io.Path.directory(path.replace('\\', '/')));
    }

    function format(uri:DocumentUri, range:Null<Range>, options:Null<languageServerProtocol.Types.FormattingOptions>, resolve:Array<TextEdit>->Void,
            reject:ResponseError<NoData>->Void):Void {
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            reject.noFittingDocument(uri);
            return;
        }
        final path = doc.path != null ? doc.path : server.config.workspacePath;
        final revision = doc.revision;
        loadConfig(path, config -> {
            // The settings came later: the answer is for the text that was asked about
            if (doc.revision != revision) {
                reject(new ResponseError(jsonrpc.Types.ErrorCodes.ContentModified, 'The document changed'));
                return;
            }
            final tokens = doc.tokens;
            if (tokens == null) {
                reject.noTokens();
                return;
            }
            // A project that says nothing about formatting keeps the indentation of its editor, not the one of the formatter
            if (options != null && !isConfigured(path)) {
                final size = options.tabSize > 0 ? options.tabSize : 4;
                config.indentation.tabWidth = size;
                config.indentation.character = options.insertSpaces ? StringTools.rpad('', ' ', size) : 'tab';
            }
            var inputRange:Null<FormatterInputRange> = null;
            var replaced:Range = { start: { line: 0, character: 0 }, end: doc.positionAt(doc.text.length) };
            if (range != null) {
                // Whole lines, counted in bytes as the formatter counts
                replaced = { start: { line: range.start.line, character: 0 }, end: range.end };
                inputRange = { startPos: doc.toByteOffset(doc.offsetAt(replaced.start)), endPos: doc.toByteOffset(doc.offsetAt(replaced.end)) };
            }
            final origin = doc.path != null ? SourceFile(doc.path) : Snippet;
            var result:Result;
            try {
                result = Formatter.format(Tokens(tokens.list, tokens.tree, tokens.bytes, origin), config, null, null, inputRange);
            }
            catch (e:haxe.Exception) {
                reject(ResponseError.internalError('The formatter failed: ${e.message}'));
                return;
            }
            switch result {
                case Success(formatted):
                    resolve(doc.textIn(replaced) != formatted ? [{ range: replaced, newText: formatted }] : []);
                case Failure(message):
                    reject(ResponseError.internalError(message));
                case Disabled:
                    reject(ResponseError.internalError('Formatting is disabled for this file'));
            }
        });
    }

}
