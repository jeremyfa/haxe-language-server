package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** Packages a project leaves out of the completion of names, with `-D toplevel-completion-exclude=` in its arguments. */
class ExcludeTest extends utest.Test {

    function complete(text:String, line:Int, character:Int, trigger:Null<String>, async:Async, check:(labels:Array<String>, session:Session, done:() -> Void) -> Void) {
        final session = new Session('exclude');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            session.open('src/Main.hx', text);
            final context:Any = trigger != null ? { triggerKind: 2, triggerCharacter: trigger } : { triggerKind: 1 };
            session.request('textDocument/completion', {
                textDocument: { uri: session.uri('src/Main.hx') },
                position: { line: line, character: character },
                context: context
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                check([for (item in (Fields.array(response.result, 'items') ?? [])) Fields.string(item, 'label') ?? ''], session,
                    () -> session.stop(() -> async.done()));
            });
        });
    }

    @:timeout(120000)
    function testANameTypedOnItsOwn(async:Async) {
        complete('class Main {\n    static function main() {\n        Textu\n    }\n}\n', 2, 13, null, async, (labels, _, done) -> {
            final textures = labels.filter(label -> StringTools.startsWith(label, 'Texture'));
            // The one of the game is proposed, the one of the package left out is not
            Assert.same(['Texture - game.Texture'], textures);
            final under = labels.filter(label -> label.indexOf('internal.') != -1);
            Assert.same([], under, 'nothing of a package under the one left out');
            done();
        });
    }

    @:timeout(120000)
    function testAnImportedTypeOfThatPackageStillWorks(async:Async) {
        final text = 'import internal.Texture;\n\nclass Main {\n    static function main() {\n        final texture = new Texture();\n        texture.\n    }\n}\n';
        // Fields after a dot
        complete(text, 5, 16, '.', async, (labels, session, done) -> {
            Assert.isTrue(labels.contains('handle'), labels.join(', '));
            // And what it is, when hovered
            session.request('textDocument/hover', { textDocument: { uri: session.uri('src/Main.hx') }, position: { line: 4, character: 30 } }, response -> {
                final value = Fields.string(Fields.get(response.result, 'contents'), 'value') ?? '';
                Assert.isTrue(value.indexOf('internal.Texture') != -1 || value.indexOf('class Texture') != -1, value);
                done();
            });
        });
    }

    @:timeout(120000)
    function testThePackageIsCompletedOnceItIsTyped(async:Async) {
        complete('import internal.\n\nclass Main {\n    static function main() {}\n}\n', 0, 16, '.', async, (labels, _, done) -> {
            Assert.isTrue(labels.contains('Texture'), labels.join(', '));
            Assert.isTrue(labels.contains('deep'), labels.join(', '));
            done();
        });
    }

}
