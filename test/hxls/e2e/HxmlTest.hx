package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** Completion and hover in hxml files. */
class HxmlTest extends utest.Test {

    function complete(text:String, line:Int, character:Int, async:Async, check:(labels:Array<String>) -> Void) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            session.notify('textDocument/didOpen', { textDocument: { uri: session.uri('build.hxml'), languageId: 'hxml', version: 1, text: text } });
            session.request('textDocument/completion', {
                textDocument: { uri: session.uri('build.hxml') },
                position: { line: line, character: character }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                check([for (item in (Fields.array(response.result, 'items') ?? [])) Fields.string(item, 'label') ?? '']);
                session.stop(() -> async.done());
            });
        });
    }

    @:timeout(120000)
    function testFlags(async:Async) {
        complete('-cp src\n-', 1, 1, async, labels -> {
            // A flag is shown with what it takes
            Assert.isTrue(labels.filter(label -> StringTools.startsWith(label, '--main ')).length == 1, labels.slice(0, 12).join(' | '));
            Assert.isTrue(labels.filter(label -> StringTools.startsWith(label, '--class-path ')).length == 1, labels.slice(0, 12).join(' | '));
        });
    }

    @:timeout(120000)
    function testDefines(async:Async) {
        complete('-cp src\n-D ', 1, 3, async, labels -> Assert.isTrue(labels.contains('analyzer-optimize'), labels.slice(0, 12).join(' | ')));
    }

    @:timeout(120000)
    function testPaths(async:Async) {
        // Read from the folder of the project, through the backend
        complete('-cp ', 0, 4, async, labels -> Assert.same(['src', '..'], labels));
    }

    @:timeout(120000)
    function testHover(async:Async) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            session.notify('textDocument/didOpen', {
                textDocument: { uri: session.uri('build.hxml'), languageId: 'hxml', version: 1, text: '--class-path src\n-D analyzer-optimize\n' }
            });
            session.request('textDocument/hover', { textDocument: { uri: session.uri('build.hxml') }, position: { line: 0, character: 5 } }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final value = Fields.string(Fields.get(response.result, 'contents'), 'value') ?? '';
                Assert.isTrue(value.toLowerCase().indexOf('directory') != -1, value);
                session.request('textDocument/hover', { textDocument: { uri: session.uri('build.hxml') }, position: { line: 1, character: 8 } }, define -> {
                    final told = Fields.string(Fields.get(define.result, 'contents'), 'value') ?? '';
                    Assert.isTrue(told.toLowerCase().indexOf('optimiz') != -1, told);
                    session.stop(() -> async.done());
                });
            });
        });
    }

}
