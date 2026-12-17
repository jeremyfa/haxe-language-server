package hxls;

import hxls.core.features.codeAction.TextRefactors;
import utest.Assert;

/** The refactorings told from the text of a file (`TextRefactors`). */
class TextRefactorsTest extends utest.Test {

    static function apply(text:String, changes:Array<TextReplace>):String {
        final sorted = changes.copy();
        sorted.sort((a, b) -> b.start - a.start);
        for (change in sorted) text = text.substr(0, change.start) + change.text + text.substr(change.end);
        return text;
    }

    static final FILE = 'package game;\n\nimport ceramic.Quad;\n\n/** The hero. */\n@:keep\nclass Hero extends Quad {\n\n    public var speed:Float = 1;\n\n    public final name:String;\n\n    var hidden:Int;\n\n    public static function create():Hero return new Hero();\n\n    public function new() {\n        super();\n    }\n\n    public function run(distance:Float):Bool {\n        return distance > speed; // { not a brace\n    }\n\n}\n\nprivate typedef Stats = {\n    var hp:Int;\n}\n\nenum abstract Mood(Int) {\n    var Happy;\n}\n';

    function testTheTypesOfAFile() {
        final types = TextRefactors.typeDeclarations(FILE);
        Assert.equals('class Hero, typedef Stats, abstract Mood', [for (t in types) t.kind + ' ' + t.name].join(', '));
        // A type starts at its doc comment and its metadata, a private one at its modifier
        Assert.isTrue(StringTools.startsWith(FILE.substr(types[0].start), '/** The hero. */'));
        Assert.isTrue(StringTools.startsWith(FILE.substr(types[1].start), 'private typedef'));
        Assert.isTrue(StringTools.startsWith(FILE.substr(types[2].start), 'enum abstract Mood'));
        Assert.equals('}', FILE.charAt(types[0].end - 1));
        Assert.equals('}', FILE.charAt(types[1].end - 1));
        Assert.equals('Stats', TextRefactors.typeNamedAt(FILE, FILE.indexOf('Stats') + 2).name);
    }

    function testMoveToItsOwnFile() {
        final types = TextRefactors.typeDeclarations(FILE);
        Assert.isNull(TextRefactors.moveToOwnFile(FILE, 'Hero', types[0]), 'the type the file is named after stays');
        final moved = TextRefactors.moveToOwnFile(FILE, 'Hero', types[1]);
        Assert.equals('package game;\n\nimport ceramic.Quad;\n\nprivate typedef Stats = {\n    var hp:Int;\n}\n', moved.fileText);
        Assert.equals(FILE.substr(0, FILE.indexOf('private typedef')) + 'enum abstract Mood(Int) {\n    var Happy;\n}\n', apply(FILE, [moved.remove]));
        // The last type of the file
        final last = TextRefactors.moveToOwnFile(FILE, 'Hero', types[2]);
        Assert.isTrue(StringTools.endsWith(apply(FILE, [last.remove]), '    var hp:Int;\n}\n'), apply(FILE, [last.remove]));
    }

    function testExtractInterface() {
        final hero = TextRefactors.typeDeclarations(FILE)[0];
        final extracted = TextRefactors.extractInterface(FILE, hero, 'IHero');
        Assert.equals('package game;\n\nimport ceramic.Quad;\n\ninterface IHero {\n\n    var speed:Float;\n\n    var name(default, null):String;\n\n    function run(distance:Float):Bool;\n\n}\n', extracted.fileText);
        Assert.isTrue(apply(FILE, [extracted.implement]).indexOf('class Hero extends Quad implements IHero {') != -1);
    }

    function testExtractMethod() {
        final text = 'class Game {\n\n    static function main() {\n        var count:Int = 2;\n        final name = "a";\n        var total = count * 2;\n        trace(name + total);\n        trace(total);\n    }\n\n}\n';
        final from = text.indexOf('var total');
        final to = text.indexOf('trace(name + total);') + 'trace(name + total);'.length;
        final extracted = TextRefactors.extractMethod(text, from, to, 'extracted');
        Assert.notNull(extracted);
        Assert.equals('class Game {\n\n    static function main() {\n        var count:Int = 2;\n        final name = "a";\n        var total = extracted(count, name);\n        trace(total);\n    }\n\n    static function extracted(count:Int, name) {\n        var total = count * 2;\n        trace(name + total);\n        return total;\n    }\n\n}\n', apply(text, [extracted.call, extracted.method]));
        // Leaving the function, or a part of a statement: nothing
        Assert.isNull(TextRefactors.extractMethod('class A { function f() { if (true) return; } }', 26, 46, 'e'));
        Assert.isNull(TextRefactors.extractMethod(text, from, from + 9, 'e'));
        Assert.equals('extracted2', TextRefactors.freeName('function extracted() {}', 'extracted'));
    }

}
