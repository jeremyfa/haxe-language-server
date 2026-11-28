package hxls.core.compiler;

import haxe.display.Protocol.HaxeRequestMethod;
import haxe.display.Protocol.Response;
import hxls.core.workspace.Document;
import jsonrpc.CancellationTokenSource;

private typedef Entry = {
    var revision:Int;
    var done:Bool;
    var value:Null<Any>;
    var waiting:Array<(value:Null<Any>) -> Void>;
    var source:CancellationTokenSource;
}

/**
 * What a method of the compiler tells of a whole file, asked once for
 * each text of a document: the requests of the client that come for the
 * same text share one answer, and an answer still awaited for an older
 * text is given up.
 */
class FileAnswers {

    final server:Server;
    final method:String;
    final entries:Map<String, Entry> = [];

    public function new(server:Server, method:String) {
        this.server = server;
        this.method = method;
        server.documents.onClose.push(document -> forget(document));
    }

    /** Whether the compiler that runs has the method. */
    public function supported():Bool {
        return server.compiler.isReady() && server.compiler.supports(method);
    }

    /** The answer for the text the document has now, null when the compiler gave none. */
    public function get(document:Document, then:(value:Null<Any>) -> Void):Void {
        final path = document.path;
        if (path == null || !supported()) {
            then(null);
            return;
        }
        final key:String = document.uri.toString();
        var entry = entries.get(key);
        if (entry != null && entry.revision == document.revision) {
            if (entry.done) then(entry.value);
            else entry.waiting.push(then);
            return;
        }
        if (entry != null && !entry.done) {
            entry.source.cancel();
            settle(entry, null);
        }
        final asked:Entry = { revision: document.revision, done: false, value: null, waiting: [then], source: new CancellationTokenSource() };
        entry = asked;
        entries.set(key, asked);
        server.compiler.call(new HaxeRequestMethod<Any, Response<Any>>(method), { file: path, contents: document.text },
            { token: asked.source.token, priority: Normal, file: { path: path, revision: document.revision } }, result -> settle(asked, result), _ -> {
                // Nothing is kept of a failure: the next request asks again
                if (entries.get(key) == asked) entries.remove(key);
                settle(asked, null);
            });
    }

    public function forget(document:Document):Void {
        final key:String = document.uri.toString();
        final entry = entries.get(key);
        if (entry == null) return;
        entries.remove(key);
        if (!entry.done) {
            entry.source.cancel();
            settle(entry, null);
        }
    }

    function settle(entry:Entry, value:Null<Any>):Void {
        if (entry.done) return;
        entry.done = true;
        entry.value = value;
        final waiting = entry.waiting;
        entry.waiting = [];
        for (then in waiting) then(value);
    }

}
