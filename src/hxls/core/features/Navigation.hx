package hxls.core.features;

import haxe.display.Display;
import haxe.display.Protocol;
import hxls.core.features.Locations;
import hxls.core.util.Fields;
import hxls.core.workspace.Uri;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.ErrorCodes;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types;
import languageServerProtocol.protocol.Implementation;
import languageServerProtocol.protocol.TypeDefinition;

/**
 * Going from a name to what it names and back: definition, type
 * definition, implementations, references, and renaming, which is the
 * definition and the references written again.
 */
class Navigation {

    static final identifier = ~/^[A-Za-z_][A-Za-z0-9_]*$/;

    static final keywords = [
        'abstract', 'break', 'case', 'cast', 'catch', 'class', 'continue', 'default', 'do', 'dynamic', 'else', 'enum', 'extends', 'extern', 'false', 'final',
        'for', 'function', 'if', 'implements', 'import', 'in', 'inline', 'interface', 'macro', 'new', 'null', 'operator', 'overload', 'override', 'package',
        'private', 'public', 'return', 'static', 'super', 'switch', 'this', 'throw', 'true', 'try', 'typedef', 'untyped', 'using', 'var', 'while'
    ];

    final server:Server;

    public function new(server:Server) {
        this.server = server;
        final protocol = server.protocol;
        protocol.onRequest(DefinitionRequest.type, onGotoDefinition);
        protocol.onRequest(TypeDefinitionRequest.type, onTypeDefinition);
        protocol.onRequest(ImplementationRequest.type, onImplementation);
        protocol.onRequest(ReferencesRequest.type, onFindReferences);
        protocol.onRequest(PrepareRenameRequest.type, onPrepareRename);
        protocol.onRequest(RenameRequest.type, onRename);
    }

    /** Asks the compiler for the places a method tells for a position of an open document. */
    function ask(method:String, uri:DocumentUri, position:Position, extra:Null<{}>, token:Null<CancellationToken>, reject:ResponseError<NoData>->Void,
            then:(document:Document, resolved:Array<ResolvedLocation>) -> Void):Void {
        final document = server.documents.getHaxe(uri);
        if (document == null || !uri.isFile()) {
            reject.noFittingDocument(uri);
            return;
        }
        final params:{} = { file: uri.toFsPath(), contents: document.text, offset: document.toCompilerOffset(document.offsetAt(position)) };
        if (extra != null) {
            for (field in Reflect.fields(extra)) Reflect.setField(params, field, Reflect.field(extra, field));
        }
        server.callHaxe(new HaxeRequestMethod<Any, Response<Any>>(method), params, token, result -> {
            final told = Fields.asArray(result);
            final locations:Array<CompilerLocation> = told != null ? cast told.filter(item -> item != null) : [];
            Locations.resolve(server, locations, resolved -> then(document, resolved));
        }, reject.handler());
    }

    public function onGotoDefinition(params:TextDocumentPositionParams, token:CancellationToken, resolve:Array<DefinitionLink>->Void, reject:ResponseError<NoData>->Void) {
        ask(DisplayMethods.GotoDefinition, params.textDocument.uri, params.position, null, token, reject, (document, resolved) -> {
            final name = nameAt(document, params.position);
            resolve([for (location in resolved) link(name != null ? atDeclaration(location, name.text) : location)]);
        });
    }

    /**
     * The compiler tells the start of the file for a type that is named in
     * an import (`import pack.Type`): the place of the declaration of the
     * type in that file is told instead, when the file declares a type of
     * that name. Any other place is left as it is.
     */
    static function atDeclaration(location:ResolvedLocation, name:String):ResolvedLocation {
        final range = location.range;
        final document = location.document;
        if (document == null || range.start.line != 0 || range.start.character != 0 || range.end.line != 0 || range.end.character != 0) return location;
        final declaration = new EReg('^[ \\t]*(?:(?:private|extern|final|abstract|enum)[ \\t]+)*(?:class|interface|enum|abstract|typedef)[ \\t]+(' + name + ')\\b', 'm');
        if (!declaration.match(document.text)) return location;
        final at = declaration.matchedPos();
        final start = at.pos + at.len - name.length;
        return { uri: location.uri, range: document.rangeAt(start, start + name.length), document: document };
    }

