package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/**
 * The check of the whole project: a file that is not open, changed on the
 * disk, has its error published once the project is checked, and the error
 * goes away once the file is fixed. The client is told when a check runs.
 */
class GlobalCheckTest extends utest.Test {

    static inline final MAIN:String = 'class Main {\n    static function main() {\n        var v:Int = Dep.value();\n        trace(v);\n    }\n}\n';

    static inline final DEP:String = 'class Dep {\n    public static function value():Int {\n        return 1;\n    }\n}\n';

    static inline final DEP_BROKEN:String = "class Dep {\n    public static function value():Int {\n        return 'a';\n    }\n}\n";

    static function makeProject():String {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/test-global-check']);
        sys.FileSystem.createDirectory(folder + '/src');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Main\n--interp\n');
        sys.io.File.saveContent(folder + '/src/Main.hx', MAIN);
        sys.io.File.saveContent(folder + '/src/Dep.hx', DEP);
        return folder;
    }

    /** The errors last published for a file. */
    static function errorsOf(session:Session, uri:String):Null<Array<Any>> {
        var last:Null<Array<Any>> = null;
        for (n in session.notifications('textDocument/publishDiagnostics')) {
            if (Reflect.field(n, 'uri') != uri) continue;
            final list:Array<Any> = Reflect.field(n, 'diagnostics');
            last = [for (d in list) if (Reflect.field(d, 'severity') == 1) d];
        }
        return last;
    }

    /** Whether a check ran and is over: told running, then not, since `from` notifications of that kind. */
    static function checked(session:Session, from:Int):Bool {
        final all = session.notifications('haxe/globalDiagnostics');
        var started = false;
        for (i in from...all.length) {
            if (Reflect.field(all[i], 'running') == true) started = true;
            else if (started) return true;
        }
        return false;
    }

    function changed(session:Session, file:String):Void {
        session.notify('workspace/didChangeWatchedFiles', { changes: [{ uri: session.uri(file), type: 2 }] });
    }

    @:timeout(120000)
    function testAClosedFileIsChecked(async:Async) {
        final folder = makeProject();
        final session = new Session('../../build/test-global-check');
        final dep = session.uri('src/Dep.hx');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready');
            // The project is checked once it is read
            session.waitFor(() -> checked(session, 0), 30, ok -> {
                Assert.isTrue(ok, 'a first check: ' + haxe.Json.stringify(session.notifications('haxe/globalDiagnostics')));
                final errors = errorsOf(session, dep);
                Assert.isTrue(errors == null || errors.length == 0, 'no error at first');
                sys.io.File.saveContent(folder + '/src/Dep.hx', DEP_BROKEN);
                changed(session, 'src/Dep.hx');
                final from = session.notifications('haxe/globalDiagnostics').length;
                session.notify('haxe/runGlobalDiagnostics', {});
                session.waitFor(() -> checked(session, from) && errorsOf(session, dep) != null && errorsOf(session, dep).length > 0, 30, ok -> {
                    Assert.isTrue(ok, 'the error of the closed file is published: ' + haxe.Json.stringify(session.notifications('textDocument/publishDiagnostics')));
                    final told = errorsOf(session, dep);
                    if (told != null && told.length > 0) Assert.isTrue(Std.string(Reflect.field(told[0], 'message')).indexOf('String should be Int') != -1, haxe.Json.stringify(told));
                    sys.io.File.saveContent(folder + '/src/Dep.hx', DEP);
                    changed(session, 'src/Dep.hx');
                    final again = session.notifications('haxe/globalDiagnostics').length;
                    session.notify('haxe/runGlobalDiagnostics', {});
                    session.waitFor(() -> checked(session, again) && errorsOf(session, dep) != null && errorsOf(session, dep).length == 0, 30, ok -> {
                        Assert.isTrue(ok, 'the error is gone once the file is fixed');
                        session.stop(() -> async.done());
                    });
                });
            });
        });
    }

}
