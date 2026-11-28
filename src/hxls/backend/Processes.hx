package hxls.backend;

import haxe.io.Bytes;

/** What a process tells while it runs. Every one is called on the loop of the server. */
typedef ProcessEvents = {
    var ?onStdout:(data:Bytes) -> Void;
    var ?onStderr:(data:Bytes) -> Void;
    /** The process ended. Nothing is told after this. */
    var ?onExit:(code:Int) -> Void;
    /** The process could not be started, or one of its pipes broke. */
    var ?onError:(message:String) -> Void;
}

interface ProcessHandle {

    /** Writes to the standard input of the process. */
    function write(data:Bytes):Void;

    function closeInput():Void;

    function kill():Void;

}

/**
 * Child processes with their three pipes. A process inherits the folder
 * and the environment of the server: what needs another folder is told so
 * in its arguments (the compiler takes `--cwd`).
 */
interface Processes {

    function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle;

}
