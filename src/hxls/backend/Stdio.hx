package hxls.backend;

import haxe.io.Bytes;

/** The standard input and output of the server itself, for a server run as a command. */
interface Stdio {

    /** Starts reading. `onData` and `onEnd` are called on the loop of the server. */
    function read(onData:(data:Bytes) -> Void, onEnd:() -> Void):Void;

    function write(data:Bytes):Void;

}
