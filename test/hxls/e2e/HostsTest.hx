package hxls.e2e;

import hxls.core.util.Fields;
import hxls.core.workspace.Uri;
import jsonrpc.Types;
import support.Session;
import utest.Assert;
import utest.Async;

/** The server as a library: on a thread of its own, and sliced on the loop of its host. With a real compiler. */
class HostsTest extends utest.Test {

    static inline final BROKEN:String = 'class Main {\n    static function main() {\n        final n:Int = nope;\n    }\n}\n';

    static function root():String {
        return haxe.io.Path.join([Sys.getCwd(), 'test/fixture/simple']);
    }

    /** What a client sends to get diagnostics of a text that is not on the disk. */
    static function script():Array<Message> {
        final uri = Uri.fromPath(haxe.io.Path.join([root(), 'src/Main.hx']));
        final initialize:RequestMessage = {
            jsonrpc: '2.0',
            id: 1,
            method: 'initialize',
            params: {
                processId: null,
                rootUri: Uri.fromPath(root()),
                capabilities: {},
                initializationOptions: { displayServerConfig: { path: Session.haxePath() }, displayArguments: ['build.hxml'] }
            }
        };
        final initialized:NotificationMessage = { jsonrpc: '2.0', method: 'initialized', params: {} };
        final open:NotificationMessage = {
            jsonrpc: '2.0',
            method: 'textDocument/didOpen',
            params: { textDocument: { uri: uri, languageId: 'haxe', version: 1, text: BROKEN } }
        };
        return [initialize, initialized, open];
    }

    static function hasDiagnostics(received:Array<Message>):Bool {
        for (message in received) {
            if (Reflect.field(message, 'method') != 'textDocument/publishDiagnostics') continue;
            final diagnostics = Fields.array(Reflect.field(message, 'params'), 'diagnostics');
            if (diagnostics != null && diagnostics.length > 0) return true;
        }
        return false;
    }

    #if (target.threaded && sys)
    function testOnAThread() {
        final host = new hxls.host.ThreadHost();
        final received:Array<Message> = [];
        var wakes = 0;
        host.onMessage = message -> received.push(message);
        // Called on the thread of the server: only counted here, the test polls
        host.onWake = () -> wakes++;
        final messages = script();
        final sent = messages[0];
        for (message in messages) host.send(message);
        // What was sent is a copy: changing the original afterwards changes nothing
        Reflect.setField(sent, 'method', 'changed');
        final start = haxe.Timer.stamp();
        while (!hasDiagnostics(received) && haxe.Timer.stamp() - start < 60) {
            host.flush();
            Sys.sleep(0.005);
        }
        Assert.isTrue(hasDiagnostics(received), 'diagnostics came from the thread');
        Assert.isTrue(wakes > 0);
        Assert.isTrue(host.isRunning());
        host.dispose();
        Assert.isFalse(host.isRunning(), 'the thread ended with the host');
    }
    #end

    @:timeout(120000)
    function testSliced(async:Async) {
        #if nodejs
        final now = () -> js.lib.Date.now() / 1000;
        final host = new hxls.host.SlicedHost(now, loop -> new hxls.backend.node.NodeBackend(loop));
        #else
        final now = haxe.Timer.stamp;
        final host = new hxls.host.SlicedHost(now, loop -> new hxls.backend.sys.SysBackend(loop));
        #end
        final received:Array<Message> = [];
        var wakes = 0;
        host.onMessage = message -> received.push(message);
        host.onWake = () -> wakes++;
        for (message in script()) host.send(message);
        Assert.equals(1, wakes, 'the host is woken once for what was sent before a tick');
        final start = now();
        final finish = () -> {
            Assert.isTrue(hasDiagnostics(received), 'diagnostics came from the slices');
            host.dispose();
            async.done();
        };
        #if nodejs
        var turn:() -> Void = () -> {};
        turn = () -> {
            host.tick();
            if (hasDiagnostics(received) || now() - start > 60) finish();
            else js.Node.setTimeout(turn, 2);
        };
        turn();
        #else
        while (!hasDiagnostics(received) && now() - start < 60) {
            host.tick();
            Sys.sleep(0.002);
        }
        finish();
        #end
    }

}
