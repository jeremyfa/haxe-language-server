package hxls.backend;

import haxe.io.Bytes;

typedef FileStat = {
    var size:Float;

    /** When the file was last written, in milliseconds. */
    var modified:Float;
    var isDirectory:Bool;
}

/**
 * Reading files. Nothing here answers right away: each call gives its
 * result later, on the loop of the server, so that a backend is free to
 * read without holding the thread it shares with an application.
 */
interface FileSystem {

    /** What a path is, or null when there is nothing there. */
    function stat(path:String, callback:(stat:Null<FileStat>) -> Void):Void;

    /** The text of a file, or null when it could not be read. */
    function readText(path:String, callback:(text:Null<String>) -> Void):Void;

    function readBytes(path:String, callback:(bytes:Null<Bytes>) -> Void):Void;

    /** The names of what a directory holds, or null when it is not one. */
    function readDirectory(path:String, callback:(names:Null<Array<String>>) -> Void):Void;

}
