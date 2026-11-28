package hxls.backend.sys;

#if (sys && !nodejs)
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.backend.Processes;
import hxls.core.Loop;
import sys.thread.Thread;

/**
 * The backend of the targets that have `sys` and threads (C++, C#):
 * blocking reads are done on threads of their own, and what they read is
 * posted to the loop of the server.
 */
class SysBackend implements Backend {

    public var fileSystem(default, null):FileSystem;

    public var processes(default, null):Processes;

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
        fileSystem = new SysFileSystem();
        processes = new SysProcesses(loop);
    }

    public function now():Float {
        return haxe.Timer.stamp();
    }

    public function env(name:String):Null<String> {
        return Sys.getEnv(name);
    }

    public function log(message:String):Void {
        final out = Sys.stderr();
        out.writeString(message + '\n');
        out.flush();
    }

    public function systemName():String {
        return switch Sys.systemName() {
            case 'Windows': 'windows';
            case 'Mac': 'mac';
            case _: 'linux';
        }
    }

    /** The standard input and output of this process. */
    public function stdio():Stdio {
        return new SysStdio(loop);
    }

}

private class SysFileSystem implements FileSystem {

    public function new() {}

    public function exists(path:String):Bool {
        return try sys.FileSystem.exists(path) catch (e:haxe.Exception) false;
    }

    public function stat(path:String):Null<FileStat> {
        try {
            if (!sys.FileSystem.exists(path)) return null;
            final stat = sys.FileSystem.stat(path);
            return { size: stat.size, modified: stat.mtime.getTime(), isDirectory: sys.FileSystem.isDirectory(path) };
        }
        catch (e:haxe.Exception) {
            return null;
        }
    }

    public function readText(path:String):Null<String> {
        return try sys.io.File.getContent(path) catch (e:haxe.Exception) null;
    }

    public function readBytes(path:String):Null<Bytes> {
        return try sys.io.File.getBytes(path) catch (e:haxe.Exception) null;
    }

    public function readDirectory(path:String):Null<Array<String>> {
        return try (sys.FileSystem.isDirectory(path) ? sys.FileSystem.readDirectory(path) : null) catch (e:haxe.Exception) null;
    }

}

private class SysProcesses implements Processes {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle {
        var process:Null<sys.io.Process> = null;
        try {
            process = new sys.io.Process(command, args);
        }
        catch (e:haxe.Exception) {
            final message = e.message;
            loop.post(() -> {
                if (events.onError != null) events.onError('Could not start $command: $message');
                if (events.onExit != null) events.onExit(-1);
            });
            return new SysProcessHandle(null);
        }
        final started = process;
        // One thread per pipe: a read blocks until there is something
        pump(started.stdout, events.onStdout);
        pump(started.stderr, events.onStderr);
        Thread.create(() -> {
            var code = -1;
            try {
                final result = started.exitCode(true);
                if (result != null) code = result;
            }
            catch (e:haxe.Exception) {}
            loop.post(() -> if (events.onExit != null) events.onExit(code));
        });
        return new SysProcessHandle(started);
    }

    function pump(input:haxe.io.Input, deliver:Null<(data:Bytes) -> Void>):Void {
        Thread.create(() -> {
            final buffer = Bytes.alloc(65536);
            while (true) {
                var read = 0;
                try {
                    read = input.readBytes(buffer, 0, buffer.length);
                }
                catch (e:haxe.Exception) {
                    // The end of the pipe: the process closed it or ended
                    break;
                }
                if (read <= 0) continue;
                if (deliver != null) {
                    final data = buffer.sub(0, read);
                    loop.post(() -> deliver(data));
                }
            }
        });
    }

}

private class SysProcessHandle implements ProcessHandle {

    final process:Null<sys.io.Process>;

    public function new(process:Null<sys.io.Process>) {
        this.process = process;
    }

    public function write(data:Bytes):Void {
        if (process == null) return;
        try {
            process.stdin.writeFullBytes(data, 0, data.length);
            process.stdin.flush();
        }
        catch (e:haxe.Exception) {}
    }

    public function closeInput():Void {
        if (process == null) return;
        try process.stdin.close() catch (e:haxe.Exception) {}
    }

    public function kill():Void {
        if (process == null) return;
        try process.kill() catch (e:haxe.Exception) {}
    }

}

private class SysStdio implements Stdio {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function read(onData:(data:Bytes) -> Void, onEnd:() -> Void):Void {
        Thread.create(() -> {
            final input = Sys.stdin();
            final buffer = Bytes.alloc(65536);
            while (true) {
                var read = 0;
                try {
                    read = input.readBytes(buffer, 0, buffer.length);
                }
                catch (e:haxe.Exception) {
                    break;
                }
                if (read <= 0) continue;
                final data = buffer.sub(0, read);
                loop.post(() -> onData(data));
            }
            loop.post(onEnd);
        });
    }

    public function write(data:Bytes):Void {
        final out = Sys.stdout();
        out.writeFullBytes(data, 0, data.length);
        out.flush();
    }

}
#end
