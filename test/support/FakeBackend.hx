package support;

import haxe.io.Bytes;
import hxls.backend.Backend;
import hxls.backend.FileSystem;
import hxls.backend.Processes;

/** A backend of memory: files that are given, a clock that is moved by hand, no process. */
class FakeBackend implements Backend implements FileSystem implements Processes {

    public var fileSystem(default, null):FileSystem;

    public var processes(default, null):Processes;

    public var sockets(default, null):Null<hxls.backend.Sockets> = null;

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

    public function stat(path:String, callback:(stat:Null<FileStat>) -> Void):Void {
        final text = files.get(path);
        callback(text == null ? null : { size: Bytes.ofString(text).length, modified: 0, isDirectory: false });
    }

    public function readText(path:String, callback:(text:Null<String>) -> Void):Void {
        callback(files.get(path));
    }

    public function readBytes(path:String, callback:(bytes:Null<Bytes>) -> Void):Void {
        final text = files.get(path);
        callback(text == null ? null : Bytes.ofString(text));
    }

    public function readDirectory(path:String, callback:(names:Null<Array<String>>) -> Void):Void {
        final prefix = StringTools.endsWith(path, '/') ? path : path + '/';
        final result:Array<String> = [];
        for (file in files.keys()) {
            if (!StringTools.startsWith(file, prefix)) continue;
            final name = file.substr(prefix.length).split('/')[0];
            if (!result.contains(name)) result.push(name);
        }
        result.sort(Reflect.compare);
        callback(result.length > 0 ? result : null);
    }

    public function start(command:String, args:Array<String>, events:ProcessEvents):ProcessHandle {
        // Nothing can be run here: told the way a backend tells a command that does not exist
        if (events.onError != null) events.onError('Could not start $command');
        if (events.onExit != null) events.onExit(-1);
        return new FakeProcess();
    }

}

private class FakeProcess implements ProcessHandle {

    public function new() {}

    public function write(data:Bytes):Void {}

    public function closeInput():Void {}

    public function kill():Void {}

}
