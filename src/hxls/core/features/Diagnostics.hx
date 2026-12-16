package hxls.core.features;

import haxe.display.Protocol;
import hxls.core.Loop.Cancel;
import hxls.core.compiler.CompilerSession;
import hxls.core.util.Fields;
import hxls.core.workspace.Document;
import hxls.core.workspace.Uri;
import jsonrpc.CancellationToken;
import languageServerProtocol.Types;
import languageServerProtocol.protocol.Protocol;

/** The kinds of diagnostics the compiler tells, by their number. */
enum abstract DiagnosticKind(Int) from Int to Int {
    final UnusedImport = 0;
    final UnresolvedIdentifier = 1;
    final CompilerError = 2;
    final ReplaceableCode = 3;
    final ParserError = 4;
    final DeprecationWarning = 5;
    final InactiveBlock = 6;
    final MissingFields = 7;
}

/** A diagnostic that was published, with what the compiler told about it: what the code actions work from. */
typedef PublishedDiagnostic = {
    var diagnostic:Diagnostic;
    var kind:DiagnosticKind;
    var args:Null<Any>;
}

/**
 * Errors, warnings and hints of the open documents, asked to the
 * compiler when a document is opened or saved, and a moment after it
 * was changed, with its text as it is in the editor.
 */
class Diagnostics {

    public static inline final SortImportsUsingsTitle = "Sort imports/usings";

    public static inline final OrganizeImportsUsingsTitle = "Organize imports/usings";

    public static inline final RemoveUnusedImportUsingTitle = "Remove unused import/using";

    public static inline final RemoveAllUnusedImportsUsingsTitle = "Remove all unused imports/usings";

    public static inline final FixAllTitle = "Fix All";

    static inline final METHOD:String = 'display/diagnostics';

    final server:Server;

    /** What was published last for each uri that has something. */
    final published:Map<String, Array<PublishedDiagnostic>> = new Map();

    /** The request that waits or runs for each uri. */
    final pending:Map<String, {token:CancellationToken, cancelDelay:Null<Cancel>}> = new Map();

    public function new(server:Server) {
        this.server = server;
        server.documents.onOpen.push(document -> schedule(document, 0));
        server.documents.onSave.push(document -> schedule(document, 0));
        server.documents.onChange.push(document -> schedule(document, server.config.diagnosticsDelay));
        server.documents.onClose.push(document -> {
            cancel(document.uri.toString());
            clear(document.uri.toString());
        });
        server.compiler.onStateChange.push(() -> {
            // Once the compiler is ready, and again once its cache is, since everything it tells may have changed
            if (server.compiler.isReady()) refreshAll();
        });
    }

    /** Asks again for every open document. */
    public function refreshAll():Void {
        for (document in server.documents.all()) schedule(document, 0);
    }

    /** What was published last for a uri. */
    public function publishedFor(uri:String):Array<PublishedDiagnostic> {
        final found = published.get(Uri.normalize(uri));
        return found != null ? found : [];
    }

    /** What the compiler told with a diagnostic of a kind at a range of a document, or null. */
    public function getArguments<T>(uri:DocumentUri, kind:hxls.core.display.Diagnostic.DiagnosticKind<T>, range:Null<Range>):Null<T> {
        final wanted:Int = cast kind;
        for (item in publishedFor(uri.toString())) {
            if ((item.kind : Int) != wanted) continue;
            final at = item.diagnostic.range;
            if (range == null || (at.start.isEqual(range.start) && at.end.isEqual(range.end))) return cast item.args;
        }
        return null;
    }

    /** Everything that is published for a document, with what the compiler told for each. */
    public function getArgumentsMap(uri:DocumentUri):Array<PublishedDiagnostic> {
        return publishedFor(uri.toString());
    }

    function concerns(document:Document):Bool {
        return document.languageId == 'haxe' && document.path != null;
    }

