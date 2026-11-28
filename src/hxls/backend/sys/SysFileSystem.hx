package hxls.backend.sys;

#if (sys && !nodejs)
import haxe.io.Bytes;
import hxls.backend.FileSystem;
import hxls.core.Loop;

/**
 * Files through the `sys` package. The read is done at the call, which
 * holds nobody: on these targets the server has a thread of its own. The
 * result still comes through the loop, as on every backend.
 */
class SysFileSystem implements FileSystem {

    final loop:Loop;

    public function new(loop:Loop) {
        this.loop = loop;
    }

    public function stat(path:String, callback:(stat:Null<FileStat>) -> Void):Void {
        var result:Null<FileStat> = null;
        try {
            if (sys.FileSystem.exists(path)) {
                final stat = sys.FileSystem.stat(path);
                result = { size: stat.size, modified: stat.mtime.getTime(), isDirectory: sys.FileSystem.isDirectory(path) };
            }
        }
        catch (e:haxe.Exception) {}
        loop.post(() -> callback(result));
    }

    public function readText(path:String, callback:(text:Null<String>) -> Void):Void {
        final result = try sys.io.File.getContent(path) catch (e:haxe.Exception) null;
        loop.post(() -> callback(result));
    }

    public function readBytes(path:String, callback:(bytes:Null<Bytes>) -> Void):Void {
        final result = try sys.io.File.getBytes(path) catch (e:haxe.Exception) null;
        loop.post(() -> callback(result));
    }

    public function readDirectory(path:String, callback:(names:Null<Array<String>>) -> Void):Void {
        final result = try (sys.FileSystem.isDirectory(path) ? sys.FileSystem.readDirectory(path) : null) catch (e:haxe.Exception) null;
        loop.post(() -> callback(result));
    }

}
#end
