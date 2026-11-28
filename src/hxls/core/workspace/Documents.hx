package hxls.core.workspace;

import languageServerProtocol.Types;
import languageServerProtocol.protocol.Protocol;

/** The documents the client has open, by uri. */
class Documents {

    final byUri:Map<String, Document> = new Map();

    public var onOpen:Array<(document:Document) -> Void> = [];

    public var onChange:Array<(document:Document) -> Void> = [];

    public var onClose:Array<(document:Document) -> Void> = [];

    public var onSave:Array<(document:Document) -> Void> = [];

    public function new() {}

    public function get(uri:String):Null<Document> {
        final found = byUri.get(uri);
        return found != null ? found : byUri.get(Uri.normalize(uri));
    }

    /** The open document of a uri when it is a Haxe one. */
    public function getHaxe(uri:DocumentUri):Null<Document> {
        final found = get(uri.toString());
        return found != null && found.languageId == 'haxe' ? found : null;
    }

    /** The open document of a uri when it is an hxml one. */
    public function getHxml(uri:DocumentUri):Null<Document> {
        final found = get(uri.toString());
        return found != null && (found.languageId == 'hxml' || Uri.hasExtension(uri.toString(), 'hxml')) ? found : null;
    }

    /** The open document of a file, when there is one. */
    public function getByPath(path:String):Null<Document> {
        return byUri.get(Uri.fromPath(path));
    }

    public function all():Array<Document> {
        return [for (document in byUri) document];
    }

    public function didOpen(params:DidOpenTextDocumentParams):Void {
        final item = params.textDocument;
        final document = new Document(item.uri, item.languageId, item.version, item.text);
        byUri.set(Uri.normalize(item.uri.toString()), document);
        for (listener in onOpen.copy()) listener(document);
    }

    public function didChange(params:DidChangeTextDocumentParams):Void {
        final document = get(params.textDocument.uri.toString());
        if (document == null) return;
        document.update(params.contentChanges, params.textDocument.version);
        for (listener in onChange.copy()) listener(document);
    }

    public function didClose(params:DidCloseTextDocumentParams):Void {
        final key = Uri.normalize(params.textDocument.uri.toString());
        final document = byUri.get(key);
        if (document == null) return;
        byUri.remove(key);
        for (listener in onClose.copy()) listener(document);
    }

    public function didSave(params:DidSaveTextDocumentParams):Void {
        final document = get(params.textDocument.uri.toString());
        if (document == null) return;
        for (listener in onSave.copy()) listener(document);
    }

}
