package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/**
 * What the server writes in the log of the client: how long the project
 * took to read, what the check of the whole project found, each line with
 * its level. Once the client asks for it, each request the compiler
 * answered is told with its file, its line and how long it took.
 */
class OutputTest extends utest.Test {

    static inline final MAIN:String = 'class Main {\n    static function main() {\n        var v:Int = Dep.value();\n        trace(v);\n    }\n}\n';

    static inline final DEP:String = "class Dep {\n    public static function value():Int {\n        return 'a';\n    }\n}\n";

    static function makeProject():Void {
        final folder = haxe.io.Path.join([Sys.getCwd(), 'build/test-output']);
        sys.FileSystem.createDirectory(folder + '/src');
        sys.io.File.saveContent(folder + '/build.hxml', '-cp src\n-main Main\n--interp\n');
        sys.io.File.saveContent(folder + '/src/Main.hx', MAIN);
        sys.io.File.saveContent(folder + '/src/Dep.hx', DEP);
    }

    /** The log line that starts with `start`, or null. */
    static function logLine(session:Session, start:String):Null<Any> {
        for (n in session.notifications('window/logMessage')) {
            final message:String = Reflect.field(n, 'message');
            if (message != null && StringTools.startsWith(message, start)) return n;
        }
        return null;
    }

    @:timeout(120000)
    function testTheLogAndTheTraceOfRequests(async:Async) {
        makeProject();
        final session = new Session('../../build/test-output');
        session.start(null, ok -> {
            Assert.isTrue(ok, 'the compiler is ready');
            session.waitFor(() -> logLine(session, 'Check of the whole project:') != null, 30, ok -> {
                final read = logLine(session, 'The project was read in ');
                Assert.notNull(read, 'the time of the reading is told: ' + haxe.Json.stringify(session.notifications('window/logMessage')));
                if (read != null) Assert.equals(3, Reflect.field(read, 'type'));
                final check = logLine(session, 'Check of the whole project:');
                Assert.equals('Check of the whole project: 1 error in 1 file', Reflect.field(check, 'message'));
                Assert.notNull(logLine(session, 'Starting Haxe '), 'the start of the compiler is told');
                // Nothing is traced until the client asks
                Assert.equals(0, session.notifications('haxe/requestDone').length);
                session.notify('haxe/traceRequests', { on: true });
                session.open('src/Main.hx', MAIN);
                session.request('textDocument/hover', { textDocument: { uri: session.uri('src/Main.hx') }, position: { line: 2, character: 25 } }, _ -> {
                    session.waitFor(() -> {
                        for (n in session.notifications('haxe/requestDone')) if (Reflect.field(n, 'label') == 'display/hover') return true;
                        return false;
                    }, 10, ok -> {
                        Assert.isTrue(ok, 'the hover is traced: ' + haxe.Json.stringify(session.notifications('haxe/requestDone')));
                        for (n in session.notifications('haxe/requestDone')) {
                            if (Reflect.field(n, 'label') != 'display/hover') continue;
                            final file:String = Reflect.field(n, 'file');
                            Assert.isTrue(file != null && StringTools.endsWith(file, 'Main.hx'), file);
                            Assert.equals(3, Reflect.field(n, 'line'));
                            final seconds:Float = Reflect.field(n, 'seconds');
                            Assert.isTrue(seconds >= 0 && seconds < 30, Std.string(seconds));
                            Assert.equals(false, Reflect.field(n, 'failed'));
                        }
                        session.stop(() -> async.done());
                    });
                });
            });
        });
    }

}
