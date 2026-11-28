package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** What an editor asks while someone types: completion, hover, signature help. With a real compiler. */
class InteractionTest extends utest.Test {

    /** A text with `|` where the caret is: the text without it, and the position of the caret. */
    static function caret(marked:String):{text:String, position:{line:Int, character:Int}} {
        final at = marked.indexOf('|');
        final before = marked.substr(0, at);
        final lines = before.split('\n');
        return { text: before + marked.substr(at + 1), position: { line: lines.length - 1, character: lines[lines.length - 1].length } };
    }

    static function main(body:String):String {
        return 'import Shape.Circle;\n\nclass Main {\n    static function main() {\n        final circle = new Circle(2);\n$body\n    }\n}\n';
    }

    function with(body:String, async:Async, then:(session:Session, position:{line:Int, character:Int}, done:() -> Void) -> Void) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            final marked = caret(main(body));
            session.open('src/Main.hx', marked.text);
            then(session, marked.position, () -> session.stop(() -> async.done()));
        });
    }

    @:timeout(120000)
    function testCompletionOfFields(async:Async) {
        with('        circle.|', async, (session, position, done) -> {
            session.request('textDocument/completion', {
                textDocument: { uri: session.uri('src/Main.hx') },
                position: position,
                context: { triggerKind: 2, triggerCharacter: '.' }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final items = Fields.array(response.result, 'items') ?? [];
                final labels = [for (item in items) Fields.string(item, 'label')];
                for (wanted in ['area', 'scaled', 'radius']) Assert.isTrue(labels.contains(wanted), '$wanted is among ${labels.join(", ")}');
                final scaled = items.filter(item -> Fields.string(item, 'label') == 'scaled')[0];
                if (scaled == null) {
                    done();
                    return;
                }
                // The details come when the item is shown
                session.request('completionItem/resolve', scaled, resolved -> {
                    Assert.isNull(resolved.error);
                    final detail = Fields.string(resolved.result, 'detail') ?? '';
                    final documentation = Fields.string(Fields.get(resolved.result, 'documentation'), 'value') ?? '';
                    Assert.isTrue(detail.indexOf('Circle') != -1 || documentation.indexOf('times as wide') != -1,
                        'the resolved item tells more: ' + haxe.Json.stringify(resolved.result));
                    done();
                });
            });
        });
    }

    @:timeout(120000)
    function testCompletionOfLocals(async:Async) {
        with('        cir|', async, (session, position, done) -> {
            session.request('textDocument/completion', {
                textDocument: { uri: session.uri('src/Main.hx') },
                position: position,
                context: { triggerKind: 1 }
            }, response -> {
                Assert.isNull(response.error);
                final labels = [for (item in (Fields.array(response.result, 'items') ?? [])) Fields.string(item, 'label')];
                Assert.isTrue(labels.contains('circle'), 'circle is among the ${labels.length} items');
                // A type is shown with the module it comes from
                Assert.isTrue(labels.contains('Circle - Shape.Circle'), 'Circle is among the ${labels.length} items');
                done();
            });
        });
    }

    @:timeout(120000)
    function testHover(async:Async) {
        with('        circle.sca|led(2);', async, (session, position, done) -> {
            session.request('textDocument/hover', { textDocument: { uri: session.uri('src/Main.hx') }, position: position }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final value = Fields.string(Fields.get(response.result, 'contents'), 'value') ?? '';
                Assert.isTrue(value.indexOf('function scaled(factor:Float):Circle') != -1, 'the hover tells the function: $value');
                Assert.isTrue(value.indexOf('times as wide') != -1, 'the hover tells its documentation: $value');
                final range:Null<{start:{line:Int, character:Int}, end:{line:Int, character:Int}}> = Fields.get(response.result, 'range');
                Assert.notNull(range);
                if (range != null) {
                    // The whole access, from its object
                    Assert.equals(8, range.start.character);
                    Assert.equals(21, range.end.character);
                }
                done();
            });
        });
    }

    @:timeout(120000)
    function testSignatureHelp(async:Async) {
        with('        circle.scaled(|', async, (session, position, done) -> {
            session.request('textDocument/signatureHelp', {
                textDocument: { uri: session.uri('src/Main.hx') },
                position: position,
                context: { triggerKind: 2, triggerCharacter: '(', isRetrigger: false }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final signatures = Fields.array(response.result, 'signatures') ?? [];
                Assert.equals(1, signatures.length);
                if (signatures.length > 0) {
                    Assert.equals('(factor:Float) -> Circle', Fields.string(signatures[0], 'label'));
                }
                Assert.equals(0, Fields.int(response.result, 'activeParameter', -1));
                done();
            });
        });
    }

}
