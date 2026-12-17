package hxls.core.features;

import hxls.core.workspace.Uri;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types;
import languageServerProtocol.protocol.FileOperations;

/** A source file of the project, with what it holds and its package. */
typedef SourceText = {
    var path:String;
    var text:String;
    var pack:String;
}

/** A change of a text: from `start` to `end` (offsets), replaced with `text`. */
typedef TextChange = {
    var start:Int;
    var end:Int;
    var text:String;
}

/**
 * A Haxe file moved to another folder (`workspace/willRenameFiles`): the
 * edits that keep the project compiling, given to the client before the
 * file moves.
 *
 * - the package of the moved file is the one of its new folder;
 * - where another file names the type by its full path (an import, a
 *   using, a path in the code), the path is the new one;
 * - a file that used the type without an import, because it was in the
 *   same package (or in the root package), imports it;
 * - the moved file imports the types of its old package it uses.
 *
 * What is told is read from the text: a name in a comment or a string can
 * get an import that is not needed, never a wrong one.
 */
class MoveFilesFeature {

    final server:Server;

    /** No more files are read than that, in a project far larger than a game. */
    static inline final MAX_FILES:Int = 8000;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(WillRenameFilesRequest.type, onWillRenameFiles);
    }

    function onWillRenameFiles(params:RenameFilesParams, token:Null<CancellationToken>, resolve:Null<WorkspaceEdit>->Void,
            reject:ResponseError<NoData>->Void):Void {
        final moves:Array<{from:String, to:String}> = [];
        for (file in params.files) {
            final from = Uri.toPath(file.oldUri);
            final to = Uri.toPath(file.newUri);
            if (from == null || to == null) continue;
            if (!StringTools.endsWith(from, '.hx') || !StringTools.endsWith(to, '.hx')) continue;
            moves.push({ from: from, to: to });
        }
        final roots = sourceFolders();
        if (moves.length == 0 || roots.length == 0) {
            resolve(null);
            return;
        }
        readSources(roots, sources -> {
            final byPath:Map<String, Array<TextChange>> = new Map();
            final texts:Map<String, String> = new Map();
            for (source in sources) texts.set(source.path, source.text);
            for (move in moves) {
                final oldPack = packageOf(move.from, roots);
                final newPack = packageOf(move.to, roots);
                if (oldPack == null || newPack == null) continue;
                final name = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(move.from));
                final moved = Lambda.find(sources, s -> s.path == move.from);
                if (moved == null) continue;
                final changes = moveEdits(name, oldPack, newPack, moved, sources);
                for (path => list in changes) {
                    final all = byPath.exists(path) ? byPath.get(path) : [];
                    for (change in list) all.push(change);
                    byPath.set(path, all);
                }
            }
            final changes:haxe.DynamicAccess<Array<TextEdit>> = {};
            var count = 0;
            for (path => list in byPath) {
                final text = texts.get(path);
                if (text == null || list.length == 0) continue;
                final lines = lineStarts(text);
                changes.set(Uri.fromPath(path), [for (change in list) {
                    range: { start: position(lines, change.start), end: position(lines, change.end) },
                    newText: change.text
                }]);
                count++;
            }
            resolve(count == 0 ? null : { changes: cast changes });
        });
    }

    /** The folders of classes of the project that are in its folder: where its own sources are. */
    function sourceFolders():Array<String> {
        final root = server.config.workspacePath;
        final arguments = server.config.displayArguments;
        if (root == null || arguments == null) return [];
        final all = arguments.concat(server.compiler.hxmlArguments);
        var cwd = root;
        final result:Array<String> = [];
        var i = 0;
        while (i < all.length - 1) {
            final name = all[i];
            final value = all[i + 1];
            if (name == '--cwd' || name == '-C') {
                cwd = haxe.io.Path.isAbsolute(value) ? value : haxe.io.Path.join([cwd, value]);
                i += 2;
            }
            else if (name == '-cp' || name == '-p' || name == '--class-path') {
                final path = haxe.io.Path.removeTrailingSlashes(haxe.io.Path.normalize(haxe.io.Path.isAbsolute(value) ? value : haxe.io.Path.join([cwd, value])));
                if ((path == root || StringTools.startsWith(path, root + '/')) && !result.contains(path)) result.push(path);
                i += 2;
            }
            else i++;
        }
        return result;
    }

    /** The package of a file: its folder under the deepest folder of classes that has it, with dots. */
    public static function packageOf(path:String, roots:Array<String>):Null<String> {
        var best:Null<String> = null;
        for (root in roots) {
            if (StringTools.startsWith(path, root + '/') && (best == null || root.length > best.length)) best = root;
        }
        if (best == null) return null;
        final folder = haxe.io.Path.directory(path.substr(best.length + 1));
        return folder == '' ? '' : folder.split('/').join('.');
    }

    /** Every Haxe file of the source folders, with its text: the one an editor has when it is open. */
    function readSources(roots:Array<String>, done:Array<SourceText>->Void):Void {
        final files:Array<String> = [];
        final folders = roots.copy();
        final fs = server.backend.fileSystem;
        var next:() -> Void = null;
        var read:() -> Void = null;
        final sources:Array<SourceText> = [];
        next = () -> {
            final folder = folders.shift();
            if (folder == null || files.length > MAX_FILES) {
                read();
                return;
            }
            fs.readDirectory(folder, names -> {
                if (names != null) for (name in names) {
                    if (StringTools.startsWith(name, '.')) continue;
                    final path = folder + '/' + name;
                    if (StringTools.endsWith(name, '.hx')) files.push(path);
                    else if (name.indexOf('.') == -1) folders.push(path);
                }
                next();
            });
        };
        read = () -> {
            final path = files.shift();
            if (path == null) {
                done(sources);
                return;
            }
            final pack = packageOf(path, roots);
            final open = server.documents.get(Uri.fromPath(path));
            if (open != null) {
                sources.push({ path: path, text: open.text, pack: pack != null ? pack : '' });
                read();
                return;
            }
            fs.readText(path, text -> {
                if (text != null) sources.push({ path: path, text: text, pack: pack != null ? pack : '' });
                read();
            });
        };
        next();
    }

    /**
     * The changes of each file (by path) for the type `name`, moved from the
     * package `oldPack` to `newPack`. `moved` is its file as it is now.
     */
    public static function moveEdits(name:String, oldPack:String, newPack:String, moved:SourceText, sources:Array<SourceText>):Map<String, Array<TextChange>> {
        final result:Map<String, Array<TextChange>> = new Map();
        if (oldPack == newPack) return result;
        final oldFull = oldPack == '' ? name : oldPack + '.' + name;
        final newFull = newPack == '' ? name : newPack + '.' + name;
        final add = (path:String, change:TextChange) -> {
            final list = result.exists(path) ? result.get(path) : [];
            list.push(change);
            result.set(path, list);
        };

        // The package of the moved file, and the types of its old package it uses
        final movedChanges:Array<TextChange> = [];
        final declared = ~/^([ \t]*)package\b[^;\n]*;/m;
        if (declared.match(moved.text)) {
            final at = declared.matchedPos();
            movedChanges.push({ start: at.pos, end: at.pos + at.len, text: declared.matched(1) + (newPack == '' ? 'package;' : 'package $newPack;') });
        }
        else if (newPack != '') movedChanges.push({ start: 0, end: 0, text: 'package $newPack;\n\n' });
        if (oldPack != '') {
            final siblings = [for (source in sources) if (source.pack == oldPack && source.path != moved.path) typeName(source.path)];
            final besides = [for (source in sources) if (source.pack == newPack) typeName(source.path)];
            final needed:Array<String> = [];
            for (sibling in siblings) {
                if (besides.contains(sibling) || !usesWord(moved.text, sibling) || imports(moved.text, oldPack + '.' + sibling)) continue;
                needed.push('import $oldPack.$sibling;');
            }
            if (needed.length > 0) movedChanges.push(importAt(moved.text, needed));
        }
        for (change in movedChanges) add(moved.path, change);

        for (source in sources) {
            if (source.path == moved.path) continue;
            final text = source.text;
            // The full path of the type, where it is written: in an import, a using, the code
            if (oldPack != '') {
                for (at in occurrences(text, oldFull)) add(source.path, { start: at, end: at + oldFull.length, text: newFull });
            }
            // A file that could name it without an import: of its old package, or of any package for a type of the root one
            final sawIt = source.pack == oldPack || oldPack == '' || importsAll(text, oldPack);
            if (sawIt && source.pack != newPack && usesWord(text, name) && !imports(text, oldFull) && !imports(text, newFull)) {
                add(source.path, importAt(text, ['import $newFull;']));
            }
        }
        return result;
    }

    static function typeName(path:String):String {
        return haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(path));
    }

    /** Where a dotted path is written whole: not inside a longer name or path. */
    static function occurrences(text:String, path:String):Array<Int> {
        final result:Array<Int> = [];
        var from = 0;
        while (true) {
            final at = text.indexOf(path, from);
            if (at == -1) break;
            final before = at > 0 ? text.charAt(at - 1) : ' ';
            final after = at + path.length < text.length ? text.charAt(at + path.length) : ' ';
            if (!isNamePart(before) && before != '.' && !isNamePart(after)) result.push(at);
            from = at + path.length;
        }
        return result;
    }

    /** Whether a word is used alone, not as the field of something (after a dot) nor inside a longer name. */
    static function usesWord(text:String, word:String):Bool {
        var from = 0;
        while (true) {
            final at = text.indexOf(word, from);
            if (at == -1) return false;
            final before = at > 0 ? text.charAt(at - 1) : ' ';
            final after = at + word.length < text.length ? text.charAt(at + word.length) : ' ';
            if (!isNamePart(before) && before != '.' && !isNamePart(after) && !inImportLine(text, at)) return true;
            from = at + word.length;
        }
    }

    static function inImportLine(text:String, at:Int):Bool {
        final start = text.lastIndexOf('\n', at) + 1;
        final line = StringTools.ltrim(text.substring(start, at));
        return StringTools.startsWith(line, 'import ') || StringTools.startsWith(line, 'using ') || StringTools.startsWith(line, 'package ');
    }

    static inline function isNamePart(c:String):Bool {
        final code = c.charCodeAt(0);
        return (code >= 'a'.code && code <= 'z'.code) || (code >= 'A'.code && code <= 'Z'.code) || (code >= '0'.code && code <= '9'.code) || code == '_'.code;
    }

    /** Whether the text imports (or uses) the type of this path, or a type of its module. */
    static function imports(text:String, path:String):Bool {
        return new EReg('^[ \\t]*(import|using)\\s+' + EReg.escape(path) + '\\s*(\\.\\w+\\s*)?(\\s+(as|in)\\s+\\w+\\s*)?;', 'm').match(text);
    }

    /** Whether the text imports every type of a package. */
    static function importsAll(text:String, pack:String):Bool {
        return pack != '' && new EReg('^[ \\t]*import\\s+' + EReg.escape(pack) + '\\.\\*\\s*;', 'm').match(text);
    }

    /** Lines of imports added after the last import or using of a text, else after its package, else at its start. */
    static function importAt(text:String, lines:Array<String>):TextChange {
        final last = ~/^[ \t]*(import|using)\b[^;\n]*;[ \t]*$/m;
        var end = -1;
        var rest = text;
        var offset = 0;
        while (last.match(rest)) {
            final at = last.matchedPos();
            end = offset + at.pos + at.len;
            offset += at.pos + at.len;
            rest = text.substr(offset);
        }
        if (end != -1) return { start: end, end: end, text: '\n' + lines.join('\n') };
        final declared = ~/^[ \t]*package\b[^;\n]*;/m;
        if (declared.match(text)) {
            final at = declared.matchedPos();
            final after = at.pos + at.len;
            return { start: after, end: after, text: '\n\n' + lines.join('\n') };
        }
        return { start: 0, end: 0, text: lines.join('\n') + '\n\n' };
    }

    static function lineStarts(text:String):Array<Int> {
        final starts = [0];
        for (i in 0...text.length) if (StringTools.fastCodeAt(text, i) == '\n'.code) starts.push(i + 1);
        return starts;
    }

    static function position(starts:Array<Int>, offset:Int):Position {
        var low = 0;
        var high = starts.length - 1;
        while (low < high) {
            final middle = (low + high + 1) >> 1;
            if (starts[middle] <= offset) low = middle;
            else high = middle - 1;
        }
        return { line: low, character: offset - starts[low] };
    }

}
