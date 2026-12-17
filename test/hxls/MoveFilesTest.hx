package hxls;

import hxls.core.features.MoveFilesFeature;
import utest.Assert;

/** What moving a Haxe file to another folder changes in the project (`MoveFilesFeature.moveEdits`). */
class MoveFilesTest extends utest.Test {

    static function apply(text:String, changes:Null<Array<TextChange>>):String {
        if (changes == null) return text;
        final sorted = changes.copy();
        sorted.sort((a, b) -> b.start - a.start);
        for (change in sorted) text = text.substr(0, change.start) + change.text + text.substr(change.end);
        return text;
    }

    function testAMoveToASubPackage() {
        final hero:SourceText = { path: '/p/src/game/Hero.hx', pack: 'game', text: 'package game;\n\nimport ceramic.Quad;\n\nclass Hero {\n    var enemy:Enemy;\n}\n' };
        final enemy:SourceText = { path: '/p/src/game/Enemy.hx', pack: 'game', text: 'package game;\n\nclass Enemy {\n    var target:Hero;\n}\n' };
        final menu:SourceText = { path: '/p/src/ui/Menu.hx', pack: 'ui', text: 'package ui;\n\nimport game.Hero;\n\nclass Menu {\n    var hero = game.Hero.create();\n    var heroes:Heroes;\n}\n' };
        final world:SourceText = { path: '/p/src/World.hx', pack: '', text: 'class World {\n    var other:game.HeroType;\n}\n' };
        final sources = [hero, enemy, menu, world];
        final changes = MoveFilesFeature.moveEdits('Hero', 'game', 'game.ui', hero, sources);
        // The moved file: its package, and an import of what it used from its old package
        Assert.equals('package game.ui;\n\nimport ceramic.Quad;\nimport game.Enemy;\n\nclass Hero {\n    var enemy:Enemy;\n}\n', apply(hero.text, changes.get(hero.path)));
        // A file of the old package that named it without an import
        Assert.equals('package game;\n\nimport game.ui.Hero;\n\nclass Enemy {\n    var target:Hero;\n}\n', apply(enemy.text, changes.get(enemy.path)));
        // The full path, in an import and in the code; a longer name is left alone
        Assert.equals('package ui;\n\nimport game.ui.Hero;\n\nclass Menu {\n    var hero = game.ui.Hero.create();\n    var heroes:Heroes;\n}\n', apply(menu.text, changes.get(menu.path)));
        Assert.isFalse(changes.exists(world.path), 'game.HeroType is another type');
    }

    function testAMoveOutOfTheRootPackage() {
        final tools:SourceText = { path: '/p/src/Tools.hx', pack: '', text: 'class Tools {}\n' };
        final user:SourceText = { path: '/p/src/game/Hero.hx', pack: 'game', text: 'package game;\n\nclass Hero {\n    function f() Tools.go();\n}\n' };
        final changes = MoveFilesFeature.moveEdits('Tools', '', 'util', tools, [tools, user]);
        Assert.equals('package util;\n\nclass Tools {}\n', apply(tools.text, changes.get(tools.path)));
        Assert.equals('package game;\n\nimport util.Tools;\n\nclass Hero {\n    function f() Tools.go();\n}\n', apply(user.text, changes.get(user.path)));
    }

    function testAMoveWithinTheSamePackageChangesNothing() {
        final hero:SourceText = { path: '/p/src/game/Hero.hx', pack: 'game', text: 'package game;\nclass Hero {}\n' };
        Assert.isFalse(MoveFilesFeature.moveEdits('Hero', 'game', 'game', hero, [hero]).keys().hasNext());
    }

    function testThePackageOfAFile() {
        Assert.equals('game.ui', MoveFilesFeature.packageOf('/p/src/game/ui/Hero.hx', ['/p/src']));
        Assert.equals('', MoveFilesFeature.packageOf('/p/src/Hero.hx', ['/p/src', '/p']));
        Assert.isNull(MoveFilesFeature.packageOf('/q/Hero.hx', ['/p/src']));
    }

}
