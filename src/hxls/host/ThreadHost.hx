package hxls.host;

#if (target.threaded && sys)
import hxls.backend.Backend;
import hxls.core.Loop;
import hxls.core.Server;
import jsonrpc.Types.Message;
import sys.thread.Lock;
import sys.thread.Mutex;
import sys.thread.Thread;

/**
 * The server inside a program, on a thread of its own: the program never
 * waits for it.
 *
 * What crosses between the two threads:
 * - a message for the server is copied by `send` and handled on the
 *   thread of the server;
 * - a message of the server is copied on its thread and kept until the
 *   program calls `flush`, which gives it to `onMessage` on the thread
 *   that calls. `onWake` tells the program that messages wait.
 *
 * The server and everything it holds belong to its thread: nothing else
 * may touch them while it runs.
 */
class ThreadHost {

    /** A message of the server. Called by `flush`, on the thread that calls it. */
    public var onMessage:(message:Message) -> Void = _ -> {};

    /**
     * Messages wait for `flush`. Called on the thread of the server, once
     * until the next `flush`: it has to do no more than ask the thread of
     * the program to call `flush` (in a Ceramic app, `Runner.runInMain`).
     */
    public var onWake:() -> Void = () -> {};

    final loop:Loop;

    final runner:BlockingLoop;

    final mutex:Mutex = new Mutex();

    final ended:Lock = new Lock();

    var outbox:Array<Message> = [];

    var wakeScheduled:Bool = false;

    var disposed:Bool = false;

    var running:Bool = true;

    /** The server. Belongs to its thread: see the comment of the class. */
    var server:Null<Server> = null;

    /**
     * Starts the thread and the server on it. `createBackend` makes the
     * backend of the server, on its thread: the one of the `sys` package
     * when nothing is given.
     */
    public function new(?createBackend:(loop:Loop) -> Backend) {
        loop = new Loop(haxe.Timer.stamp);
        runner = new BlockingLoop(loop);
        Thread.create(() -> {
            final backend = createBackend != null ? createBackend(loop) : new hxls.backend.sys.SysBackend(loop);
            final server = new Server(backend, loop);
            this.server = server;
            server.onMessage = message -> post((Messages.clone(message) : Message));
            try {
                runner.run();
            }
            catch (e:haxe.Exception) {
                backend.log('The thread of the language server ended on an error: ${e.message}\n${e.stack}');
            }
            // The compiler does not outlive the server
            try server.compiler.stop() catch (e:haxe.Exception) {}
            mutex.acquire();
            running = false;
            mutex.release();
            ended.release();
        });
    }

    /** A message for the server. It is copied: the caller keeps its own. */
    public function send(message:Message):Void {
        if (disposed) return;
        final copy:Message = Messages.clone(message);
        loop.post(() -> {
            final server = this.server;
            if (server != null) server.handleMessage(copy);
        });
    }

    function post(message:Message):Void {
        mutex.acquire();
        outbox.push(message);
        final wake = !wakeScheduled;
        wakeScheduled = true;
        mutex.release();
        if (wake) onWake();
    }

    /** Gives `onMessage` the messages of the server that wait. Answers how many. */
    public function flush():Int {
        mutex.acquire();
        wakeScheduled = false;
        final batch = outbox;
        if (batch.length > 0) outbox = [];
        final count = batch.length;
        mutex.release();
        for (i in 0...count) {
            if (disposed) break;
            onMessage(batch[i]);
        }
        return count;
    }

    public function isRunning():Bool {
        mutex.acquire();
        final result = running;
        mutex.release();
        return result;
    }

    /**
     * Ends the server, its compiler and its thread. Waits for the thread
     * up to `waitSeconds`: it ends after what it is doing.
     */
    public function dispose(waitSeconds:Float = 2.0):Void {
        if (disposed) return;
        disposed = true;
        loop.post(() -> {
            final server = this.server;
            if (server != null) server.compiler.stop();
            runner.stop();
        });
        if (waitSeconds > 0) ended.wait(waitSeconds);
    }

}
#end
