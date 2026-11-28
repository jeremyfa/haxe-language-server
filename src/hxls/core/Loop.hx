package hxls.core;

/** What stops something that was scheduled. */
typedef Cancel = () -> Void;

private typedef Timer = {
    var due:Float;
    var run:Null<() -> Void>;
    var order:Int;
}

/**
 * The loop the server runs on: a queue of tasks and a list of timers.
 *
 * The whole server lives on one thread, the one that runs this loop. What
 * comes from elsewhere (a message of the client, bytes of the compiler
 * read on another thread) is posted here and handled in turn, so nothing
 * in the server needs a lock.
 *
 * The loop does not wait by itself: whoever hosts it calls `runPending`
 * when `wake` tells there is something to do, or when `nextDue` is reached.
 * That is how the same server sits on a thread of its own, on the main
 * loop of an app, or on the event loop of node.
 */
class Loop {

    /**
     * Called when there is something new to run: a task was posted, or a
     * timer is due sooner than the ones before. May be called from any thread.
     */
    public var wake:() -> Void = () -> {};

    /** Gives the time, in seconds. */
    public final now:() -> Float;

    var tasks:Array<() -> Void> = [];

    var timers:Array<Timer> = [];

    var timerOrder:Int = 0;

    /** Called with an exception a task threw: the loop goes on with the next one. */
    public var onError:(error:haxe.Exception) -> Void = _ -> {};

    #if target.threaded
    final lock:sys.thread.Mutex = new sys.thread.Mutex();
    #end

    public function new(now:() -> Float) {
        this.now = now;
    }

    /** Runs `task` on the loop, after what is already there. Can be called from any thread. */
    public function post(task:() -> Void):Void {
        #if target.threaded
        lock.acquire();
        tasks.push(task);
        lock.release();
        #else
        tasks.push(task);
        #end
        wake();
    }

    /** Runs `task` on the loop once `seconds` went by. Only from the thread of the loop. */
    public function delay(seconds:Float, task:() -> Void):Cancel {
        final timer:Timer = { due: now() + seconds, run: task, order: timerOrder++ };
        timers.push(timer);
        wake();
        return () -> timer.run = null;
    }

    /** When the next timer is due, or -1 when there is none. */
    public function nextDue():Float {
        var next = -1.0;
        for (timer in timers) {
            if (timer.run != null && (next < 0 || timer.due < next)) next = timer.due;
        }
        return next;
    }

    /** Whether a task is waiting to run. */
    public function hasTasks():Bool {
        #if target.threaded
        lock.acquire();
        final result = tasks.length > 0;
        lock.release();
        return result;
        #else
        return tasks.length > 0;
        #end
    }

    /**
     * Runs the tasks that are waiting and the timers that are due. With a
     * `budget` in seconds, stops once it is spent and answers true when
     * something is left to run right away.
     */
    public function runPending(?budget:Float):Bool {
        final start = now();
        // Timers that are due, in the order they were set
        if (timers.length > 0) {
            final due:Array<Timer> = [];
            final kept:Array<Timer> = [];
            for (timer in timers) {
                if (timer.run == null) continue;
                if (timer.due <= start) due.push(timer);
                else kept.push(timer);
            }
            timers = kept;
            due.sort((a, b) -> a.due != b.due ? (a.due < b.due ? -1 : 1) : a.order - b.order);
            for (timer in due) {
                final run = timer.run;
                if (run != null) runTask(run);
            }
        }
        while (true) {
            // The length is read under the lock: an empty queue stays the live one, and may grow right after
            #if target.threaded
            lock.acquire();
            final batch = tasks;
            final count = batch.length;
            if (count > 0) tasks = [];
            lock.release();
            #else
            final batch = tasks;
            final count = batch.length;
            if (count > 0) tasks = [];
            #end
            if (count == 0) return false;
            for (i in 0...count) {
                runTask(batch[i]);
                if (budget != null && now() - start >= budget) {
                    // What was not run goes back in front of what was posted meanwhile
                    final rest = batch.slice(i + 1, count);
                    if (rest.length > 0) {
                        #if target.threaded
                        lock.acquire();
                        tasks = rest.concat(tasks);
                        lock.release();
                        #else
                        tasks = rest.concat(tasks);
                        #end
                    }
                    return hasTasks();
                }
            }
        }
    }

    function runTask(task:() -> Void):Void {
        try {
            task();
        }
        catch (e:haxe.Exception) {
            onError(e);
        }
    }

}
