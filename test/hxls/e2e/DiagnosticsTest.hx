package hxls.e2e;

import support.Session;
import utest.Assert;
import utest.Async;

/** Diagnostics with a real compiler, over each of the two ways to talk with it. */
class DiagnosticsTest extends utest.Test {

    static inline final BROKEN:String = 'class Main {\n    static function main() {\n        // 😀 é\n        final n:Int = "😀é" + nope;\n    }\n}\n';

    static inline final FIXED:String = 'class Main {\n    static function main() {\n        final n:Int = 3;\n        trace(n);\n    }\n}\n';

    @:timeout(120000)
    function testOverTheDefault(async:Async) {
        // Standard input and output with Haxe 4, a socket with Haxe 5
        run('auto', async);
    }

    @:timeout(120000)
    function testOverSocket(async:Async) {
        run('socket', async);
    }

    function run(transport:String, async:Async) {
        final session = new Session('simple');
        session.start({ transport: transport }, ok -> {
            Assert.isTrue(ok, 'the compiler is ready: ' + haxe.Json.stringify(session.notifications('haxe/serverStatus')));
            if (!ok) {
                async.done();
                return;
            }
            Assert.isTrue(session.server.compiler.supports('display/diagnostics'));
            // The file on the disk is fine, the text in the editor is not
            session.open('src/Main.hx', BROKEN);
            session.waitFor(() -> {
                final found = session.diagnostics('src/Main.hx');
                return found != null && found.length > 0;
            }, 30, ok -> {
                Assert.isTrue(ok, 'diagnostics came for the text of the editor');
                final found = session.diagnostics('src/Main.hx');
                if (found != null && found.length > 0) {
                    final first = found[0];
                    Assert.equals('Unknown identifier : nope', first.message);
                    Assert.equals(3, first.range.start.line);
                    // After a character that takes two units in the editor and one for the compiler
                    Assert.equals(30, first.range.start.character);
                    Assert.equals(34, first.range.end.character);
                }
                session.change('src/Main.hx', 2, FIXED);
                session.waitFor(() -> {
                    final found = session.diagnostics('src/Main.hx');
                    return found != null && found.length == 0;
                }, 30, ok -> {
                    Assert.isTrue(ok, 'the diagnostics went away with the error: ' + haxe.Json.stringify(session.diagnostics('src/Main.hx')));
                    session.stop(() -> async.done());
                });
            });
        });
    }

}
