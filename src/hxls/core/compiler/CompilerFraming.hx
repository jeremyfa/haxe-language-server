package hxls.core.compiler;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;

/**
 * How a request is written to a compiler server and how its answers are
 * read, the same over standard input and output and over a socket: four
 * bytes of length, low byte first, then that many bytes.
 */
class CompilerFraming {

    var pending:Bytes = Bytes.alloc(0);

    public function new() {}

    /** A request: its arguments one per line, then what stands for the standard input when there is some. */
    public static function encode(args:Array<String>, ?stdin:String):Bytes {
        final body = new BytesBuffer();
        for (arg in args) {
            body.addString(arg);
            body.addByte('\n'.code);
        }
        if (stdin != null) {
            body.addByte(1);
            body.addString(stdin);
        }
        final content = body.getBytes();
        final out = Bytes.alloc(4 + content.length);
        out.setInt32(0, content.length);
        out.blit(4, content, 0, content.length);
        return out;
    }

    /** Takes bytes that were read, and answers the messages that are complete, in order. */
    public function push(data:Bytes):Array<String> {
        final result:Array<String> = [];
        if (pending.length == 0) pending = data;
        else {
            final joined = new BytesBuffer();
            joined.add(pending);
            joined.add(data);
            pending = joined.getBytes();
        }
        var at = 0;
        while (pending.length - at >= 4) {
            final length = pending.getInt32(at);
            if (length < 0 || pending.length - at - 4 < length) break;
            result.push(pending.getString(at + 4, length));
            at += 4 + length;
        }
        if (at > 0) pending = pending.sub(at, pending.length - at);
        return result;
    }

    /** What was read and is not a whole message: the words of a compiler that failed before it could answer. */
    public function rest():String {
        return pending.length == 0 ? '' : pending.toString();
    }

}
