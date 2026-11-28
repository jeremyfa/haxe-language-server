package support;

import haxe.io.Bytes;
import hxls.backend.Backend;
import hxls.backend.FileSystem;
import hxls.backend.Processes;

/** A backend of memory: files that are given, a clock that is moved by hand, no process. */
class FakeBackend implements Backend implements FileSystem implements Processes {

    public var fileSystem(default, null):FileSystem;

    public var processes(default, null):Processes;

    public var time:Float = 0;

    public final files:Map<String, String> = new Map();

    public final logs:Array<String> = [];

    public final variables:Map<String, String> = new Map();

    public function new() {
        fileSystem = this;
        processes = this;
    }

    public function now():Float return time;

    public function env(name:String):Null<String> return variables.get(name);

    public function log(message:String):Void logs.push(message);

    public function systemName():String return 'Test';

    public function exists(path:String):Bool return files.exists(path);

    public function stat(path:String):Null<FileStat> {
        final text = files.get(path);
        return text == null ? null : { size: Bytes.ofString(text).length, modified: 0, isDirectory: false };
    }

    public function readText(path:String):Null<String> return files.get(path);

    public function readBytes(path:String):Null<Bytes> {
        final text = files.get(path);
        return text == null ? null : Bytes.ofString(text);
    }

    public function readDirectory(path:String):Null<Array<String>> {
        final prefix = StringTools.endsWith(path, '/') ? path : path + '/';
        final result:Array<String> = [];
        for (file in files.keys()) {
            if (!StringTools.startsWith(file, prefix)) continue;
            final name = file.substr(prefix.length).split('/')[0];
            if (!result.contains(name)) result.push(name);
        }
        result.sort(Reflect.compare);
        return result;
    }

    public function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle {
        throw 'No process in a test backend';
    }

}
