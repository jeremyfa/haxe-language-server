package hxls.host;

#if nodejs
import hxls.core.Loop;

/** Runs a loop on the event loop of node: tasks at the next turn, timers with the timers of node. */
class NodeLoop {

    final loop:Loop;

    var scheduled:Bool = false;

    var timer:Null<js.node.Timers.Timeout> = null;

    public function new(loop:Loop) {
        this.loop = loop;
        loop.wake = wake;
    }

    function wake():Void {
        if (scheduled) return;
        scheduled = true;
        js.Node.setImmediate(run);
    }

    function run():Void {
        scheduled = false;
        if (timer != null) {
            js.Node.clearTimeout(timer);
            timer = null;
        }
        // A turn of the loop of node is not held longer than this
        if (loop.runPending(0.05)) {
            wake();
            return;
        }
        final due = loop.nextDue();
        if (due >= 0) {
            final wait = Math.max(0, due - loop.now());
            timer = js.Node.setTimeout(() -> {
                timer = null;
                run();
            }, Std.int(wait * 1000) + 1);
        }
    }

}
#end
