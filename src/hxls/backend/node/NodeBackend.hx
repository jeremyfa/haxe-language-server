package hxls.backend.node;

#if js
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.backend.Processes;
import hxls.backend.Sockets;
import hxls.backend.node.NodeApi;
import hxls.core.Loop;
import js.lib.Uint8Array;

/**
 * The backend of node (and of Electron): everything is already an event
 * on the one thread of node, so what is read is handed to the loop as it
 * comes, and nothing here waits.
 *
 * It asks node for its modules through a `require` function: the one of
 * the program when it is a module of node, or the one its host gives (an
 * Electron page gets its own).
 */
class NodeBackend implements Backend {

    public var fileSystem(default, null):FileSystem;

    public var processes(default, null):Processes;

    public var sockets(default, null):Null<Sockets>;

    final loop:Loop;

    final process:Null<NodeProcess>;

    /** Whether node is there, with the `require` that is given or the one of the program. */
    public static function available(?require:NodeRequire):Bool {
        final found = require != null ? require : NodeApi.globalRequire();
        if (found == null) return false;
        return try found('child_process') != null catch (e:haxe.Exception) false;
    }

    public function new(loop:Loop, ?require:NodeRequire) {
        this.loop = loop;
        final found = require != null ? require : NodeApi.globalRequire();
        if (found == null) throw new haxe.Exception('There is no node here: no require function');
        process = NodeApi.process();
        fileSystem = new NodeFileSystem(loop, cast found('fs'));
        processes = new NodeProcesses(loop, cast found('child_process'));
        sockets = new NodeSockets(loop, cast found('net'));
    }

    public function now():Float {
        return js.lib.Date.now() / 1000;
    }

    public function env(name:String):Null<String> {
        final process = this.process;
        return process != null ? process.env.get(name) : null;
    }

    public function log(message:String):Void {
        final process = this.process;
        if (process != null) process.stderr.write(message + '\n');
    }

    public function systemName():String {
        final process = this.process;
        return switch (process != null ? process.platform : '') {
            case 'win32': 'windows';
            case 'darwin': 'mac';
            case _: 'linux';
        }
    }

    /** The standard input and output of this process. */
    public function stdio():Stdio {
        final process = this.process;
        if (process == null) throw new haxe.Exception('There is no process object here');
        return new NodeStdio(loop, process);
    }

}

private class NodeFileSystem implements FileSystem {

    final loop:Loop;

    final fs:NodeFsModule;

    public function new(loop:Loop, fs:NodeFsModule) {
        this.loop = loop;
        this.fs = fs;
    }

    public function stat(path:String, callback:(stat:Null<FileStat>) -> Void):Void {
        fs.stat(path, (error, stats) -> {
            final result:Null<FileStat> = error != null ? null : { size: stats.size, modified: stats.mtimeMs, isDirectory: stats.isDirectory() };
            loop.post(() -> callback(result));
        });
    }

    public function readText(path:String, callback:(text:Null<String>) -> Void):Void {
        fs.readFile(path, 'utf8', (error, data) -> {
            final result:Null<String> = error != null ? null : (data : String);
            loop.post(() -> callback(result));
        });
    }

    public function readBytes(path:String, callback:(bytes:Null<Bytes>) -> Void):Void {
        fs.readFile(path, null, (error, data) -> {
            final result:Null<Bytes> = error != null ? null : NodeApi.toBytes((data : Uint8Array));
            loop.post(() -> callback(result));
        });
    }

    public function readDirectory(path:String, callback:(names:Null<Array<String>>) -> Void):Void {
        fs.readdir(path, (error, names) -> {
            final result:Null<Array<String>> = error != null ? null : names;
            loop.post(() -> callback(result));
        });
    }

}

private class NodeProcesses implements Processes {

    final loop:Loop;

    final childProcess:NodeChildProcessModule;

    public function new(loop:Loop, childProcess:NodeChildProcessModule) {
        this.loop = loop;
        this.childProcess = childProcess;
    }