    function cancel(uri:String):Void {
        final key = Uri.normalize(uri);
        final waiting = pending.get(key);
        if (waiting == null) return;
        pending.remove(key);
        final cancelDelay = waiting.cancelDelay;
        if (cancelDelay != null) cancelDelay();
        waiting.token.cancel();
    }

    function schedule(document:Document, delay:Float):Void {
        if (!concerns(document)) return;
        cancel(document.uri.toString());
        if (!server.config.user.enableDiagnostics) {
            clear(document.uri.toString());
            return;
        }
        final key = Uri.normalize(document.uri.toString());
        final entry = { token: new CancellationToken(), cancelDelay: (null : Null<Cancel>) };
        pending.set(key, entry);
        // Never right away: a document that is opened may be closed in the same breath (a preview)
        entry.cancelDelay = server.loop.delay(delay, () -> {
            entry.cancelDelay = null;
            request(document, entry.token);
        });
    }

    function request(document:Document, token:CancellationToken):Void {
        final compiler = server.compiler;
        final key = Uri.normalize(document.uri.toString());
        final path = document.path;
        // Not before the cache is built, nor while it cannot be: asked then, the compiler answers that
        // nothing is wrong and remembers it, and the build of the cache that follows tells no error
        // either, even one that stops every build (Haxe 4.3.7). They are asked again once it is built.
        if (path == null || !compiler.isReady() || !compiler.cacheBuilt || compiler.cacheFailed || !compiler.supports(METHOD)
            || server.config.displayArguments == null || server.documents.get(document.uri.toString()) != document) {
            if (pending.get(key) != null && pending.get(key).token == token) pending.remove(key);
            return;
        }
        final done = () -> {
            final waiting = pending.get(key);
            if (waiting != null && waiting.token == token) pending.remove(key);
        };
        compiler.call(new HaxeRequestMethod<Any, Response<Any>>(METHOD), { file: path, contents: document.text }, { token: token, priority: Background, file: { path: path, revision: document.revision } },
            result -> {
                done();
                if (token.canceled) return;
                handleReply(document, result);
            }, error -> {
                done();
                if (error.cancelled || token.canceled) return;
                handleError(document, error.message);
            });
    }

    function handleReply(document:Document, result:Null<Any>):Void {
        final sent:Map<String, Bool> = new Map();
        // Not `Std.isOfType(result, Array)`: next to the types of the protocol, `Array` and `String` are kinds of symbols
        final told = Fields.asArray(result);
        final entries:Array<Any> = told != null ? told : [];
        for (entry in entries) {
            final file = Fields.string(entry, 'file');
            if (file == null) continue;
            final uri = Uri.fromPath(file);
            final open = server.documents.get(uri);
            if (open == null && !inWorkspace(file)) continue;
            final told = Fields.array(entry, 'diagnostics');
            final list:Array<PublishedDiagnostic> = [];
            for (raw in relevant(told != null ? told : [])) list.push(convert(raw, open));
            publish(uri, list);
            sent.set(uri, true);
        }
        final own = Uri.normalize(document.uri.toString());
        if (!sent.exists(own)) clear(own);
    }

    /** Whether a file is one of the project, and not one of a library it uses. */
    function inWorkspace(path:String):Bool {
        final root = server.config.workspacePath;
        if (root == null) return false;
        final normal = StringTools.replace(path, '\\', '/').toLowerCase();
        var prefix = StringTools.replace(root, '\\', '/').toLowerCase();
        if (!StringTools.endsWith(prefix, '/')) prefix += '/';
        return StringTools.startsWith(normal, prefix);
    }

