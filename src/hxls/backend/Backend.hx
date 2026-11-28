package hxls.backend;

/**
 * Everything the server asks of the system it runs on. The core of the
 * server (`hxls.core`) never reaches the system by itself: it goes through
 * a backend, so the same core runs on a native target, on node, inside an
 * app, or against a fake in a test.
 *
 * A backend delivers what it reads (output of a process, bytes of a
 * socket, of the standard input) on the loop of the server, never on a
 * thread of its own.
 */
interface Backend {

    var fileSystem(default, null):FileSystem;

    var processes(default, null):Processes;

    /** Null where there is no socket to listen on. */
    var sockets(default, null):Null<Sockets>;

    /** The time, in seconds. Only differences between two calls mean something. */
    function now():Float;

    /** A variable of the environment, or null. */
    function env(name:String):Null<String>;

    /** A line for whoever watches the server itself (not the client): the standard error of a command line server. */
    function log(message:String):Void;

    /** `windows`, `mac` or `linux`. */
    function systemName():String;

}
