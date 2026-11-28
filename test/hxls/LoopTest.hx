package hxls;

import hxls.core.Loop;
import utest.Assert;

class LoopTest extends utest.Test {

    function testTasksRunInOrder() {
        final loop = new Loop(() -> 0);
        final seen:Array<Int> = [];
        var woken = 0;
        loop.wake = () -> woken++;
        loop.post(() -> seen.push(1));
        loop.post(() -> {
            seen.push(2);
            loop.post(() -> seen.push(4));
        });
        loop.post(() -> seen.push(3));
        Assert.equals(3, woken);
        Assert.isTrue(loop.hasTasks());
        Assert.isFalse(loop.runPending());
        Assert.same([1, 2, 3, 4], seen);
        Assert.isFalse(loop.hasTasks());
    }

    function testTimers() {
        var time = 0.0;
        final loop = new Loop(() -> time);
        final seen:Array<String> = [];
        loop.delay(2, () -> seen.push('b'));
        loop.delay(1, () -> seen.push('a'));
        final cancel = loop.delay(1.5, () -> seen.push('never'));
        Assert.equals(1.0, loop.nextDue());
        loop.runPending();
        Assert.same([], seen);
        cancel();
        time = 1;
        loop.runPending();
        Assert.same(['a'], seen);
        Assert.equals(2.0, loop.nextDue());
        time = 5;
        loop.runPending();
        Assert.same(['a', 'b'], seen);
        Assert.equals(-1.0, loop.nextDue());
    }

    function testBudgetKeepsTheRest() {
        var time = 0.0;
        final loop = new Loop(() -> time);
        final seen:Array<Int> = [];
        for (i in 0...4) loop.post(() -> {
            seen.push(i);
            time += 1;
        });
        Assert.isTrue(loop.runPending(1.5));
        Assert.same([0, 1], seen);
        loop.post(() -> seen.push(9));
        Assert.isFalse(loop.runPending());
        Assert.same([0, 1, 2, 3, 9], seen);
    }

    function testAnErrorDoesNotStopTheLoop() {
        final loop = new Loop(() -> 0);
        final errors:Array<String> = [];
        loop.onError = e -> errors.push(e.message);
        var ran = false;
        loop.post(() -> throw 'boom');
        loop.post(() -> ran = true);
        loop.runPending();
        Assert.isTrue(ran);
        Assert.same(['boom'], errors);
    }

    #if target.threaded
    function testPostFromThreads() {
        final loop = new Loop(haxe.Timer.stamp);
        final runner = new hxls.host.BlockingLoop(loop);
        var count = 0;
        final total = 4 * 250;
        for (t in 0...4) {
            sys.thread.Thread.create(() -> {
                for (i in 0...250) loop.post(() -> {
                    count++;
                    if (count == total) runner.stop();
                });
            });
        }
        // A way out if a task was lost
        loop.delay(5, () -> runner.stop());
        runner.run();
        Assert.equals(total, count);
    }

    function testBlockingLoopWakesForTimers() {
        final loop = new Loop(haxe.Timer.stamp);
        final runner = new hxls.host.BlockingLoop(loop);
        final start = haxe.Timer.stamp();
        var at = -1.0;
        loop.delay(0.05, () -> {
            at = haxe.Timer.stamp() - start;
            runner.stop();
        });
        runner.run();
        Assert.isTrue(at >= 0.04 && at < 1, 'the timer ran after $at s');
    }
    #end

}
