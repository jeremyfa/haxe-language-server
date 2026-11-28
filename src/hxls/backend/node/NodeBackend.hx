package hxls.backend.node;

#if nodejs
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.backend.Processes;
import hxls.backend.Sockets;
import hxls.core.Loop;
import js.node.Buffer;
import js.node.ChildProcess;
import js.node.Fs;

/**
 * The backend of node (and of Electron): everything is already an event
 * on the one thread of node, so what is read is handed to the loop as it comes.
 */
class NodeBackend implements Backend {

    public var fileSystem(default, null):FileSystem;

    public var processes(default, null):Processes;

    public var sockets(default, null):Null<Sockets>;

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
        fileSystem = new NodeFileSystem(loop);
        processes = new NodeProcesses(loop);
        sockets = new NodeSockets(loop);
    }

    public function now():Float {
        return js.lib.Date.now() / 1000;
    }

    public function env(name:String):Null<String> {
        final value:Null<String> = js.Node.process.env.get(name);
        return value;
    }

    public function log(message:String):Void {
        js.Node.process.stderr.write(message + '\n');
    }

    public function systemName():String {
        return switch js.Node.process.platform {
            case 'win32': 'windows';
            case 'darwin': 'mac';
            case _: 'linux';
        }
    }

    public function stdio():Stdio {
        return new NodeStdio(loop);
    }

    public static inline function toBytes(buffer:Buffer):Bytes {
        return buffer.hxToBytes();
    }

    public static inline function fromBytes(bytes:Bytes):Buffer {
        return Buffer.hxFromBytes(bytes);
    }

}

private class NodeFileSystem implements FileSystem {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function stat(path:String, callback:(stat:Null<FileStat>) -> Void):Void {
        Fs.stat(path, (error, stat) -> {
            final result:Null<FileStat> = error != null ? null : { size: stat.size, modified: stat.mtime.getTime(), isDirectory: stat.isDirectory() };
            loop.post(() -> callback(result));
        });
    }

    public function readText(path:String, callback:(text:Null<String>) -> Void):Void {
        Fs.readFile(path, 'utf8', (error, text) -> {
            final result:Null<String> = error != null ? null : text;
            loop.post(() -> callback(result));
        });
    }

    public function readBytes(path:String, callback:(bytes:Null<Bytes>) -> Void):Void {
        Fs.readFile(path, (error, data) -> {
            final result:Null<Bytes> = error != null ? null : NodeBackend.toBytes(data);
            loop.post(() -> callback(result));
        });
    }

    public function readDirectory(path:String, callback:(names:Null<Array<String>>) -> Void):Void {
        Fs.readdir(path, (error, names) -> {
            final result:Null<Array<String>> = error != null ? null : names;
            loop.post(() -> callback(result));
        });
    }

}

private class NodeProcesses implements Processes {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle {
        final child = ChildProcess.spawn(command, args, { stdio: 'pipe' });
        var ended = false;
        final exit = (code:Int) -> {
            if (ended) return;
            ended = true;
            loop.post(() -> if (events.onExit != null) events.onExit(code));
        };
        child.stdout.on('data', (data:Buffer) -> {
            final bytes = NodeBackend.toBytes(data);
            loop.post(() -> if (events.onStdout != null) events.onStdout(bytes));
        });
        child.stderr.on('data', (data:Buffer) -> {
            final bytes = NodeBackend.toBytes(data);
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

private class NodeSockets implements Sockets {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function listenOnce(host:String, events:SocketEvents):SocketListener {
        final listener = new NodeSocketListener();
        final server = js.node.Net.createServer();
        listener.server = server;
        server.on('error', (error:js.lib.Error) -> {
            final message = error.message;
            loop.post(() -> if (events.onError != null) events.onError('Could not listen on $host: $message'));
        });
        server.on('connection', (socket:js.node.net.Socket) -> {
            if (listener.socket != null) {
                socket.destroy();
                return;
            }
            listener.socket = socket;
            server.close();
            socket.on('data', (data:Buffer) -> {
                final bytes = NodeBackend.toBytes(data);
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

    public var server:Null<js.node.net.Server> = null;

    public var socket:Null<js.node.net.Socket> = null;

    public function new() {}

    public function close():Void {
        final server = this.server;
        final socket = this.socket;
        if (server != null) try server.close() catch (e:haxe.Exception) {}
        if (socket != null) try socket.destroy() catch (e:haxe.Exception) {}
    }

}

private class NodeSocketHandle implements SocketHandle {

    final socket:js.node.net.Socket;

    public function new(socket:js.node.net.Socket) {
        this.socket = socket;
    }

    public function write(data:Bytes):Void {
        try socket.write(NodeBackend.fromBytes(data)) catch (e:haxe.Exception) {}
    }

    public function close():Void {
        try socket.destroy() catch (e:haxe.Exception) {}
    }

}

private class NodeProcessHandle implements ProcessHandle {

    final child:js.node.child_process.ChildProcess;

    public function new(child:js.node.child_process.ChildProcess) {
        this.child = child;
    }

    public function write(data:Bytes):Void {
        try child.stdin.write(NodeBackend.fromBytes(data)) catch (e:haxe.Exception) {}
    }

    public function closeInput():Void {
        try child.stdin.end() catch (e:haxe.Exception) {}
    }

    public function kill():Void {
        try child.kill() catch (e:haxe.Exception) {}
    }

}

private class NodeStdio implements Stdio {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function read(onData:(data:Bytes) -> Void, onEnd:() -> Void):Void {
        final input = js.Node.process.stdin;
        input.on('data', (data:Buffer) -> {
            final bytes = NodeBackend.toBytes(data);
            loop.post(() -> onData(bytes));
        });
        input.on('end', () -> loop.post(onEnd));
    }

    public function write(data:Bytes):Void {
        js.Node.process.stdout.write(NodeBackend.fromBytes(data));
    }

}
#end
