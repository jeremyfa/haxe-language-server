package hxls.e2e;

import hxls.core.util.Fields;
import support.Session;
import utest.Assert;
import utest.Async;

/** What the server proposes to do to the code, and what it shows next to it: code actions, code lenses, inlay hints, colors. */
class CodeActionsTest extends utest.Test {

    function with(text:String, async:Async, then:(session:Session, done:() -> Void) -> Void, ?settings:Any) {
        final session = new Session('simple');
        session.start(ok -> {
            Assert.isTrue(ok);
            if (!ok) {
                async.done();
                return;
            }
            if (settings != null) session.notify('workspace/didChangeConfiguration', { settings: { haxe: settings } });
            session.open('src/Main.hx', text);
            then(session, () -> session.stop(() -> async.done()));
        });
    }

    /** Waits for diagnostics of the document, then asks the code actions for the whole of it. */
    function actions(session:Session, then:(titles:Array<String>, actions:Array<Any>) -> Void) {
        session.waitFor(() -> {
            final found = session.diagnostics('src/Main.hx');
            return found != null && found.length > 0;
        }, 30, _ -> {
            final diagnostics = session.diagnostics('src/Main.hx') ?? [];
            session.request('textDocument/codeAction', {
                textDocument: { uri: session.uri('src/Main.hx') },
                range: { start: { line: 0, character: 0 }, end: { line: 50, character: 0 } },
                context: { diagnostics: diagnostics }
            }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                final found = Fields.asArray(response.result) ?? [];
                then([for (action in found) Fields.string(action, 'title') ?? ''], found);
            });
        });
    }

    @:timeout(120000)
    function testUnusedImport(async:Async) {
        with('import Shape.Circle;\nimport haxe.Json;\n\nclass Main {\n    static function main() {\n        trace(new Circle(1));\n    }\n}\n', async,
            (session, done) -> actions(session, (titles, found) -> {
                Assert.isTrue(titles.contains('Remove unused import/using'), titles.join(' | '));
                Assert.isTrue(titles.contains('Organize imports/usings'), titles.join(' | '));
                final remove = found.filter(action -> Fields.string(action, 'title') == 'Remove unused import/using')[0];
                final edits = Fields.array(Fields.path(remove, ['edit', 'documentChanges', '0']), 'edits')
                    ?? Fields.array(Fields.path(remove, ['edit', 'changes']), session.uri('src/Main.hx')) ?? [];
                Assert.isTrue(edits.length > 0 || Fields.get(remove, 'edit') != null, haxe.Json.stringify(remove));
                done();
            }));
    }

    @:timeout(120000)
    function testUnresolvedIdentifier(async:Async) {
        with('class Main {\n    static function main() {\n        trace(new Circle(1));\n    }\n}\n', async, (session, done) -> actions(session, (titles, _) -> {
            Assert.isTrue(titles.filter(title -> title.indexOf('Import Shape.Circle') != -1).length > 0, titles.join(' | '));
            done();
        }));
    }

    @:timeout(120000)
    function testCodeLensAndColors(async:Async) {
        with('class Main {\n    static final RED = 0xFF0000;\n    static function main() {\n        helper();\n        helper();\n    }\n    static function helper() {}\n}\n',
            async, (session, done) -> {
                session.request('textDocument/codeLens', { textDocument: { uri: session.uri('src/Main.hx') } }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final titles = [for (lens in (Fields.asArray(response.result) ?? [])) Fields.string(Fields.get(lens, 'command'), 'title')];
                    Assert.isTrue(titles.contains('2 references'), titles.join(' | '));
                    session.request('textDocument/documentColor', { textDocument: { uri: session.uri('src/Main.hx') } }, colors -> {
                        Assert.isNull(colors.error, colors.error != null ? colors.error.message : '');
                        final found = Fields.asArray(colors.result) ?? [];
                        Assert.equals(1, found.length);
                        if (found.length == 1) Assert.equals(1.0, Fields.float(Fields.get(found[0], 'color'), 'red', -1));
                        done();
                    });
                });
            }, { enableCodeLens: true });
    }

    @:timeout(120000)
    function testInlayHints(async:Async) {
        with('import Shape.Circle;\n\nclass Main {\n    static function main() {\n        final circle = new Circle(2);\n        final bigger = circle.scaled(3);\n    }\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 8, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final labels = [for (hint in (Fields.asArray(response.result) ?? [])) haxe.Json.stringify(Fields.get(hint, 'label'))];
                    final all = labels.join(' ');
                    // The types of the two variables, and the names of the arguments they are made with
                    Assert.isTrue(all.indexOf('Circle') != -1, all);
                    Assert.isTrue(all.indexOf('factor') != -1, all);
                    done();
                });
            }, { inlayHints: { variableTypes: true, parameterNames: true, parameterTypes: false, functionReturnTypes: false, conditionals: false } });
    }

    /** The compiler of the test tells what the names of a file are, and what its code leaves unwritten. */
    static function compilerTells(session:Session, method:String):Bool {
        return @:privateAccess session.server.compiler.supports(method);
    }

    @:timeout(120000)
    function testInlayHintsOfAFunction(async:Async) {
        with('import Shape.Circle;\n\nclass Main {\n    static function main() {\n        final circle = make(2);\n        final radius = 3;\n        make(radius);\n    }\n    static function make(radius:Float) {\n        return new Circle(radius);\n    }\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 12, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final told = [for (hint in (Fields.asArray(response.result) ?? []))
                        Fields.int(Fields.get(hint, 'position'), 'line', -1) + ':' + Fields.int(Fields.get(hint, 'position'), 'character', -1) + ' ' + Fields.string(hint, 'label')];
                    final all = told.join(' | ');
                    Assert.isTrue(told.contains('4:20 :Circle'), all);
                    Assert.isTrue(told.contains('5:20 :Int'), all);
                    Assert.isTrue(told.contains('4:28 radius:'), all);
                    if (compilerTells(session, 'display/inlayHints')) {
                        // What a function returns, after its arguments
                        Assert.isTrue(told.contains('3:26 :Void'), all);
                        Assert.isTrue(told.contains('8:38 :Circle'), all);
                        // A value already called as the argument tells nothing more
                        Assert.equals(0, told.filter(hint -> StringTools.startsWith(hint, '6:13')).length, all);
                    }
                    done();
                });
            }, { inlayHints: { variableTypes: true, parameterNames: true, parameterTypes: false, functionReturnTypes: true, conditionals: false } });
    }

    @:timeout(120000)
    function testTheNameOfAnArgumentGoesBeforeTheQuoteOfAString(async:Async) {
        with('class Main {\n    static function main() {\n        final who = "you";\n        say(\'hello\');\n        say(\'hello $$who\');\n        say(\'$$who\');\n        say("hello");\n    }\n    static function say(value:String) {}\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 10, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final told = [for (hint in (Fields.asArray(response.result) ?? []))
                        Fields.int(Fields.get(hint, 'position'), 'line', -1) + ':' + Fields.int(Fields.get(hint, 'position'), 'character', -1) + ' ' + Fields.string(hint, 'label')];
                    if (compilerTells(session, 'display/inlayHints')) {
                        Assert.same(['3:12 value:', '4:12 value:', '5:12 value:', '6:12 value:'], told);
                    }
                    done();
                });
            }, { inlayHints: { variableTypes: false, parameterNames: true, parameterTypes: false, functionReturnTypes: false, conditionals: false } });
    }

    @:timeout(120000)
    function testNoArgumentNameForTheArgumentAFunctionIsNamedAfter(async:Async) {
        with('class Main {\n    static function main() {\n        child(1, 2);\n        other(3);\n    }\n    static function child(child:Int, index:Int) {}\n    static function other(child:Int) {}\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 8, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final told = [for (hint in (Fields.asArray(response.result) ?? []))
                        Fields.int(Fields.get(hint, 'position'), 'line', -1) + ':' + Fields.int(Fields.get(hint, 'position'), 'character', -1) + ' ' + Fields.string(hint, 'label')];
                    if (compilerTells(session, 'display/inlayHints')) {
                        Assert.same(['2:17 index:', '3:14 child:'], told);
                    }
                    done();
                });
            }, { inlayHints: { variableTypes: false, parameterNames: true, parameterTypes: false, functionReturnTypes: false, conditionals: false } });
    }

    @:timeout(120000)
    function testNoArgumentNameForAnAssignmentToAProperty(async:Async) {
        with('class Main {\n    static var size(default, set):Int = 0;\n    static function set_size(value:Int):Int {\n        return size = value;\n    }\n    static function main() {\n        size = 4;\n        set_size(5);\n    }\n}\n',
            async, (session, done) -> {
                session.request('textDocument/inlayHint', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 0, character: 0 }, end: { line: 10, character: 0 } }
                }, response -> {
                    Assert.isNull(response.error, response.error != null ? response.error.message : '');
                    final told = [for (hint in (Fields.asArray(response.result) ?? []))
                        Fields.int(Fields.get(hint, 'position'), 'line', -1) + ':' + Fields.int(Fields.get(hint, 'position'), 'character', -1) + ' ' + Fields.string(hint, 'label')];
                    if (compilerTells(session, 'display/inlayHints')) {
                        // The call tells its argument, the assignment that goes through the same function does not
                        Assert.same(['7:17 value:'], told);
                    }
                    done();
                });
            }, { inlayHints: { variableTypes: true, parameterNames: true, parameterTypes: false, functionReturnTypes: false, conditionals: false } });
    }

    @:timeout(120000)
    function testSemanticTokens(async:Async) {
        final text = 'import Shape.Circle;\n\nclass Main {\n    static var count:Int = 0;\n    static function main() {\n        final circle = new Circle(2);\n        count = Std.int(circle.area());\n        grow(circle, 3);\n    }\n    static function grow(shape:Circle, by:Float):Shape {\n        return shape.scaled(by);\n    }\n}\n';
        with(text, async, (session, done) -> {
            session.request('textDocument/semanticTokens/full', { textDocument: { uri: session.uri('src/Main.hx') } }, response -> {
                Assert.isNull(response.error, response.error != null ? response.error.message : '');
                if (!compilerTells(session, 'display/semanticTokens')) {
                    Assert.isNull(response.result);
                    done();
                    return;
                }
                final data:Array<Int> = cast (Fields.array(response.result, 'data') ?? []);
                Assert.equals(0, data.length % 5);
                final types = hxls.core.features.SemanticTokensFeature.TYPES;
                final modifiers = hxls.core.features.SemanticTokensFeature.MODIFIERS;
                final lines = text.split('\n');
                final told:Array<String> = [];
                var line = 0;
                var start = 0;
                var i = 0;
                while (i + 4 < data.length) {
                    if (data[i] != 0) start = 0;
                    line += data[i];
                    start += data[i + 1];
                    final flags = [for (index in 0...modifiers.length) if (data[i + 4] & (1 << index) != 0) modifiers[index]];
                    told.push(line + ' ' + lines[line].substr(start, data[i + 2]) + ' ' + types[data[i + 3]] + (flags.length > 0 ? ' ' + flags.join(' ') : ''));
                    i += 5;
                }
                final all = told.join(' | ');
                for (expected in [
                    '2 Main class declaration',
                    '3 count property declaration static',
                    '3 Int class',
                    '4 main method declaration static',
                    '5 circle variable declaration readonly',
                    '5 Circle class',
                    '6 count property static',
                    '6 Std class',
                    '6 int method static',
                    '6 circle variable readonly',
                    '6 area method',
                    '7 grow method static',
                    '9 shape parameter declaration',
                    '9 Circle class',
                    '9 Shape interface',
                    '10 shape parameter',
                    '10 scaled method',
                    '10 by parameter'
                ]) Assert.isTrue(told.contains(expected), expected + ' in: ' + all);
                // The tokens of a range are the ones of its lines
                session.request('textDocument/semanticTokens/range', {
                    textDocument: { uri: session.uri('src/Main.hx') },
                    range: { start: { line: 9, character: 0 }, end: { line: 10, character: 0 } }
                }, ranged -> {
                    final some:Array<Int> = cast (Fields.array(ranged.result, 'data') ?? []);
                    Assert.isTrue(some.length > 0 && some.length < data.length, some.length + ' of ' + data.length);
                    Assert.equals(9, some[0]);
                    done();
                });
            });
        });
    }

}
