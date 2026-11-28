package hxls.core.compiler;

import haxe.io.Bytes;
import hxls.backend.Backend;
import hxls.backend.Processes;
import hxls.backend.Sockets;

typedef ConnectionEvents = {
    /** The compiler can take requests. */
    var onOpen:() -> Void;

    /** An answer of the compiler. */
    var onMessage:(message:String) -> Void;

    /** What the compiler prints beside its answers. */
    var onLog:(text:String) -> Void;

    /** The compiler process ended, or could not be started. */
    var onExit:(reason:String) -> Void;
}

/**
 * A compiler server process and the pipe to talk with it: its standard
 * input and error (`--wait stdio`, up to Haxe 4), or a socket it connects
 * to (`--server-connect`, the only way from Haxe 5).
 */
class CompilerConnection {

    final framing:CompilerFraming = new CompilerFraming();

    var process:Null<ProcessHandle> = null;

    var listener:Null<SocketListener> = null;

    var socket:Null<SocketHandle> = null;

    var useSocket:Bool = false;

    var closed:Bool = false;

    var lastError:String = '';

    final events:ConnectionEvents;

    public function new(backend:Backend, path:String, arguments:Array<String>, useSocket:Bool, events:ConnectionEvents) {
        this.events = events;
        this.useSocket = useSocket;
        if (!useSocket) {
            process = backend.processes.start(path, arguments.concat(['--wait', 'stdio']), {
                onStdout: data -> log(data),
                onStderr: data -> received(data),
                onExit: code -> exited('The compiler ended with code $code'),
                onError: message -> lastError = message
            });
            if (!closed) events.onOpen();
            return;
        }
        final sockets = backend.sockets;
        if (sockets == null) {
            closed = true;
            events.onExit('This compiler needs a socket, and there is none here');
            return;
        }
        listener = sockets.listenOnce('127.0.0.1', {
            onListening: port -> {
                if (closed) return;
                process = backend.processes.start(path, arguments.concat(['--server-connect', '127.0.0.1:$port']), {
                    onStdout: data -> log(data),
                    onStderr: data -> {
                        lastError = data.toString();
                        log(data);
                    },
                    onExit: code -> exited('The compiler ended with code $code'),
                    onError: message -> lastError = message
                });
            },
            onConnection: connected -> {
                if (closed) {
                    connected.close();
                    return;
                }
                socket = connected;
                events.onOpen();
            },
            onData: data -> received(data),
            onClose: () -> {},
            onError: message -> {
                lastError = message;
                exited(message);
            }
        });
    }

    function log(data:Bytes):Void {
        if (closed) return;
        var text = data.toString();
        if (StringTools.endsWith(text, '\n')) text = text.substr(0, text.length - 1);
        if (StringTools.endsWith(text, '\r')) text = text.substr(0, text.length - 1);
        if (text != '') events.onLog(text);
    }

    function received(data:Bytes):Void {
        if (closed) return;
        for (message in framing.push(data)) {
            if (closed) return;
            events.onMessage(message);
        }
    }

    function exited(reason:String):Void {
        if (closed) return;
        closed = true;
        release();
        events.onExit(reason);
    }

    function release():Void {
        final listener = this.listener;
        if (listener != null) listener.close();
        final process = this.process;
        if (process != null) process.kill();
        this.listener = null;
        this.socket = null;
        this.process = null;
    }

    public function send(data:Bytes):Void {
        if (closed) return;
        if (useSocket) {
            final socket = this.socket;
            if (socket != null) socket.write(data);
        }
        else {
            final process = this.process;
            if (process != null) process.write(data);
        }
    }

    /** Ends the compiler. Nothing is told through the events after this. */
    public function kill():Void {
        if (closed) return;
        closed = true;
        release();
    }

    /** What the compiler said last outside of its answers: why it ended, when it did. */
    public function lastErrorOutput():String {
        final rest = useSocket ? '' : framing.rest();
        return rest != '' ? rest : lastError;
    }

}
