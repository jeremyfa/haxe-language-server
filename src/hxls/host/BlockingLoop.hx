package hxls.host;

#if target.threaded
import hxls.core.Loop;
import sys.thread.Lock;

/**
 * Runs a loop on the thread that calls `run`, until told to stop: the
 * thread sleeps while there is nothing to do, and is woken by a task
 * posted from anywhere or by the next timer.
 */
class BlockingLoop {

    final loop:Loop;

    final lock:Lock = new Lock();

    var stopped:Bool = false;

    public function new(loop:Loop) {
        this.loop = loop;
        loop.wake = () -> lock.release();
    }

    /** Makes `run` return. Can be called from any thread. */
    public function stop():Void {
        stopped = true;
        lock.release();
    }

    public function run():Void {
        while (!stopped) {
            loop.runPending();
            if (stopped) break;
            if (loop.hasTasks()) continue;
            final due = loop.nextDue();
            if (due < 0) lock.wait();
            else {
                final wait = due - loop.now();
                if (wait > 0) lock.wait(wait);
            }
        }
    }

}
#end