    function onTypeDefinition(params:TextDocumentPositionParams, token:CancellationToken, resolve:Array<DefinitionLink>->Void,
            reject:ResponseError<NoData>->Void) {
        ask(DisplayMethods.GotoTypeDefinition, params.textDocument.uri, params.position, null, token, reject, (_, resolved) -> resolve(resolved.map(link)));
    }

    function onImplementation(params:TextDocumentPositionParams, token:CancellationToken, resolve:Array<Location>->Void, reject:ResponseError<NoData>->Void) {
        ask(DisplayMethods.GotoImplementation, params.textDocument.uri, params.position, null, token, reject,
            (_, resolved) -> resolve(resolved.map(location -> ({ uri: location.uri, range: location.range } : Location))));
    }

    public function onFindReferences(params:ReferenceParams, token:CancellationToken, resolve:Array<Location>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        ask(DisplayMethods.FindReferences, uri, params.position, { kind: 'withBaseAndDescendants' }, token, reject, (_, references) -> {
            final result = references.map(location -> ({ uri: location.uri, range: location.range } : Location));
            if (params.context == null || !params.context.includeDeclaration) {
                resolve(result);
                return;
            }
            // The compiler leaves the declaration out of the references
            ask(DisplayMethods.GotoDefinition, uri, params.position, null, token, reject, (_, definitions) -> {
                for (definition in definitions) {
                    if (!has(result, definition.uri, definition.range)) result.unshift({ uri: definition.uri, range: definition.range });
                }
                resolve(result);
            });
        });
    }

    static function has(locations:Array<Location>, uri:DocumentUri, range:Range):Bool {
        for (location in locations) {
            if (location.uri.toString() == uri.toString() && location.range.start.isEqual(range.start) && location.range.end.isEqual(range.end)) return true;
        }
        return false;
    }

    /** A place, with the whole declaration it is the name of when the tokens of its file tell it. */
    function link(location:ResolvedLocation):DefinitionLink {
        var whole = location.range;
        final document = location.document;
        final tokens = document != null ? document.tokens : null;
        if (document != null && tokens != null) {
            final token = tokens.getTokenAtOffset(document.offsetAt(location.range.start));
            final parent = token != null ? token.parent : null;
            if (parent != null && parent.pos != null) {
                final pos = tokens.getTreePos(parent);
                if (pos != null) whole = document.rangeAt(pos.min, pos.max);
            }
        }
        // The range that is selected has to be inside the one that is shown
        if (!whole.contains(location.range)) whole = location.range;
        return { targetUri: location.uri, targetRange: whole, targetSelectionRange: location.range };
    }

