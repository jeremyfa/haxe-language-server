package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** What is read from the text of a document: symbols, folding, growing selection, formatting. And the symbols of the project. */
class SyntaxTest extends utest.Test {

    function with(async:Async, then:(session:Session, done:() -> Void) -> Void) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            then(session, () -> session.stop(() -> async.done()));
        });
    }

    @:timeout(120000)
    function testDocumentSymbols(async:Async) {
        with(async, (session, done) -> {
            session.open('src/Shape.hx');
            session.request('textDocument/documentSymbol', { textDocument: { uri: session.uri('src/Shape.hx') } }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final symbols = Fields.asArray(response.result) ?? [];
                Assert.same(['Shape', 'Circle'], [for (symbol in symbols) Fields.string(symbol, 'name')]);
                if (symbols.length == 2) {
                    final members = [for (child in (Fields.array(symbols[1], 'children') ?? [])) Fields.string(child, 'name')];
                    Assert.same(['radius', 'new', 'area', 'scaled'], members);
                    Assert.equals(9, Fields.int(Fields.path(symbols[1], ['selectionRange', 'start']), 'line', -1));
                }
                done();
            });
        });
    }

    @:timeout(120000)
    function testFoldingAndSelection(async:Async) {
        with(async, (session, done) -> {
            session.open('src/Shape.hx');
            session.request('textDocument/foldingRange', { textDocument: { uri: session.uri('src/Shape.hx') } }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final ranges = Fields.asArray(response.result) ?? [];
                final starts = [for (range in ranges) Fields.int(range, 'startLine', -1)];
                // The interface, the class and each of its functions
                for (line in [1, 9, 13, 17, 22]) Assert.isTrue(starts.contains(line), 'a fold starts at line $line: $starts');
                // On `radius` of `return Math.PI * radius * radius;`
                session.request('textDocument/selectionRange', {
                    textDocument: { uri: session.uri('src/Shape.hx') },
                    positions: [{ line: 18, character: 28 }]
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final found = Fields.asArray(response.result) ?? [];
                    Assert.equals(1, found.length);
                    var depth = 0;
                    var selection:Null<Any> = found.length > 0 ? found[0] : null;
                    var first = selection;
                    while (selection != null) {
                        depth++;
                        selection = Fields.get(selection, 'parent');
                    }
                    Assert.isTrue(depth >= 4, 'the selection grows $depth times');
                    // It starts with the name itself
                    Assert.equals(25, Fields.int(Fields.path(first, ['range', 'start']), 'character', -1));
                    Assert.equals(31, Fields.int(Fields.path(first, ['range', 'end']), 'character', -1));
                    done();
                });
            });
        });
    }

    @:timeout(120000)
    function testFormatting(async:Async) {
        with(async, (session, done) -> {
            session.open('src/Main.hx', 'class Main{\n  static function main( ){\n      trace( "é" ) ;\n  }\n}\n');
            session.request('textDocument/formatting', {
                textDocument: { uri: session.uri('src/Main.hx') },
                options: { tabSize: 4, insertSpaces: true }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final edits = Fields.asArray(response.result) ?? [];
                Assert.equals(1, edits.length);
                // No hxformat.json in the project: the indentation is the one the editor asks for
                if (edits.length == 1) {
                    Assert.equals('class Main {\n    static function main() {\n        trace("é");\n    }\n}\n', Fields.string(edits[0], 'newText'));
                }
                // A text that is already as the formatter writes it is left alone
                session.change('src/Main.hx', 2, 'class Main {\n    static function main() {\n        trace("é");\n    }\n}\n');
                session.request('textDocument/formatting', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    options: { tabSize: 4, insertSpaces: true }
                }, again -> {
                    Assert.same([], Fields.asArray(again.result));
                    done();
                });
            });
        });
    }

    @:timeout(120000)
    function testWorkspaceSymbols(async:Async) {
        with(async, (session, done) -> {
            session.request('workspace/symbol', { query: 'Circ' }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final names = [for (symbol in (Fields.asArray(response.result) ?? [])) Fields.string(symbol, 'name')];
                Assert.isTrue(names.contains('Circle'), 'Circle is among ' + names.join(', '));
                done();
            });
        });
    }

}
