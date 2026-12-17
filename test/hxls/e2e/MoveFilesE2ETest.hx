package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/** A Haxe file moved to another folder: the client is given the edits before it moves the file. */
class MoveFilesE2ETest extends utest.Test {

    @:timeout(120000)
    function testTheEditsOfAMove(async:Async) {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/test-move-files']);
        sys.FileSystem.createDirectory(folder + '/src/game');
        sys.FileSystem.createDirectory(folder + '/src/ui');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Main\n--interp\n');
        sys.io.File.saveContent(folder + '/src/Main.hx', 'class Main {\n    static function main() {\n        new game.Hero();\n    }\n}\n');
        sys.io.File.saveContent(folder + '/src/game/Hero.hx', 'package game;\n\nclass Hero {\n    public function new() {}\n}\n');
        final session = new Session('../../build/test-move-files');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready');
            session.request('workspace/willRenameFiles', { files: [{ oldUri: session.uri('src/game/Hero.hx'), newUri: session.uri('src/ui/Hero.hx') }] }, response -> {
                final changes:haxe.DynamicAccess<Array<Any>> = Reflect.field(Reflect.field(response, 'result'), 'changes');
                Assert.notNull(changes, haxe.Json.stringify(response));
                if (changes != null) {
                    final hero = changes.get(session.uri('src/game/Hero.hx'));
                    final main = changes.get(session.uri('src/Main.hx'));
                    Assert.equals('package ui;', hero != null ? Reflect.field(hero[0], 'newText') : null);
                    Assert.equals('ui.Hero', main != null ? Reflect.field(main[0], 'newText') : null);
                }
                session.stop(() -> async.done());
            });
        });
    }

}
