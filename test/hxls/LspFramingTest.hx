package hxls;

import haxe.io.Bytes;
import hxls.host.LspFraming;
import utest.Assert;

class LspFramingTest extends utest.Test {

    function testEncode() {
        Assert.equals('Content-Length: 2\r\n\r\n{}', LspFraming.encode('{}').toString());
        // The length is in bytes, not in characters
        Assert.equals('Content-Length: 4\r\n\r\n"é"', LspFraming.encode('"é"').toString());
    }

    function testWholeMessages() {
        final framing = new LspFraming();
        final data = Bytes.ofString('Content-Length: 2\r\n\r\n{}Content-Length: 7\r\nContent-Type: x\r\n\r\n{"a":1}');
        Assert.same(['{}', '{"a":1}'], framing.push(data));
    }

    function testAnyCut() {
        final text = 'Content-Length: 13\r\n\r\n{"t":"héé"}content-length:2\r\n\r\n[]';
        final whole = Bytes.ofString(text);
        // Cut at every byte, in the headers, in the body, in the middle of a character
        for (cut in 1...whole.length) {
            final framing = new LspFraming();
            final got = framing.push(whole.sub(0, cut)).concat(framing.push(whole.sub(cut, whole.length - cut)));
            Assert.same(['{"t":"héé"}', '[]'], got, 'cut at $cut');
        }
    }

    function testByteByByte() {
        final whole = Bytes.ofString('Content-Length: 4\r\n\r\ntrueContent-Length: 1\r\n\r\n1');
        final framing = new LspFraming();
        var got:Array<String> = [];
        for (i in 0...whole.length) got = got.concat(framing.push(whole.sub(i, 1)));
        Assert.same(['true', '1'], got);
    }

}
