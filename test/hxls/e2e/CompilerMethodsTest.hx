package hxls.e2e;

import haxe.display.Protocol;
import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/**
 * The methods a compiler may or may not have: the ones of Haxe 5 that
 * were brought to the 4.3 of the fork. Nothing is checked with a
 * compiler that does not announce them.
 */
class CompilerMethodsTest extends utest.Test {

    static function method(name:String):HaxeRequestMethod<Any, Response<Any>> {
        return new HaxeRequestMethod<Any, Response<Any>>(name);
    }

    @:timeout(120000)
    function testSymbolsStatisticsAndCache(async:Async) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            final compiler = session.server.compiler;
            if (!ok || !compiler.supports('display/documentSymbols')) {
                Sys.println('    (this compiler has no display/documentSymbols: skipped)');
                session.stop(() -> async.done());
                return;
            }
            var step = 0;
            final failed = (error:hxls.core.compiler.CompilerSession.CompilerError) -> {
                Assert.fail('step $step: ${error.message}');
                step = -1;
            };
            compiler.call(method('display/documentSymbols'), { file: session.path('src/Shape.hx') }, result -> {
                // One entry per file, with its symbols
                final files = Fields.asArray(result) ?? [];
                Assert.equals(1, files.length);
                final names = [for (symbol in (Fields.array(files[0], 'symbols') ?? [])) Fields.string(symbol, 'name')];
                // The arguments of the functions come too: only the declarations are looked at
                final wanted = ['Shape', 'area', 'Circle', 'radius', 'new', 'scaled'];
                Assert.same(wanted, wanted.filter(name -> names.contains(name)), 'the symbols are ' + names.join(', '));
                step = 1;
            }, failed);
            compiler.call(method('display/workspaceSymbols'), { filter: 'Circ' }, result -> {
                final files = Fields.asArray(result) ?? [];
                final found:Array<String> = [];
                for (file in files) {
                    for (symbol in (Fields.array(file, 'symbols') ?? [])) found.push(Fields.string(symbol, 'name'));
                }
                Assert.isTrue(found.contains('Circle'), 'Circle is among ' + found.join(', '));
                step = 2;
            }, failed);
            compiler.call(method('display/statistics'), { file: session.path('src/Shape.hx') }, result -> {
                final files = Fields.asArray(result) ?? [];
                Assert.isTrue(files.length > 0, 'statistics came for a file');
                step = 3;
            }, failed);
            compiler.call(method('server/setCwd'), { dir: session.root }, _ -> step = 4, failed);
            compiler.call(method('server/resetState'), null, result -> {
                Assert.isTrue(Fields.bool(result, 'success', false));
                step = 5;
            }, failed);
            compiler.call(method('server/resetCache'), null, result -> {
                Assert.isTrue(Fields.bool(result, 'success', false));
                step = 6;
            }, failed);
            // The compiler still works once its cache was emptied
            compiler.call(method('display/documentSymbols'), { file: session.path('src/Main.hx') }, result -> {
                Assert.isTrue((Fields.asArray(result) ?? []).length > 0);
                step = 7;
            }, failed);
            session.waitFor(() -> step == 7 || step == -1, 60, _ -> {
                Assert.equals(7, step);
                session.stop(() -> async.done());
            });
        });
    }

}
