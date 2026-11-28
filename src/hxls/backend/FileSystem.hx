package hxls.backend;

import haxe.io.Bytes;

typedef FileStat = {
    var size:Float;
    /** Last change, in milliseconds since 1970. */
    var modified:Float;
    var isDirectory:Bool;
}

/** Files, by absolute path. Nothing throws: what cannot be read is null. */
interface FileSystem {

    function exists(path:String):Bool;

    function stat(path:String):Null<FileStat>;

    function readText(path:String):Null<String>;

    function readBytes(path:String):Null<Bytes>;

    /** The names of what a folder holds, or null when it is not one. */
    function readDirectory(path:String):Null<Array<String>>;

}
