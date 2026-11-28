package support;

import hxls.backend.Backend;
import hxls.core.Loop;
import hxls.core.Server;
import hxls.core.workspace.Uri;
import jsonrpc.Types;

/**
 * A server with the real backend of the target and a client played by
 * the test: what a test of the whole needs, a real compiler included.
 */
class Session {

    public final loop:Loop;

    public final backend:Backend;

    public final server:Server;

    /** Everything the server sent, in order. */
    public final sent:Array<Message> = [];

    /** The folder of the project the session works on. */
    public final root:String;

    /** What the client of the test tells it can do. */
    public var capabilities:Any = {};

    var nextId:Int = 1;

    final responses:Map<Int, (response:ResponseMessage) -> Void> = new Map();

    public function new(fixture:String) {
        root = haxe.io.Path.join([Sys.getCwd(), 'test/fixture', fixture]);
        #if nodejs
        loop = new Loop(() -> js.lib.Date.now() / 1000);
        new hxls.host.NodeLoop(loop);
        backend = new hxls.backend.node.NodeBackend(loop);
        #else
        loop = new Loop(haxe.Timer.stamp);
        backend = new hxls.backend.sys.SysBackend(loop);
        #end
        server = new Server(backend, loop);
        server.onMessage = message -> {
            sent.push(message);
            if (Sys.getEnv('HXLS_TEST_VERBOSE') != null) Sys.println('<- ' + haxe.Json.stringify(message).substr(0, 600));
            final method:Null<String> = Reflect.field(message, 'method');
            final id:Null<Any> = Reflect.field(message, 'id');
            if (method == null && id != null) {
                final handler = responses.get((id : Int));
                responses.remove((id : Int));
                if (handler != null) handler(cast message);
            }
            else if (method != null && id != null) {
                // A request of the server: the client of the tests agrees to everything
                loop.post(() -> server.handleMessage(({ jsonrpc: '2.0', id: (id : RequestId), result: null } : ResponseMessage)));
            }
        };
    }

    /** The compiler the tests run: the one of `HXLS_TEST_HAXE`, or the one of `git/haxe-binary`. */
    public static function haxePath():String {
        final wanted = Sys.getEnv('HXLS_TEST_HAXE');
        if (wanted != null && wanted != '') return wanted;
        // Not every target names macOS the same way
        final system = sys.FileSystem.exists('/System/Library') ? 'Mac' : Sys.systemName();
        final folder = switch system {
            case 'Mac': 'mac';
            case 'Windows': 'windows';
            case _: #if nodejs js.Node.process.arch == 'arm64' #else false #end ? 'linux-arm64' : 'linux-x86_64';
        }
        return haxe.io.Path.join([Sys.getCwd(), 'git/haxe-binary', folder, 'haxe', system == 'Windows' ? 'haxe.exe' : 'haxe']);
    }

    public function path(file:String):String {
        return haxe.io.Path.join([root, file]);
    }

    public function uri(file:String):String {
        return Uri.fromPath(path(file));
    }

    /** What the file holds on the disk. */
    public function read(file:String):String {
        return sys.io.File.getContent(path(file));
    }

    public function request(method:String, params:Null<Any>, then:(response:ResponseMessage) -> Void):Void {
        final id = nextId++;
        responses.set(id, then);
        final message:RequestMessage = { jsonrpc: '2.0', id: id, method: method };
        if (params != null) message.params = params;
        loop.post(() -> server.handleMessage(message));
        #if !nodejs
        // Nothing runs the loop here but the test itself
        waitFor(() -> !responses.exists(id), 60, _ -> {});
        #end
    }

    public function notify(method:String, ?params:Any):Void {
        final message:NotificationMessage = { jsonrpc: '2.0', method: method };
        if (params != null) message.params = params;
        loop.post(() -> server.handleMessage(message));
    }

    /** Starts the server on the project, and goes on once the compiler is ready with its cache. */
    public function start(?options:{?transport:String}, then:(ok:Bool) -> Void):Void {
        final server:Any = { path: haxePath() };
        if (options != null && options.transport != null) Reflect.setField(server, 'transport', options.transport);
        request('initialize', {
            processId: null,
            rootUri: Uri.fromPath(root),
            capabilities: capabilities,
            initializationOptions: { displayServerConfig: server, displayArguments: ['build.hxml'] }
        }, _ -> {
            notify('initialized', {});
            waitFor(() -> lastStatus() == 'ready' || lastStatus() == 'failed', 60, _ -> then(lastStatus() == 'ready'));
        });
    }

    public function stop(then:() -> Void):Void {
        request('shutdown', null, _ -> then());
    }

    public function open(file:String, ?text:String):Void {
        notify('textDocument/didOpen', {
            textDocument: { uri: uri(file), languageId: 'haxe', version: 1, text: text != null ? text : read(file) }
        });
    }

    /** Replaces the whole text of an open document. */
    public function change(file:String, version:Int, text:String):Void {
        notify('textDocument/didChange', { textDocument: { uri: uri(file), version: version }, contentChanges: [{ text: text }] });
    }

    /** The params of the notifications of a method the server sent, in order. */
    public function notifications(method:String):Array<Any> {
        final result:Array<Any> = [];
        for (message in sent) {
            if (Reflect.field(message, 'method') == method && Reflect.field(message, 'id') == null) result.push(Reflect.field(message, 'params'));
        }
        return result;
    }

    public function lastStatus():Null<String> {
        final all = notifications('haxe/serverStatus');
        return all.length == 0 ? null : Reflect.field(all[all.length - 1], 'state');
    }

    /** The diagnostics that were published last for a file, or null when none ever was. */
    public function diagnostics(file:String):Null<Array<languageServerProtocol.Types.Diagnostic>> {
        final wanted = uri(file);
        final all = notifications('textDocument/publishDiagnostics');
        var i = all.length;
        while (i-- > 0) {
            if (Reflect.field(all[i], 'uri') == wanted) return Reflect.field(all[i], 'diagnostics');
        }
        return null;
    }

    /** Goes on once `condition` holds (`ok` true) or once `timeout` seconds went by (`ok` false). */
    public function waitFor(condition:() -> Bool, timeout:Float, then:(ok:Bool) -> Void):Void {
        #if nodejs
        final start = js.lib.Date.now();
        var check:() -> Void = () -> {};
        check = () -> {
            if (condition()) then(true);
            else if (js.lib.Date.now() - start > timeout * 1000) then(false);
            else js.Node.setTimeout(check, 5);
        };
        check();
        #else
        // No event loop here: the loop of the server is run by hand until the condition holds
        final start = haxe.Timer.stamp();
        var ok = true;
        while (true) {
            loop.runPending();
            if (condition()) break;
            if (haxe.Timer.stamp() - start > timeout) {
                ok = false;
                break;
            }
            Sys.sleep(0.002);
        }
        then(ok);
        #end
    }

}
