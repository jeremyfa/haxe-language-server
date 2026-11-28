package hxls.backend.node;

#if nodejs
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.backend.Processes;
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

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
        fileSystem = new NodeFileSystem();
        processes = new NodeProcesses(loop);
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

    public function new() {}

    public function exists(path:String):Bool {
        return try Fs.existsSync(path) catch (e:haxe.Exception) false;
    }

    public function stat(path:String):Null<FileStat> {
        try {
            final stat = Fs.statSync(path);
            return { size: stat.size, modified: stat.mtime.getTime(), isDirectory: stat.isDirectory() };
        }
        catch (e:haxe.Exception) {
            return null;
        }
    }

    public function readText(path:String):Null<String> {
        return try Fs.readFileSync(path, 'utf8') catch (e:haxe.Exception) null;
    }

    public function readBytes(path:String):Null<Bytes> {
        return try NodeBackend.toBytes(Fs.readFileSync(path)) catch (e:haxe.Exception) null;
    }

    public function readDirectory(path:String):Null<Array<String>> {
        return try Fs.readdirSync(path) catch (e:haxe.Exception) null;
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
        child.on('exit', (code:Null<Int>, signal:Null<String>) -> exit(code != null ? code : -1));
        // A pipe that breaks is told by the exit of the process, not by an exception nobody catches
        child.stdin.on('error', (_:js.lib.Error) -> {});
        return new NodeProcessHandle(child);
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
