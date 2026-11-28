package hxls.host;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;

/**
 * The framing of the Language Server Protocol over a stream of bytes: a
 * header block (`Content-Length: N`, then an empty line), then N bytes of
 * JSON in UTF-8.
 */
class LspFraming {

    var pending:Bytes = Bytes.alloc(0);

    /** The length of the body that is waited for, or -1 while its headers are not complete. */
    var bodyLength:Int = -1;

    public function new() {}

    /** A message as the bytes to write. */
    public static function encode(json:String):Bytes {
        final body = Bytes.ofString(json);
        final header = Bytes.ofString('Content-Length: ' + body.length + '\r\n\r\n');
        final out = Bytes.alloc(header.length + body.length);
        out.blit(0, header, 0, header.length);
        out.blit(header.length, body, 0, body.length);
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
        while (true) {
            if (bodyLength < 0) {
                final end = headerEnd(pending, at);
                if (end < 0) break;
                bodyLength = contentLength(pending.getString(at, end - at));
                at = end + 4;
                // Headers without a length: nothing can be read after them, they are skipped
                if (bodyLength < 0) continue;
            }
            if (pending.length - at < bodyLength) break;
            result.push(pending.getString(at, bodyLength));
            at += bodyLength;
            bodyLength = -1;
        }
        pending = at == 0 ? pending : pending.sub(at, pending.length - at);
        return result;
    }

    /** Where the empty line that ends the headers starts, from `from`, or -1. */
    static function headerEnd(bytes:Bytes, from:Int):Int {
        var i = from;
        final last = bytes.length - 4;
        while (i <= last) {
            if (bytes.get(i) == 13 && bytes.get(i + 1) == 10 && bytes.get(i + 2) == 13 && bytes.get(i + 3) == 10) return i;
            i++;
        }
        return -1;
    }

    static function contentLength(headers:String):Int {
        for (line in headers.split('\r\n')) {
            final colon = line.indexOf(':');
            if (colon == -1) continue;
            if (StringTools.trim(line.substr(0, colon)).toLowerCase() == 'content-length') {
                final value = Std.parseInt(StringTools.trim(line.substr(colon + 1)));
                return value != null ? value : -1;
            }
        }
        return -1;
    }

}
