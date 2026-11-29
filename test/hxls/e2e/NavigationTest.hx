package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** From a name to what it names and back, with a real compiler. */
class NavigationTest extends utest.Test {

    static inline final MAIN:String = 'import Shape.Circle;\n\nclass Main {\n    static function main() {\n        final circle = new Circle(2);\n        trace(circle.scaled(2).area());\n        final shape:Shape = circle;\n        shape.area();\n    }\n}\n';

    function with(async:Async, then:(session:Session, done:() -> Void) -> Void) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            session.open('src/Main.hx', MAIN);
            then(session, () -> session.stop(() -> async.done()));
        });
    }

    static function at(session:Session, line:Int, character:Int):Any {
        return { textDocument: { uri: session.uri('src/Main.hx') }, position: { line: line, character: character } };
    }

    @:timeout(120000)
    function testDefinitionOfATypeNamedInAnImport(async:Async) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            session.open('src/Main.hx', 'import Shape.Circle;\nimport Shape;\n\nclass Main {\n    static function main() {\n        new Circle(2);\n    }\n}\n');
            // On `Shape` of `import Shape;`: the declaration of the type, not the start of its file
            session.request('textDocument/definition', at(session, 1, 9), response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final links = Fields.asArray(response.result) ?? [];
                Assert.equals(1, links.length);
                if (links.length == 1) {
                    Assert.equals(session.uri('src/Shape.hx'), Fields.string(links[0], 'targetUri'));
                    final selection:{start:{line:Int, character:Int}, end:{line:Int, character:Int}} = Fields.get(links[0], 'targetSelectionRange');
                    final line = session.read('src/Shape.hx').split('\n')[selection.start.line];
                    Assert.equals('Shape', line.substring(selection.start.character, selection.end.character), line);
                    Assert.isTrue(selection.start.line > 0, 'line ${selection.start.line}');
                }
                session.stop(() -> async.done());
            });
        });
    }

    @:timeout(120000)
    function testDefinition(async:Async) {
        with(async, (session, done) -> {
            // On `Circle` of `new Circle(2)`
            session.request('textDocument/definition', at(session, 4, 30), response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final links = Fields.asArray(response.result) ?? [];
                Assert.equals(1, links.length);
                if (links.length == 1) {
                    Assert.equals(session.uri('src/Shape.hx'), Fields.string(links[0], 'targetUri'));
                    final selection:{start:{line:Int, character:Int}, end:{line:Int, character:Int}} = Fields.get(links[0], 'targetSelectionRange');
                    Assert.equals(9, selection.start.line);
                    Assert.equals(6, selection.start.character);
                    Assert.equals(12, selection.end.character);
                    // What is shown is the whole class, read from a file that is not open
                    final whole:{start:{line:Int, character:Int}, end:{line:Int, character:Int}} = Fields.get(links[0], 'targetRange');
                    Assert.equals(9, whole.start.line);
                    Assert.isTrue(whole.end.line > 20, 'the class ends at line ${whole.end.line}');
                }
                done();
            });
        });
    }

    @:timeout(120000)
    function testReferencesAndImplementation(async:Async) {
        with(async, (session, done) -> {
            // On `scaled` of `circle.scaled(2)`
            final params:Any = at(session, 5, 23);
            Reflect.setField(params, 'context', { includeDeclaration: true });
            session.request('textDocument/references', params, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final locations = Fields.asArray(response.result) ?? [];
                final places = [for (location in locations) haxe.io.Path.withoutDirectory(Fields.string(location, 'uri') ?? '') + ':' + Fields.path(location, ['range', 'start', 'line'])];
                places.sort(Reflect.compare);
                Assert.same(['Main.hx:5', 'Shape.hx:22'], places);
                // On `area` called through the interface: where the method is written for real
                session.request('textDocument/implementation', at(session, 7, 16), response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final found = Fields.asArray(response.result) ?? [];
                    Assert.equals(1, found.length);
                    if (found.length == 1) Assert.equals(17, Fields.int(Fields.path(found[0], ['range', 'start']), 'line', -1));
                    done();
                });
            });
        });
    }

    @:timeout(120000)
    function testRename(async:Async) {
        with(async, (session, done) -> {
            session.request('textDocument/prepareRename', at(session, 5, 23), prepared -> {
                Assert.isNull(prepared.error);
                Assert.equals('scaled', Fields.string(prepared.result, 'placeholder'));
                final params:Any = at(session, 5, 23);
                Reflect.setField(params, 'newName', 'grown');
                session.request('textDocument/rename', params, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final changes = Fields.get(response.result, 'changes');
                    final inMain = Fields.array(changes, session.uri('src/Main.hx')) ?? [];
                    final inShape = Fields.array(changes, session.uri('src/Shape.hx')) ?? [];
                    Assert.equals(1, inMain.length);
                    Assert.equals(1, inShape.length);
                    if (inMain.length == 1) {
                        Assert.equals('grown', Fields.string(inMain[0], 'newText'));
                        Assert.equals(21, Fields.int(Fields.path(inMain[0], ['range', 'start']), 'character', -1));
                    }
                    if (inShape.length == 1) Assert.equals(22, Fields.int(Fields.path(inShape[0], ['range', 'start']), 'line', -1));
                    // A keyword is not something to rename, a name that is not one of Haxe is refused
                    session.request('textDocument/prepareRename', at(session, 4, 9), refused -> {
                        Assert.notNull(refused.error);
                        final bad:Any = at(session, 5, 23);
                        Reflect.setField(bad, 'newName', 'not a name');
                        session.request('textDocument/rename', bad, wrong -> {
                            Assert.notNull(wrong.error);
                            done();
                        });
                    });
                });
            });
        });
    }

    @:timeout(120000)
    function testRenamingATypeTakesItsFileAlong(async:Async) {
        final session = new Session('simple');
        // A client that can rename files
        session.capabilities = { workspace: { workspaceEdit: { documentChanges: true, resourceOperations: ['create', 'rename', 'delete'] } } };
        session.start(ok -> {
            Assert.isTrue(ok);
            session.open('src/Main.hx', 'class Main {\n    static function main() {\n        final shape:Shape = null;\n    }\n}\n');
            final params:Any = { textDocument: { uri: session.uri('src/Main.hx') }, position: { line: 2, character: 22 }, newName: 'Figure' };
            session.request('textDocument/rename', params, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final operations = Fields.array(response.result, 'documentChanges') ?? [];
                final renames = operations.filter(operation -> Fields.string(operation, 'kind') == 'rename');
                Assert.equals(1, renames.length, haxe.Json.stringify(response.result));
                if (renames.length == 1) {
                    Assert.equals(session.uri('src/Shape.hx'), Fields.string(renames[0], 'oldUri'));
                    Assert.equals(session.uri('src/Figure.hx'), Fields.string(renames[0], 'newUri'));
                }
                session.stop(() -> async.done());
            });
        });
    }

}