    public function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle {
        final child = childProcess.spawn(command, args, { stdio: 'pipe', windowsHide: true });
        var ended = false;
        final exit = (code:Int) -> {
            if (ended) return;
            ended = true;
            loop.post(() -> if (events.onExit != null) events.onExit(code));
        };
        child.stdout.on('data', (data:Uint8Array) -> {
            final bytes = NodeApi.toBytes(data);
            loop.post(() -> if (events.onStdout != null) events.onStdout(bytes));
        });
        child.stderr.on('data', (data:Uint8Array) -> {
            final bytes = NodeApi.toBytes(data);
            loop.post(() -> if (events.onStderr != null) events.onStderr(bytes));
        });
        child.on('error', (error:js.lib.Error) -> {
            final message = error.message;
            loop.post(() -> if (events.onError != null) events.onError('Could not start $command: $message'));
            exit(-1);
        });
        // `close` comes after everything the process wrote, `exit` may come before
        child.on('close', (code:Null<Int>, signal:Null<String>) -> exit(code != null ? code : -1));
        // A pipe that breaks is told by the exit of the process, not by an exception nobody catches
        child.stdin.on('error', (_:js.lib.Error) -> {});
        return new NodeProcessHandle(child);
    }

}

private class NodeProcessHandle implements ProcessHandle {

    final child:NodeChildProcess;

    public function new(child:NodeChildProcess) {
        this.child = child;
    }

    public function write(data:Bytes):Void {
        try child.stdin.write(NodeApi.fromBytes(data)) catch (e:haxe.Exception) {}
    }

    public function closeInput():Void {
        try child.stdin.end() catch (e:haxe.Exception) {}
    }

    public function kill():Void {
        try child.kill() catch (e:haxe.Exception) {}
    }

}

private class NodeSockets implements Sockets {

    final loop:Loop;

    final net:NodeNetModule;

    public function new(loop:Loop, net:NodeNetModule) {
        this.loop = loop;
        this.net = net;
    }

    public function listenOnce(host:String, events:SocketEvents):SocketListener {
        final listener = new NodeSocketListener();
        final server = net.createServer();
        listener.server = server;
        server.on('error', (error:js.lib.Error) -> {
            final message = error.message;
            loop.post(() -> if (events.onError != null) events.onError('Could not listen on $host: $message'));
        });
        server.on('connection', (socket:NodeSocket) -> {
            if (listener.socket != null) {
                socket.destroy();
                return;
            }
            listener.socket = socket;
            server.close();
            socket.on('data', (data:Uint8Array) -> {
                final bytes = NodeApi.toBytes(data);
                loop.post(() -> events.onData(bytes));
            });
            // A connection that is reset is told by its close
            socket.on('error', (_:js.lib.Error) -> {});
            socket.on('close', () -> loop.post(() -> if (events.onClose != null) events.onClose()));
            final handle = new NodeSocketHandle(socket);
            loop.post(() -> events.onConnection(handle));
        });
        server.listen(0, host, () -> {
            final port:Int = server.address().port;
            loop.post(() -> events.onListening(port));
        });
        return listener;
    }

}

private class NodeSocketListener implements SocketListener {

    public var server:Null<NodeServer> = null;

    public var socket:Null<NodeSocket> = null;

    public function new() {}

    public function close():Void {
        final server = this.server;
        final socket = this.socket;
        if (server != null) try server.close() catch (e:haxe.Exception) {}
        if (socket != null) try socket.destroy() catch (e:haxe.Exception) {}
    }

}

private class NodeSocketHandle implements SocketHandle {

    final socket:NodeSocket;

    public function new(socket:NodeSocket) {
        this.socket = socket;
    }

    public function write(data:Bytes):Void {
        try socket.write(NodeApi.fromBytes(data)) catch (e:haxe.Exception) {}
    }

    public function close():Void {
        try socket.destroy() catch (e:haxe.Exception) {}
    }

}

private class NodeStdio implements Stdio {

    final loop:Loop;

    final process:NodeProcess;

    public function new(loop:Loop, process:NodeProcess) {
        this.loop = loop;
        this.process = process;
    }

    public function read(onData:(data:Bytes) -> Void, onEnd:() -> Void):Void {
        final input = process.stdin;
        input.on('data', (data:Uint8Array) -> {
            final bytes = NodeApi.toBytes(data);
            loop.post(() -> onData(bytes));
        });
        input.on('end', () -> loop.post(onEnd));
    }

    public function write(data:Bytes):Void {
        process.stdout.write(NodeApi.fromBytes(data));
    }

}
#end
