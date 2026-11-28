package hxls;

import hxls.core.Loop;
import hxls.host.StdioHost;

/** The server as a command line program: `haxe-language-server`, over its standard input and output. */
class Main {

    static function main():Void {
        #if js
        final loop = new Loop(() -> js.lib.Date.now() / 1000);
        new hxls.host.NodeLoop(loop);
        final backend = new hxls.backend.node.NodeBackend(loop);
        final host = new StdioHost(backend, backend.stdio(), loop);
        host.onExit = code -> {
            final process = hxls.backend.node.NodeApi.process();
            if (process != null) process.exit(code);
        };
        #elseif target.threaded
        final loop = new Loop(haxe.Timer.stamp);
        final runner = new hxls.host.BlockingLoop(loop);
        final backend = new hxls.backend.sys.SysBackend(loop);
        final host = new StdioHost(backend, backend.stdio(), loop);
        var exitCode = 0;
        host.onExit = code -> {
            exitCode = code;
            runner.stop();
        };
        runner.run();
        Sys.exit(exitCode);
        #else
        #error "The command line server needs node, or a target with threads"
        #end
    }

}