    /** Leaves out the diagnostics that would mislead next to the others. */
    static function relevant(diagnostics:Array<Any>):Array<Any> {
        // While something does not parse, what the typer says of the rest is noise
        var parserErrors = false;
        for (d in diagnostics) {
            if (Fields.int(d, 'kind', -1) == ParserError && Fields.string(d, 'args') != 'Missing ;') parserErrors = true;
        }
        if (parserErrors) {
            diagnostics = diagnostics.filter(d -> {
                final kind = Fields.int(d, 'kind', -1);
                return kind != CompilerError && kind != UnresolvedIdentifier;
            });
        }
        // An import is not known to be unused while the code that may use it does not compile
        var compilerErrors = false;
        for (d in diagnostics) {
            if (Fields.int(d, 'kind', -1) == CompilerError) compilerErrors = true;
        }
        if (compilerErrors) diagnostics = diagnostics.filter(d -> Fields.int(d, 'kind', -1) != UnusedImport);
        // An inactive block inside another one says nothing more
        final blocks = diagnostics.filter(d -> Fields.int(d, 'kind', -1) == InactiveBlock && Fields.get(d, 'range') != null);
        if (blocks.length > 1) {
            diagnostics = diagnostics.filter(a -> {
                if (!blocks.contains(a)) return true;
                final inner:Range = Fields.get(a, 'range');
                for (b in blocks) {
                    if (b == a) continue;
                    final outer:Range = Fields.get(b, 'range');
                    if (contains(outer, inner)) return false;
                }
                return true;
            });
        }
        return diagnostics;
    }

    static function contains(outer:Range, inner:Range):Bool {
        return before(outer.start, inner.start) && before(inner.end, outer.end)
            && !(same(outer.start, inner.start) && same(outer.end, inner.end));
    }

    static inline function before(a:Position, b:Position):Bool {
        return a.line < b.line || (a.line == b.line && a.character <= b.character);
    }

    static inline function same(a:Position, b:Position):Bool {
        return a.line == b.line && a.character == b.character;
    }

