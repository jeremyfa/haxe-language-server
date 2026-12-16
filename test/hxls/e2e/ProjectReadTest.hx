package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/**
 * A project the compiler cannot read: an init macro of it has an error. The
 * status tells the error, a check of the whole project does not make it go
 * away, and the project is read again once the file is fixed and saved.
 * An error of the code alone fails the build of the cache, not what the
 * requests type: the check goes through, and the error is told as any other.
 */
class ProjectReadTest extends utest.Test {

    static inline final MAIN:String = 'class Main {\n    static function main() {\n        trace(1);\n    }\n}\n';

    static inline final BOOM:String = 'class Boom {\n    public static function init() {\n        var count:Int = "three";\n    }\n}\n';

    static inline final BOOM_FIXED:String = 'class Boom {\n    public static function init() {\n        var count:Int = 3;\n    }\n}\n';

    static inline final MAIN_BROKEN:String = 'class Main {\n    static function main() {\n        trace(nope);\n    }\n}\n';

    /** A copy of a project that the test can write, in the build folder. */
    static function makeProject(name:String, main:String, withMacro:Bool):String {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/$name']);
        sys.FileSystem.createDirectory(folder + '/src');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Main\n' + (withMacro ? '--macro Boom.init()\n' : '') + '--interp\n');
        sys.io.File.saveContent(folder + '/src/Main.hx', main);
        sys.io.File.saveContent(folder + '/src/Boom.hx', BOOM);
        return folder;
    }

    static function status(session:Session):Any {
        final all = session.notifications('haxe/serverStatus');
        return all.length == 0 ? null : all[all.length - 1];
    }

    /** Whether a check of the whole project ran and is over. */
    static function checked(session:Session):Bool {
        var started = false;
        for (n in session.notifications('haxe/globalDiagnostics')) {
            if (Reflect.field(n, 'running') == true) started = true;
            else if (started) return true;
        }
        return false;
    }

    @:timeout(120000)
    function testABrokenInitMacroIsToldAndReadAgain(async:Async) {
        final folder = makeProject('test-project-read', MAIN, true);
        // `Session` takes a fixture by its name under test/fixture
        final session = new Session('../../build/test-project-read');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready: ' + haxe.Json.stringify(session.notifications('haxe/serverStatus')));
            final told:Null<String> = Reflect.field(status(session), 'cacheError');
            Assert.notNull(told, 'the error of the code is told: ' + haxe.Json.stringify(status(session)));
            if (told != null) {
                Assert.isTrue(told.indexOf('Boom.hx:3:') != -1, told);
                Assert.isTrue(told.indexOf('String should be Int') != -1, told);
            }
            // A check of the whole project cannot read it either: the error stays told
            session.notify('haxe/runGlobalDiagnostics', {});
            session.waitFor(() -> checked(session), 30, _ -> {
                Assert.notNull(Reflect.field(status(session), 'cacheError'), 'still told after a check: ' + haxe.Json.stringify(status(session)));
                // Fixed on the disk and saved: the project is read again, without an error this time
                sys.io.File.saveContent(folder + '/src/Boom.hx', BOOM_FIXED);
                session.open('src/Boom.hx', BOOM_FIXED);
                session.notify('textDocument/didSave', { textDocument: { uri: session.uri('src/Boom.hx') } });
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
        });
    }

    @:timeout(120000)
    function testAnErrorOfTheCodeDoesNotKeepTheProjectFromBeingRead(async:Async) {
        makeProject('test-project-code-error', MAIN_BROKEN, false);
        final session = new Session('../../build/test-project-code-error');
        final main = session.uri('src/Main.hx');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready');
            // The check that follows the build of the cache goes through: the error is told for its file, and not as
            // one that keeps the project from being read
            session.waitFor(() -> {
                if (!checked(session)) return false;
                for (n in session.notifications('textDocument/publishDiagnostics')) {
                    if (Reflect.field(n, 'uri') != main) continue;
                    final list:Array<Any> = Reflect.field(n, 'diagnostics');
                    for (d in list) if (Std.string(Reflect.field(d, 'message')).indexOf('Unknown identifier') != -1) return true;
                }
                return false;
            }, 30, ok -> {
                Assert.isTrue(ok, 'the error of Main.hx is published: ' + haxe.Json.stringify(session.notifications('textDocument/publishDiagnostics')));
                session.waitFor(() -> Reflect.field(status(session), 'cacheError') == null, 10, ok -> {
                    Assert.isTrue(ok, 'not told as keeping the project from being read: ' + haxe.Json.stringify(status(session)));
                    session.stop(() -> async.done());
                });
            });
        });
    }

}
