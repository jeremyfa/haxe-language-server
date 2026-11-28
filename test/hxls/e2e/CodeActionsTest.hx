package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** What the server proposes to do to the code, and what it shows next to it: code actions, code lenses, inlay hints, colors. */
class CodeActionsTest extends utest.Test {

    function with(text:String, async:Async, then:(session:Session, done:() -> Void) -> Void, ?settings:Any) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            if (settings != null) session.notify('workspace/didChangeConfiguration', { settings: { haxe: settings } });
            session.open('src/Main.hx', text);
            then(session, () -> session.stop(() -> async.done()));
        });
    }

    /** Waits for diagnostics of the document, then asks the code actions for the whole of it. */
    function actions(session:Session, then:(titles:Array<String>, actions:Array<Any>) -> Void) {
        session.waitFor(() -> {
            final found = session.diagnostics('src/Main.hx');
            return found != null && found.length > 0;
        }, 30, _ -> {
            final diagnostics = session.diagnostics('src/Main.hx') ?? [];
            session.request('textDocument/codeAction', {
                textDocument: { uri: session.uri('src/Main.hx') },
                range: { start: { line: 0, character: 0 }, end: { line: 50, character: 0 } },
                context: { diagnostics: diagnostics }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final found = Fields.asArray(response.result) ?? [];
                then([for (action in found) Fields.string(action, 'title') ?? ''], found);
            });
        });
    }

    @:timeout(120000)
    function testUnusedImport(async:Async) {
        with('import Shape.Circle;\nimport haxe.Json;\n\nclass Main {\n    static function main() {\n        trace(new Circle(1));\n    }\n}\n', async,
            (session, done) -> actions(session, (titles, found) -> {
                Assert.isTrue(titles.contains('Remove unused import/using'), titles.join(' | '));
                Assert.isTrue(titles.contains('Organize imports/usings'), titles.join(' | '));
                final remove = found.filter(action -> Fields.string(action, 'title') == 'Remove unused import/using')[0];
                final edits = Fields.array(Fields.path(remove, ['edit', 'documentChanges', '0']), 'edits')
                    ?? Fields.array(Fields.path(remove, ['edit', 'changes']), session.uri('src/Main.hx')) ?? [];
                Assert.isTrue(edits.length > 0 || Fields.get(remove, 'edit') != null, haxe.Json.stringify(remove));
                done();
            }));
    }

    @:timeout(120000)
    function testUnresolvedIdentifier(async:Async) {
        with('class Main {\n    static function main() {\n        trace(new Circle(1));\n    }\n}\n', async, (session, done) -> actions(session, (titles, _) -> {
            Assert.isTrue(titles.filter(title -> title.indexOf('Import Shape.Circle') != -1).length > 0, titles.join(' | '));
            done();
        }));
    }

    @:timeout(120000)
    function testCodeLensAndColors(async:Async) {
        with('class Main {\n    static final RED = 0xFF0000;\n    static function main() {\n        helper();\n        helper();\n    }\n    static function helper() {}\n}\n',
            async, (session, done) -> {
                session.request('textDocument/codeLens', { textDocument: { uri: session.uri('src/Main.hx') } }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final titles = [for (lens in (Fields.asArray(response.result) ?? [])) Fields.string(Fields.get(lens, 'command'), 'title')];
                    Assert.isTrue(titles.contains('2 references'), titles.join(' | '));
                    session.request('textDocument/documentColor', { textDocument: { uri: session.uri('src/Main.hx') } }, colors -> {
                        Assert.isNull(colors.error, colors.error != null ? colors.error.message : '');
                        final found = Fields.asArray(colors.result) ?? [];
                        Assert.equals(1, found.length);
                        if (found.length == 1) Assert.equals(1.0, Fields.float(Fields.get(found[0], 'color'), 'red', -1));
                        done();
                    });
                });
            }, { enableCodeLens: true });
    }

    @:timeout(120000)
    function testInlayHints(async:Async) {
        with('import Shape.Circle;\n\nclass Main {\n    static function main() {\n        final circle = new Circle(2);\n        final bigger = circle.scaled(3);\n    }\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 8, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final labels = [for (hint in (Fields.asArray(response.result) ?? [])) haxe.Json.stringify(Fields.get(hint, 'label'))];
                    final all = labels.join(' ');
                    // The types of the two variables, and the names of the arguments they are made with
                    Assert.isTrue(all.indexOf('Circle') != -1, all);
                    Assert.isTrue(all.indexOf('factor') != -1, all);
                    done();
                });
            }, { inlayHints: { variableTypes: true, parameterNames: true, parameterTypes: false, functionReturnTypes: false, conditionals: false } });
    }

}