    function convert(raw:Any, document:Null<Document>):PublishedDiagnostic {
        final kind:DiagnosticKind = Fields.int(raw, 'kind', CompilerError);
        final told:Null<Range> = Fields.get(raw, 'range');
        // The protocol wants a range, the compiler does not always have one
        var range:Range = told != null ? told : { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } };
        if (document != null) range = document.fromCompilerRange(range);
        final args = Fields.get(raw, 'args');
        final diagnostic:Diagnostic = {
            range: range,
            severity: cast Fields.int(raw, 'severity', 1),
            source: 'haxe',
            message: message(kind, args, document, range)
        };
        final code = Fields.string(raw, 'code');
        if (code != null) diagnostic.code = code;
        final related = Fields.array(raw, 'relatedInformation');
        if (related != null && related.length > 0) {
            final list:Array<DiagnosticRelatedInformation> = [];
            for (item in related) {
                final file = Fields.string(Fields.get(item, 'location'), 'file');
                final at:Null<Range> = Fields.path(item, ['location', 'range']);
                if (file == null || at == null) continue;
                list.push({
                    location: { uri: new DocumentUri(Uri.fromPath(file)), range: at },
                    message: indent(Fields.string(item, 'message', ''), Fields.int(item, 'depth', 0))
                });
            }
            if (list.length > 0) diagnostic.relatedInformation = list;
        }
        if (kind == ReplaceableCode || kind == UnusedImport || kind == InactiveBlock || diagnostic.message.indexOf('has no effect') != -1) {
            diagnostic.severity = DiagnosticSeverity.Hint;
            diagnostic.tags = [DiagnosticTag.Unnecessary];
        }
        if (diagnostic.message == 'This case is unused') diagnostic.tags = [DiagnosticTag.Unnecessary];
        if (kind == DeprecationWarning) diagnostic.tags = [DiagnosticTag.Deprecated];
        diagnostic.data = { kind: (kind : Int) };
        return { diagnostic: diagnostic, kind: kind, args: args };
    }

    static function message(kind:DiagnosticKind, args:Null<Any>, document:Null<Document>, range:Range):String {
        return switch kind {
            case UnusedImport: 'Unused import/using';
            case UnresolvedIdentifier: document != null ? 'Unknown identifier : ' + document.textIn(range) : 'Unknown identifier';
            case ReplaceableCode: Fields.string(args, 'description', 'Unused code');
            case InactiveBlock: 'Inactive conditional compilation block';
            case MissingFields:
                final causes:Array<String> = [];
                final entries = Fields.array(args, 'entries');
                if (entries != null) {
                    for (entry in entries) {
                        final cause = Fields.get(entry, 'cause');
                        final name = switch Fields.string(cause, 'kind') {
                            case 'AbstractParent' | 'ImplementedInterface': Fields.string(Fields.path(cause, ['args', 'parent', 'path']), 'typeName', 'this');
                            case 'PropertyAccessor': Fields.string(Fields.path(cause, ['args', 'property']), 'name', 'this');
                            case _: 'this';
                        }
                        if (name != null && !causes.contains(name)) causes.push(name);
                    }
                }
                'Missing fields for ' + (causes.length > 0 ? causes.join(', ') : 'this');
            case _:
                final text = Fields.asString(args);
                text != null ? StringTools.trim(text) : 'Error';
        }
    }

    static function indent(message:String, depth:Int):String {
        if (StringTools.startsWith(message, '... ')) {
            message = message.substr(4);
            depth++;
        }
        if (depth < 2) return message;
        final out = new StringBuf();
        for (_ in 1...depth) out.add('⋅⋅⋅');
        out.add(' ');
        out.add(message);
        return out.toString();
    }

    /** The compiler answered with an error instead of diagnostics: shown where it says, when that is in the document. */
    function handleError(document:Document, error:String):Void {
        server.log('Diagnostics of ${document.uri} failed: $error');
        final matcher = ~/(.+):(\d+): (?:lines \d+-(\d+)|character(?:s (\d+)-| )(\d+)) : (?:(Warning) : )?(.*)/;
        if (matcher.match(error)) {
            final file = matcher.matched(1);
            final line = Std.parseInt(matcher.matched(2));
            if (line != null && Uri.fromPath(absolute(file)) == Uri.normalize(document.uri.toString())) {
                final endLine = matcher.matched(3) != null ? Std.parseInt(matcher.matched(3)) : line;
                final from = matcher.matched(4) != null ? Std.parseInt(matcher.matched(4)) : null;
                final to = matcher.matched(5) != null ? Std.parseInt(matcher.matched(5)) : null;
                final range:Range = {
                    start: { line: line - 1, character: from != null ? from - 1 : 0 },
                    end: { line: (endLine != null ? endLine : line) - 1, character: to != null ? to - 1 : 0 }
                };
                final diagnostic:Diagnostic = {
                    range: document.fromCompilerRange(range),
                    severity: matcher.matched(6) != null ? DiagnosticSeverity.Warning : DiagnosticSeverity.Error,
                    source: 'haxe',
                    message: matcher.matched(7)
                };
                publish(document.uri.toString(), [{ diagnostic: diagnostic, kind: CompilerError, args: error }]);
                return;
            }
        }
        clear(document.uri.toString());
    }

    function absolute(file:String):String {
        if (haxe.io.Path.isAbsolute(file)) return file;
        final root = server.config.workspacePath;
        return root != null ? haxe.io.Path.join([root, file]) : file;
    }

    function publish(uri:String, list:Array<PublishedDiagnostic>):Void {
        final key = Uri.normalize(uri);
        if (list.length == 0) {
            clear(key);
            return;
        }
        published.set(key, list);
        server.protocol.sendNotification(PublishDiagnosticsNotification.type, { uri: new DocumentUri(key), diagnostics: [for (item in list) item.diagnostic] });
    }

    function clear(uri:String):Void {
        final key = Uri.normalize(uri);
        if (!published.remove(key)) return;
        server.protocol.sendNotification(PublishDiagnosticsNotification.type, { uri: new DocumentUri(key), diagnostics: [] });
    }

}
