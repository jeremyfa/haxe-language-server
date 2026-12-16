package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/**
 * A project the compiler cannot read because of an error in its code: the
 * status tells the error, and the project is read again once the file is
 * fixed and saved.
 */
class ProjectReadTest extends utest.Test {

    static inline final BROKEN:String = 'class Main {\n    static function main() {\n        trace(nope);\n    }\n}\n';

    static inline final FIXED:String = 'class Main {\n    static function main() {\n        trace(1);\n    }\n}\n';

    /** A copy of a project that the test can write, in the build folder. */
    static function makeProject():String {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/test-project-read']);
        sys.FileSystem.createDirectory(folder + '/src');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Main\n--interp\n');
        sys.io.File.saveContent(folder + '/src/Main.hx', BROKEN);
        return folder;
    }

    static function status(session:Session):Any {
        final all = session.notifications('haxe/serverStatus');
        return all.length == 0 ? null : all[all.length - 1];
    }

    @:timeout(120000)
    function testAnErrorInTheCodeIsToldAndReadAgain(async:Async) {
        final folder = makeProject();
        // `Session` takes a fixture by its name under test/fixture
        final session = new Session('../../build/test-project-read');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready: ' + haxe.Json.stringify(session.notifications('haxe/serverStatus')));
            final told:Null<String> = Reflect.field(status(session), 'cacheError');
            Assert.notNull(told, 'the error of the code is told: ' + haxe.Json.stringify(status(session)));
            if (told != null) {
                Assert.isTrue(told.indexOf('Main.hx:3:') != -1, told);
                Assert.isTrue(told.indexOf('Unknown identifier : nope') != -1, told);
            }
            // Fixed on the disk and saved: the project is read again, without an error this time
            sys.io.File.saveContent(folder + '/src/Main.hx', FIXED);
            session.open('src/Main.hx', FIXED);
            session.notify('textDocument/didSave', { textDocument: { uri: session.uri('src/Main.hx') } });
            session.waitFor(() -> {
                final all = session.notifications('haxe/serverStatus');
                var readAgain = false;
                for (i in 0...all.length) if (Reflect.field(all[i], 'state') == 'cache') readAgain = true;
                final last = status(session);
                return readAgain && Reflect.field(last, 'state') == 'ready' && Reflect.field(last, 'cacheError') == null;
            }, 60, ok -> {
                Assert.isTrue(ok, 'the project was read again: ' + haxe.Json.stringify(session.notifications('haxe/serverStatus')));
                session.stop(() -> async.done());
            });
        });
    }

}
