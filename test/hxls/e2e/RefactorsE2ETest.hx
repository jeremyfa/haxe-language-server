package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/** The refactorings of the text offered as actions on the code, where they apply. */
class RefactorsE2ETest extends utest.Test {

    static inline final HERO:String = 'class Hero {\n\n    public var speed:Float = 1;\n\n    public function run(distance:Float):Bool {\n        var far = distance > speed;\n        trace(far);\n        return far;\n    }\n\n}\n\ntypedef Stats = {\n    var hp:Int;\n}\n';

    @:timeout(120000)
    function testTheActionsWhereTheyApply(async:Async) {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/test-refactors']);
        sys.FileSystem.createDirectory(folder + '/src');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Hero\n--interp\n');
        sys.io.File.saveContent(folder + '/src/Hero.hx', HERO);
        final session = new Session('../../build/test-refactors');
        session.start(null, ok -> {
            session.open('src/Hero.hx', HERO);
            final titles = (line:Int, character:Int, endLine:Int, endCharacter:Int, then:Array<String>->Void) -> {
                session.request('textDocument/codeAction', {
                    textDocument: { uri: session.uri('src/Hero.hx') },
                    range: { start: { line: line, character: character }, end: { line: endLine, character: endCharacter } },
                    context: { diagnostics: [] }
                }, response -> {
                    final list:Null<Array<Any>> = Reflect.field(response, 'result');
                    then(list == null ? [] : [for (action in list) Std.string(Reflect.field(action, 'title'))]);
                });
            };
            // On the name of the class: its interface; on the typedef: its own file; on statements: a method
            titles(0, 7, 0, 7, onClass -> {
                Assert.contains('Extract interface IHero', onClass);
                Assert.isFalse(onClass.contains('Move Hero to its own file'), 'the type the file is named after stays');
                titles(12, 9, 12, 9, onTypedef -> {
                    Assert.contains('Move Stats to its own file', onTypedef);
                    titles(5, 8, 6, 19, onStatements -> {
                        Assert.contains('Extract method', onStatements);
                        session.stop(() -> async.done());
                    });
                });
            });
        });
    }

}
