package hxls.backend;

import haxe.io.Bytes;

typedef SocketEvents = {
    /** The port that is listened on, once it is known. */
    var onListening:(port:Int) -> Void;

    /** Something connected: `socket` writes to it. Only the first connection is taken. */
    var onConnection:(socket:SocketHandle) -> Void;

    var onData:(data:Bytes) -> Void;

    /** The other end went away. */
    var ?onClose:() -> Void;

    var ?onError:(message:String) -> Void;
}

interface SocketHandle {

    function write(data:Bytes):Void;

    function close():Void;

}

/** What stops listening, and closes the connection when there is one. */
interface SocketListener {

    function close():Void;

}

/** Local TCP sockets: what a compiler of Haxe 5 talks through. */
interface Sockets {

    /** Listens on a free port of `host` and takes the first connection that comes. */
    function listenOnce(host:String, events:SocketEvents):SocketListener;

}
