package hxls.backend.sys;

#if (sys && !nodejs)
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.backend.Processes;
import hxls.backend.Sockets;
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

    public var sockets(default, null):Null<Sockets>;

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
        fileSystem = new SysFileSystem(loop);
        processes = new SysProcesses(loop);
        sockets = new SysSockets(loop);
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
        final drained = new sys.thread.Lock();
        pump(started.stdout, events.onStdout, drained);
        pump(started.stderr, events.onStderr, drained);
        Thread.create(() -> {
            // The exit is told after everything the process wrote
            drained.wait();
            drained.wait();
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

    function pump(input:haxe.io.Input, deliver:Null<(data:Bytes) -> Void>, drained:sys.thread.Lock):Void {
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
            drained.release();
        });
    }

}

private class SysSockets implements Sockets {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function listenOnce(host:String, events:SocketEvents):SocketListener {
        final listener = new SysSocketListener();
        var server:Null<sys.net.Socket> = null;
        var port = 0;
        try {
            server = new sys.net.Socket();
            server.bind(new sys.net.Host(host), 0);
            server.listen(1);
            port = server.host().port;
        }
        catch (e:haxe.Exception) {
            final message = e.message;
            loop.post(() -> if (events.onError != null) events.onError('Could not listen on $host: $message'));
            return listener;
        }
        final listening = server;
        listener.server = listening;
        loop.post(() -> events.onListening(port));
        Thread.create(() -> {
            var socket:Null<sys.net.Socket> = null;
            try {
                socket = listening.accept();
            }
            catch (e:haxe.Exception) {
                // Closed before anything connected
                return;
            }
            try listening.close() catch (e:haxe.Exception) {}
            final connected = socket;
            listener.socket = connected;
            final handle = new SysSocketHandle(connected);
            loop.post(() -> events.onConnection(handle));
            final buffer = Bytes.alloc(65536);
            while (true) {
                var read = 0;
                try {
                    read = connected.input.readBytes(buffer, 0, buffer.length);
                }
                catch (e:haxe.Exception) {
                    break;
                }
                if (read <= 0) continue;
                final data = buffer.sub(0, read);
                loop.post(() -> events.onData(data));
            }
            loop.post(() -> if (events.onClose != null) events.onClose());
        });
        return listener;
    }

}

private class SysSocketListener implements SocketListener {

    public var server:Null<sys.net.Socket> = null;

    public var socket:Null<sys.net.Socket> = null;

    public function new() {}

    public function close():Void {
        final server = this.server;
        final socket = this.socket;
        if (server != null) try server.close() catch (e:haxe.Exception) {}
        if (socket != null) try socket.close() catch (e:haxe.Exception) {}
    }

}

private class SysSocketHandle implements SocketHandle {

    final socket:sys.net.Socket;

    public function new(socket:sys.net.Socket) {
        this.socket = socket;
    }

    public function write(data:Bytes):Void {
        try {
            socket.output.writeFullBytes(data, 0, data.length);
            socket.output.flush();
        }
        catch (e:haxe.Exception) {}
    }

    public function close():Void {
        try socket.close() catch (e:haxe.Exception) {}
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
