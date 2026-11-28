package hxls.backend.node;

#if js
import haxe.Constraints.Function;
import js.lib.Uint8Array;

/**
 * The few pieces of node this backend calls, as the shapes of the
 * objects node gives. No library of externs is needed for them, and
 * nothing here is loaded before a backend is made: a program that also
 * runs where there is no node (a page in a browser) can hold this code.
 */
typedef NodeRequire = (module:String) -> Null<Any>;

typedef NodeEmitter = {
    function on(event:String, listener:Function):Any;
}

typedef NodeWritable = NodeEmitter & {
    function write(data:Any):Bool;
    function end():Void;
}

typedef NodeChildProcess = NodeEmitter & {
    var stdin:NodeWritable;
    var stdout:NodeEmitter;
    var stderr:NodeEmitter;
    function kill():Bool;
}

typedef NodeChildProcessModule = {
    function spawn(command:String, args:Array<String>, options:Any):NodeChildProcess;
}

typedef NodeStats = {
    var size:Float;
    var mtimeMs:Float;
    function isDirectory():Bool;
}

typedef NodeFsModule = {
    function stat(path:String, callback:(error:Null<Any>, stats:NodeStats) -> Void):Void;
    function readFile(path:String, options:Null<String>, callback:(error:Null<Any>, data:Any) -> Void):Void;
    function readdir(path:String, callback:(error:Null<Any>, names:Array<String>) -> Void):Void;
}

typedef NodeSocket = NodeEmitter & {
    function write(data:Any):Bool;
    function destroy():Void;
}

typedef NodeServer = NodeEmitter & {
    function listen(port:Int, host:String, callback:() -> Void):Void;
    function close():Void;
    function address():{port:Int};
}

typedef NodeNetModule = {
    function createServer():NodeServer;
}

typedef NodeProcess = {
    var env:haxe.DynamicAccess<String>;
    var platform:String;
    var stdin:NodeEmitter;
    var stdout:NodeWritable;
    var stderr:NodeWritable;
    function exit(code:Int):Void;
}

class NodeApi {

    /** The `require` of the module system of node, when the program is one of its modules. */
    public static function globalRequire():Null<NodeRequire> {
        return js.Syntax.code("(typeof require === 'function' ? require : null)");
    }

    public static function process():Null<NodeProcess> {
        return js.Syntax.code("(typeof process === 'object' ? process : null)");
    }

    /** What node read, as bytes of Haxe. */
    public static function toBytes(data:Uint8Array):haxe.io.Bytes {
        return haxe.io.Bytes.ofData(data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength));
    }

    /** Bytes of Haxe, as what node writes. */
    public static function fromBytes(bytes:haxe.io.Bytes):Uint8Array {
        return new Uint8Array(bytes.getData(), 0, bytes.length);
    }

    public static inline function setImmediate(task:() -> Void):Void {
        js.Syntax.code("setImmediate({0})", task);
    }

    public static inline function setTimeout(task:() -> Void, milliseconds:Int):Any {
        return js.Syntax.code("setTimeout({0}, {1})", task, milliseconds);
    }

    public static inline function clearTimeout(timer:Any):Void {
        js.Syntax.code("clearTimeout({0})", timer);
    }

}
#end