    /** The name at a position of a document: its range and its text, or null when the position is not on a name. */
    static function nameAt(document:Document, position:Position):Null<{range:Range, text:String}> {
        final line = document.lineAt(position.line);
        final isPart = (c:Null<Int>) -> c != null
            && ((c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '_'.code);
        var start = position.character;
        if (start > line.length) start = line.length;
        var end = start;
        while (start > 0 && isPart(line.charCodeAt(start - 1))) start--;
        while (end < line.length && isPart(line.charCodeAt(end))) end++;
        if (start == end) return null;
        final text = line.substring(start, end);
        if (!identifier.match(text)) return null;
        return { range: { start: { line: position.line, character: start }, end: { line: position.line, character: end } }, text: text };
    }

    function onPrepareRename(params:PrepareRenameParams, token:CancellationToken, resolve:Null<PrepareRenameResult>->Void, reject:ResponseError<NoData>->Void) {
        final document = server.documents.getHaxe(params.textDocument.uri);
        if (document == null) {
            reject.noFittingDocument(params.textDocument.uri);
            return;
        }
        final name = nameAt(document, params.position);
        if (name == null || keywords.contains(name.text)) {
            reject(new ResponseError(ErrorCodes.InvalidRequest, 'There is nothing to rename here'));
            return;
        }
        final result:{range:Range, placeholder:String} = { range: name.range, placeholder: name.text };
        resolve(result);
    }

    function onRename(params:RenameParams, token:CancellationToken, resolve:Null<WorkspaceEdit>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final document = server.documents.getHaxe(uri);
        if (document == null) {
            reject.noFittingDocument(uri);
            return;
        }
        final name = nameAt(document, params.position);
        if (name == null || keywords.contains(name.text)) {
            reject(new ResponseError(ErrorCodes.InvalidRequest, 'There is nothing to rename here'));
            return;
        }
        final newName = params.newName;
        if (!identifier.match(newName) || keywords.contains(newName)) {
            reject(new ResponseError(ErrorCodes.InvalidParams, '"$newName" is not a name of Haxe'));
            return;
        }
        final old = name.text;
        ask(DisplayMethods.GotoDefinition, uri, params.position, null, token, reject, (_, definitions) -> {
            ask(DisplayMethods.FindReferences, uri, params.position, { kind: 'withBaseAndDescendants' }, token, reject, (_, references) -> {
                final byUri:Map<String, Array<TextEdit>> = new Map();
                var count = 0;
                var skipped = 0;
                final add = (location:ResolvedLocation) -> {
                    final target = location.document;
                    // Only where the old name is really written: the compiler also tells places that use it without naming it
                    if (target == null || target.textIn(location.range) != old) {
                        skipped++;
                        return;
                    }
                    final key = location.uri.toString();
                    var edits = byUri.get(key);
                    if (edits == null) {
                        edits = [];
                        byUri.set(key, edits);
                    }
                    for (edit in edits) {
                        if (edit.range.start.isEqual(location.range.start)) return;
                    }
                    edits.push({ range: location.range, newText: newName });
                    count++;
                };
                for (location in definitions) add(location);
                for (location in references) add(location);
                // The place the rename was asked from is one of them, whatever the compiler told
                add({ uri: uri, range: name.range, document: document });
                if (count == 0) {
                    reject(new ResponseError(ErrorCodes.RequestFailed, 'Nothing that can be renamed was found for "$old"'));
                    return;
                }
                final changes:haxe.DynamicAccess<Array<TextEdit>> = {};
                for (key => edits in byUri) changes.set(key, edits);
                final edit:WorkspaceEdit = { changes: changes };
                // A type that gives its name to its file takes the file along, when the client can rename files
                final file = renamedFile(definitions, old, newName);
                if (file != null && canRenameFiles()) {
                    final operations:Array<Any> = [];
                    for (key => edits in byUri) {
                        operations.push({ textDocument: { uri: key, version: null }, edits: edits });
                    }
                    operations.push({ kind: 'rename', oldUri: file.from, newUri: file.to });
                    final withFile:Any = { documentChanges: operations };
                    resolve(withFile);
                    return;
                }
                resolve(edit);
            });
        });
    }

    function canRenameFiles():Bool {
        final operations = Fields.strings(Fields.path(server.clientCapabilities, ['workspace', 'workspaceEdit']), 'resourceOperations');
        final documentChanges = Fields.path(server.clientCapabilities, ['workspace', 'workspaceEdit', 'documentChanges']);
        return operations != null && operations.contains('rename') && documentChanges == true;
    }

    /** The uri of the file to rename with a type, and its new uri, when what is renamed is the type its module is named after. */
    function renamedFile(definitions:Array<ResolvedLocation>, old:String, newName:String):Null<{from:String, to:String}> {
        for (definition in definitions) {
            final document = definition.document;
            final path = Uri.toPath(definition.uri.toString());
            if (document == null || path == null) continue;
            final normal = path.replace('\\', '/');
            if (haxe.io.Path.withoutDirectory(normal) != old + '.hx') continue;
            final tokens = document.tokens;
            if (tokens == null) continue;
            final token = tokens.getTokenAtOffset(document.offsetAt(definition.range.start));
            final parent = token != null ? token.parent : null;
            if (parent == null) continue;
            final isType = switch parent.tok {
                case Kwd(KwdClass) | Kwd(KwdInterface) | Kwd(KwdEnum) | Kwd(KwdAbstract) | Kwd(KwdTypedef): true;
                case _: false;
            }
            if (!isType) continue;
            final folder = haxe.io.Path.directory(normal);
            return { from: definition.uri.toString(), to: Uri.fromPath(folder + '/' + newName + '.hx') };
        }
        return null;
    }

}
