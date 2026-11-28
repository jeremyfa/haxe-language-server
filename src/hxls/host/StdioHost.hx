package hxls.host;

import hxls.backend.Backend;
import hxls.backend.Stdio;
import hxls.core.Loop;
import hxls.core.Server;

/**
 * The server as a command: the Language Server Protocol on its standard
 * input and output, for an editor that launches it as a process.
 */
class StdioHost {

    public final server:Server;

    final framing:LspFraming = new LspFraming();

    /** Called once the client asked the server to exit, with the code to exit with. */
    public var onExit:(code:Int) -> Void = _ -> {};

    public function new(backend:Backend, stdio:Stdio, loop:Loop) {
        server = new Server(backend, loop);
        server.onMessage = message -> stdio.write(LspFraming.encode(haxe.Json.stringify(message)));
        server.onExit = code -> onExit(code);
        stdio.read(data -> {
            for (json in framing.push(data)) {
                var message:Null<jsonrpc.Types.Message> = null;
                try {
                    message = haxe.Json.parse(json);
                }
                catch (e:haxe.Exception) {
                    backend.log('A message that is not JSON was dropped: ${e.message}');
                }
                if (message != null) server.handleMessage(message);
            }
        }, () -> {
            // The client went away without a word
            onExit(server.shutdownRequested ? 0 : 1);
        });
    }

}
