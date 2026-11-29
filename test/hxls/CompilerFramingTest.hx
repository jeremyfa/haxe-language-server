package hxls;

import haxe.io.Bytes;
import hxls.core.compiler.CompilerFraming;
import utest.Assert;

class CompilerFramingTest extends utest.Test {

    function testWhatKeepsAProjectFromBeingRead() {
        final problem = hxls.core.compiler.CompilerSession.projectProblem;
        // A library that is not there: nothing of the project can be asked
        Assert.equals('Error: Cannot process [linc_sdl]: Library linc_sdl version dev is not installed',
            problem('\nError: Cannot process [linc_sdl]: Library linc_sdl version dev is not installed\n'));
        // An error in the code is told where it is, by the diagnostics
        Assert.isNull(problem('src/Main.hx:3: characters 9-13 : Unknown identifier : nope'));
        Assert.isNull(problem('Warning : something\nsrc/Main.hx:3: characters 9-13 : Unknown identifier : nope'));
        Assert.isNull(problem(''));
    }

    function testEncode() {
        final bytes = CompilerFraming.encode(['--cwd', 'é']);
        // Four bytes of length, low byte first, then one argument per line
        Assert.equals(9, bytes.getInt32(0));
        Assert.equals(13, bytes.length);
        Assert.equals('--cwd\né\n', bytes.getString(4, 9));
        final withInput = CompilerFraming.encode(['a'], 'text');
        Assert.equals(7, withInput.getInt32(0));
        Assert.equals(1, withInput.get(6));
        Assert.equals('text', withInput.getString(7, 4));
    }

    function frame(text:String):Bytes {
        final body = Bytes.ofString(text);
        final out = Bytes.alloc(4 + body.length);
        out.setInt32(0, body.length);
        out.blit(4, body, 0, body.length);
        return out;
    }

    function testAnyCut() {
        final a = frame('{"é":1}');
        final b = frame('');
        final c = frame('third');
        final whole = Bytes.alloc(a.length + b.length + c.length);
        whole.blit(0, a, 0, a.length);
        whole.blit(a.length, b, 0, b.length);
        whole.blit(a.length + b.length, c, 0, c.length);
        for (cut in 1...whole.length) {
            final framing = new CompilerFraming();
            final got = framing.push(whole.sub(0, cut)).concat(framing.push(whole.sub(cut, whole.length - cut)));
            Assert.same(['{"é":1}', '', 'third'], got, 'cut at $cut');
            Assert.equals('', framing.rest());
        }
    }

    function testWhatIsNotAMessageIsKept() {
        final framing = new CompilerFraming();
        // A compiler that ends on a wrong argument writes plain words
        Assert.same([], framing.push(Bytes.ofString("unknown option '--nope'.")));
        Assert.equals("unknown option '--nope'.", framing.rest());
    }

}
