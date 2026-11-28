package hxls.host;

import hxls.backend.Backend;
import hxls.core.Loop;
import hxls.core.Server;
import jsonrpc.Types.Message;

/**
 * The server inside a program that has one thread (JavaScript): it runs
 * on the loop of the program, a slice of time at a turn, so that the
 * program stays responsive.
 *
 * The program calls `tick` when `onWake` tells there is work, and again
 * after the delay `tick` answers.
 */
class SlicedHost {

    /** A message of the server. Called inside `tick`. */
    public var onMessage:(message:Message) -> Void = _ -> {};

    /** There is something to run: `tick` has to be called soon. Called once until the next `tick`. */
    public var onWake:() -> Void = () -> {};

    public final loop:Loop;

    public final server:Server;

    /** How long a `tick` may work before it leaves the rest for the next one, in seconds. */
    public var budget:Float = 0.006;

    var wakeScheduled:Bool = false;

    var ticking:Bool = false;

    var disposed:Bool = false;

    /** `now` gives the time in seconds, `createBackend` makes the backend of the server. */
    public function new(now:() -> Float, createBackend:(loop:Loop) -> Backend) {
        loop = new Loop(now);
        loop.wake = () -> {
            if (wakeScheduled || ticking || disposed) return;
            wakeScheduled = true;
            onWake();
        };
        server = new Server(createBackend(loop), loop);
        server.onMessage = message -> if (!disposed) onMessage(message);
    }

    /** A message for the server: handled at the next `tick`. */
    public function send(message:Message):Void {
        if (disposed) return;
        loop.post(() -> server.handleMessage(message));
    }

    /**
     * Runs what waits, for the time of the budget. Answers in how many
     * seconds it has to be called again: 0 when work is left, a delay when
     * only a timer waits, -1 when nothing does (until `onWake`).
     */
    public function tick():Float {
        if (disposed) return -1;
        wakeScheduled = false;
        ticking = true;
        var more = false;
        try {
            more = loop.runPending(budget);
        }
        catch (e:haxe.Exception) {
            ticking = false;
            throw e;
        }
        ticking = false;
        if (more || loop.hasTasks()) return 0;
        final due = loop.nextDue();
        if (due < 0) return -1;
        final wait = due - loop.now();
        return wait > 0 ? wait : 0;
    }

    /** Ends the server and its compiler. */
    public function dispose():Void {
        if (disposed) return;
        disposed = true;
        server.compiler.stop();
    }

}
