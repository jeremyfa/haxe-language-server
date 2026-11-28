package hxls;

import hxls.core.workspace.Document;
import utest.Assert;

class DocumentTest extends utest.Test {

    function doc(text:String):Document {
        return new Document(new languageServerProtocol.textdocument.TextDocument.DocumentUri('file:///a/B.hx'), 'haxe', 1, text);
    }

    function testPositions() {
        final d = doc('ab\ncd\r\nef\rg');
        Assert.equals(4, d.lineCount);
        Assert.same({ line: 0, character: 0 }, d.positionAt(0));
        Assert.same({ line: 0, character: 2 }, d.positionAt(2));
        Assert.same({ line: 1, character: 0 }, d.positionAt(3));
        Assert.same({ line: 2, character: 1 }, d.positionAt(8));
        Assert.same({ line: 3, character: 1 }, d.positionAt(99));
        Assert.equals(3, d.offsetAt({ line: 1, character: 0 }));
        Assert.equals(7, d.offsetAt({ line: 2, character: 0 }));
        // Past the end of a line stops at the start of the next one
        Assert.equals(3, d.offsetAt({ line: 0, character: 50 }));
        Assert.equals(d.text.length, d.offsetAt({ line: 9, character: 0 }));
        Assert.equals('cd\r\n', d.lineAt(1));
        Assert.equals('g', d.lineAt(3));
    }

    function testIncrementalChanges() {
        final d = doc('class A {\n    var x:Int;\n}\n');
        final before = d.revision;
        d.update([
            { range: { start: { line: 1, character: 8 }, end: { line: 1, character: 9 } }, text: 'value' },
            { range: { start: { line: 0, character: 6 }, end: { line: 0, character: 7 } }, text: 'Main' }
        ], 2);
        Assert.equals('class Main {\n    var value:Int;\n}\n', d.text);
        Assert.equals(2, d.version);
        Assert.notEquals(before, d.revision);
        d.update([{ range: { start: { line: 1, character: 0 }, end: { line: 2, character: 0 } }, text: '' }], 3);
        Assert.equals('class Main {\n}\n', d.text);
        Assert.equals(3, d.lineCount);
        d.update([{ text: 'whole' }], 4);
        Assert.equals('whole', d.text);
        Assert.equals(1, d.lineCount);
    }

    function testWhatTheCompilerCounts() {
        // The emoji takes two units in the editor and one character for the compiler
        final d = doc('a😀b\nc😀😀d');
        Assert.equals(0, d.toCompilerOffset(0));
        Assert.equals(1, d.toCompilerOffset(1));
        Assert.equals(2, d.toCompilerOffset(3));
        Assert.equals(3, d.toCompilerOffset(4));
        Assert.equals(3, d.fromCompilerOffset(2));
        Assert.equals(4, d.fromCompilerOffset(3));
        Assert.same({ line: 1, character: 5 }, d.fromCompilerPosition({ line: 1, character: 3 }));
        Assert.same({ line: 0, character: 1 }, d.fromCompilerPosition({ line: 0, character: 1 }));
        final plain = doc('héllo');
        Assert.equals(3, plain.toCompilerOffset(3));
        Assert.same({ line: 0, character: 3 }, plain.fromCompilerPosition({ line: 0, character: 3 }));
    }

}
