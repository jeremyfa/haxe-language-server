package hxls.core.features.codeAction;

/** A type declared at the top level of a file, as written. */
typedef TypeDeclaration = {
    /** `class`, `interface`, `enum`, `typedef` or `abstract`. */
    var kind:String;
    var name:String;
    /** Where its declaration starts: its doc comment, its metadata and its modifiers included. */
    var start:Int;
    var nameStart:Int;
    var nameEnd:Int;
    /** The `{` of its body, or -1. */
    var bodyOpen:Int;
    /** Right after its `}` (or the `;` of a typedef). */
    var end:Int;
}

/** A change of a text: from `start` to `end` (offsets), replaced with `text`. */
typedef TextReplace = {
    var start:Int;
    var end:Int;
    var text:String;
}

/**
 * The refactorings that are told from the text of a file alone: moving a
 * type to its own file, extracting the interface of a class, extracting
 * statements to a method. They read the code as written, skipping strings
 * and comments, and give up rather than guess when the code is not what
 * they expect.
 */
class TextRefactors {

    static final KINDS = ['class', 'interface', 'enum', 'typedef', 'abstract'];

    static final MODIFIERS = ['private', 'extern', 'final', 'abstract', 'enum'];

    /// Scanning

    /** Where the string, comment or regular code starting at `i` ends, when `i` starts a string or a comment; -1 otherwise. */
    static function skipNonCode(text:String, i:Int):Int {
        final c = StringTools.fastCodeAt(text, i);
        final next = i + 1 < text.length ? StringTools.fastCodeAt(text, i + 1) : -1;
        if (c == '/'.code && next == '/'.code) {
            final end = text.indexOf('\n', i);
            return end == -1 ? text.length : end;
        }
        if (c == '/'.code && next == '*'.code) {
            final end = text.indexOf('*/', i + 2);
            return end == -1 ? text.length : end + 2;
        }
        if (c == '"'.code || c == "'".code) {
            var j = i + 1;
            while (j < text.length) {
                final d = StringTools.fastCodeAt(text, j);
                if (d == '\\'.code) j += 2;
                else if (d == c) return j + 1;
                else j++;
            }
            return text.length;
        }
        return -1;
    }

    /** The `}` that closes the `{` at `open`, strings and comments skipped, or -1. */
    public static function matchingBrace(text:String, open:Int):Int {
        var depth = 0;
        var i = open;
        while (i < text.length) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                i = skipped;
                continue;
            }
            final c = StringTools.fastCodeAt(text, i);
            if (c == '{'.code) depth++;
            else if (c == '}'.code) {
                depth--;
                if (depth == 0) return i;
            }
            i++;
        }
        return -1;
    }

    static inline function isNamePart(c:Int):Bool {
        return (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '_'.code;
    }

    static function wordAt(text:String, i:Int):String {
        var j = i;
        while (j < text.length && isNamePart(StringTools.fastCodeAt(text, j))) j++;
        return text.substring(i, j);
    }

    static function skipSpaces(text:String, i:Int):Int {
        while (i < text.length) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1 && StringTools.fastCodeAt(text, i) == '/'.code) {
                i = skipped;
                continue;
            }
            if (!StringTools.isSpace(text, i)) break;
            i++;
        }
        return i;
    }

    /** The types declared at the top level of a file, in their order. */
    public static function typeDeclarations(text:String):Array<TypeDeclaration> {
        final result:Array<TypeDeclaration> = [];
        var i = 0;
        var depth = 0;
        // Where the declaration being read started: its doc comment, metadata, modifiers
        var declarationStart = -1;
        while (i < text.length) {
            final c = StringTools.fastCodeAt(text, i);
            if (depth == 0 && c == '/'.code && i + 2 < text.length && text.charAt(i + 1) == '*' && text.charAt(i + 2) == '*') {
                if (declarationStart == -1) declarationStart = i;
            }
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                i = skipped;
                continue;
            }
            if (c == '{'.code) depth++;
            else if (c == '}'.code) depth--;
            else if (c == ';'.code && depth == 0) declarationStart = -1;
            else if (depth == 0 && c == '@'.code) {
                if (declarationStart == -1) declarationStart = i;
                // `@:meta(args)` or `@meta`
                var j = i + 1;
                if (j < text.length && text.charAt(j) == ':') j++;
                while (j < text.length && (isNamePart(StringTools.fastCodeAt(text, j)) || text.charAt(j) == '.')) j++;
                if (j < text.length && text.charAt(j) == '(') {
                    var parens = 0;
                    while (j < text.length) {
                        final skippedArgs = skipNonCode(text, j);
                        if (skippedArgs != -1) {
                            j = skippedArgs;
                            continue;
                        }
                        if (text.charAt(j) == '(') parens++;
                        else if (text.charAt(j) == ')') {
                            parens--;
                            if (parens == 0) {
                                j++;
                                break;
                            }
                        }
                        j++;
                    }
                }
                i = j;
                continue;
            }
            else if (depth == 0 && isNamePart(c) && (i == 0 || !isNamePart(StringTools.fastCodeAt(text, i - 1)))) {
                final word = wordAt(text, i);
                if (word == 'package' || word == 'import' || word == 'using') declarationStart = -1;
                else if (MODIFIERS.contains(word) && !(word == 'abstract' && isKindHere(text, i))) {
                    if (declarationStart == -1) declarationStart = i;
                    // `enum abstract` is an abstract
                    if (word == 'enum' && wordAt(text, skipSpaces(text, i + word.length)) == 'abstract') {
                        i = skipSpaces(text, i + word.length);
                        continue;
                    }
                }
                else if (KINDS.contains(word)) {
                    final at = skipSpaces(text, i + word.length);
                    final name = wordAt(text, at);
                    if (name.length > 0) {
                        final open = findBody(text, at + name.length, word == 'typedef');
                        var end = -1;
                        if (open != -1) {
                            final close = matchingBrace(text, open);
                            if (close != -1) {
                                end = close + 1;
                                if (word == 'typedef') {
                                    final after = skipSpaces(text, end);
                                    if (after < text.length && text.charAt(after) == ';') end = after + 1;
                                }
                            }
                        }
                        else if (word == 'typedef') {
                            final semicolon = text.indexOf(';', at);
                            if (semicolon != -1) end = semicolon + 1;
                        }
                        if (end != -1) {
                            result.push({
                                kind: word, name: name,
                                start: declarationStart != -1 ? declarationStart : i,
                                nameStart: at, nameEnd: at + name.length,
                                bodyOpen: open, end: end
                            });
                            declarationStart = -1;
                            i = end;
                            continue;
                        }
                    }
                }
                i += word.length;
                continue;
            }
            i++;
        }
        return result;
    }

    static function isKindHere(text:String, i:Int):Bool {
        // `abstract Name(...)` declares a type; `abstract class` is a modifier
        final next = wordAt(text, skipSpaces(text, i + 'abstract'.length));
        return next != 'class' && next.length > 0;
    }

    /** The `{` of the body of a type whose name ends at `from`: the first one outside of parentheses. */
    static function findBody(text:String, from:Int, isTypedef:Bool):Int {
        var i = from;
        var parens = 0;
        while (i < text.length) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                i = skipped;
                continue;
            }
            final c = text.charAt(i);
            if (c == '(' || c == '<') parens++;
            else if (c == ')' || c == '>') parens--;
            else if (c == '{' && parens <= 0) return i;
            else if (c == ';' && parens <= 0) return -1;
            i++;
        }
        return -1;
    }

    /** The lines that start a file: its package and its imports and usings, as written. */
    public static function header(text:String):{pack:Null<String>, imports:Array<String>} {
        final pack = ~/^[ \t]*(package\b[^;\n]*;)/m;
        final imports:Array<String> = [];
        final line = ~/^[ \t]*((import|using)\b[^;\n]*;)/m;
        var rest = text;
        while (line.match(rest)) {
            imports.push(line.matched(1));
            rest = line.matchedRight();
        }
        return { pack: pack.match(text) ? pack.matched(1) : null, imports: imports };
    }

    static function fileText(pack:Null<String>, imports:Array<String>, body:String):String {
        final out = new StringBuf();
        if (pack != null) {
            out.add(pack);
            out.add('\n\n');
        }
        if (imports.length > 0) {
            out.add(imports.join('\n'));
            out.add('\n\n');
        }
        out.add(body);
        if (!StringTools.endsWith(body, '\n')) out.add('\n');
        return out.toString();
    }

    /** The start of the line of an offset. */
    static function lineStart(text:String, at:Int):Int {
        return text.lastIndexOf('\n', at - 1) + 1;
    }

    /** The type whose name is at an offset, or null. */
    public static function typeNamedAt(text:String, offset:Int):Null<TypeDeclaration> {
        for (declaration in typeDeclarations(text)) {
            if (offset >= declaration.nameStart && offset <= declaration.nameEnd) return declaration;
        }
        return null;
    }

    /// Move to its own file

    /**
     * A type of a file that holds others, moved to a file of its own next
     * to it: the text of the new file (the package and imports of the file,
     * then the type), and what is taken out of the file. Null when the type
     * is the one the file is named after, or the only one.
     */
    public static function moveToOwnFile(text:String, moduleName:String, type:TypeDeclaration):Null<{fileText:String, remove:TextReplace}> {
        final all = typeDeclarations(text);
        if (all.length < 2 || type.name == moduleName) return null;
        final head = header(text);
        final from = lineStart(text, type.start);
        var to = type.end;
        // The empty lines that follow it go with it
        while (to < text.length && (text.charAt(to) == '\n' || text.charAt(to) == '\r' || text.charAt(to) == ' ' || text.charAt(to) == '\t')) to++;
        if (to >= text.length) {
            // At the end of the file: the empty lines before it go instead, one newline stays
            var back = from;
            while (back > 0 && StringTools.isSpace(text, back - 1)) back--;
            return { fileText: fileText(head.pack, head.imports, text.substring(from, type.end)), remove: { start: back, end: text.length, text: '\n' } };
        }
        return { fileText: fileText(head.pack, head.imports, text.substring(from, type.end)), remove: { start: from, end: to, text: '' } };
    }

    /// Extract interface

    /**
     * The interface of a class: the public fields that are not static, with
     * their signatures as written, in a file of its own. `implements` is
     * added to the class. Null when the class has no such field.
     */
    public static function extractInterface(text:String, type:TypeDeclaration, interfaceName:String):Null<{fileText:String, implement:TextReplace}> {
        if (type.kind != 'class' || type.bodyOpen == -1) return null;
        final fields = publicSignatures(text, type.bodyOpen + 1, type.end - 1);
        if (fields.length == 0) return null;
        final head = header(text);
        final body = 'interface $interfaceName {\n\n' + [for (field in fields) '    $field\n'].join('\n') + '\n}\n';
        // `implements` goes at the end of the declaration of the class, before its body
        var at = type.bodyOpen;
        while (at > 0 && StringTools.isSpace(text, at - 1)) at--;
        return { fileText: fileText(head.pack, head.imports, body), implement: { start: at, end: at, text: ' implements $interfaceName' } };
    }

    /** The signatures of the public fields of a class body that are not static, as an interface declares them. */
    static function publicSignatures(text:String, from:Int, to:Int):Array<String> {
        final result:Array<String> = [];
        var i = from;
        // The modifiers seen since the last field
        var modifiers:Array<String> = [];
        var fieldStart = -1;
        while (i < to) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                i = skipped;
                continue;
            }
            final c = StringTools.fastCodeAt(text, i);
            if (c == '@'.code) {
                // Metadata of the field: left out of the interface
                var j = i + 1;
                if (j < to && text.charAt(j) == ':') j++;
                while (j < to && isNamePart(StringTools.fastCodeAt(text, j))) j++;
                if (j < to && text.charAt(j) == '(') {
                    var parens = 0;
                    while (j < to) {
                        if (text.charAt(j) == '(') parens++;
                        else if (text.charAt(j) == ')') {
                            parens--;
                            if (parens == 0) {
                                j++;
                                break;
                            }
                        }
                        j++;
                    }
                }
                i = j;
                continue;
            }
            if (c == '#'.code) {
                // A line of conditional compilation: the fields under it are read as the others
                final end = text.indexOf('\n', i);
                i = end == -1 ? to : end;
                continue;
            }
            if (isNamePart(c) && (i == 0 || !isNamePart(StringTools.fastCodeAt(text, i - 1)))) {
                final word = wordAt(text, i);
                if (word == 'function' || word == 'var' || word == 'final') {
                    final isPublic = modifiers.contains('public');
                    final isStatic = modifiers.contains('static');
                    final at = skipSpaces(text, i + word.length);
                    final name = wordAt(text, at);
                    // The end of the field: its body or its `;`
                    var end = at;
                    var bodyStart = -1;
                    var parens = 0;
                    while (end < to) {
                        final skippedField = skipNonCode(text, end);
                        if (skippedField != -1) {
                            end = skippedField;
                            continue;
                        }
                        final d = text.charAt(end);
                        if (d == '(') parens++;
                        else if (d == ')') parens--;
                        else if (parens == 0 && d == '{' && word == 'function') {
                            bodyStart = end;
                            final close = matchingBrace(text, end);
                            end = close == -1 ? to : close + 1;
                            break;
                        }
                        else if (parens == 0 && (d == ';' || (d == '=' && word != 'function'))) {
                            bodyStart = end;
                            if (d == '=') {
                                // The value of a variable: to its `;`
                                var k = end;
                                var depth = 0;
                                while (k < to) {
                                    final skippedValue = skipNonCode(text, k);
                                    if (skippedValue != -1) {
                                        k = skippedValue;
                                        continue;
                                    }
                                    final e = text.charAt(k);
                                    if (e == '(' || e == '{' || e == '[') depth++;
                                    else if (e == ')' || e == '}' || e == ']') depth--;
                                    else if (e == ';' && depth == 0) break;
                                    k++;
                                }
                                end = k + 1;
                            }
                            else end++;
                            break;
                        }
                        end++;
                    }
                    if (isPublic && !isStatic && name != 'new' && name.length > 0 && bodyStart != -1) {
                        var signature = StringTools.trim(text.substring(i, bodyStart));
                        signature = ~/\s+/g.replace(signature, ' ');
                        // A `final` is read only: an interface says `var name(default, null)`
                        if (word == 'final') signature = 'var ' + name + '(default, null)' + signature.substr(('final ' + name).length);
                        if (word == 'function' && signature.indexOf(':', signature.lastIndexOf(')')) == -1) {
                            // Without a return type, the interface could not tell one: the field is left out
                            signature = null;
                        }
                        if (word != 'function' && signature.indexOf(':') == -1) signature = null;
                        if (signature != null) result.push(signature + ';');
                    }
                    modifiers = [];
                    i = end;
                    continue;
                }
                modifiers.push(word);
                i += word.length;
                continue;
            }
            if (c == ';'.code || c == '}'.code) modifiers = [];
            i++;
        }
        return result;
    }

    /// Extract method

    /**
     * Statements of a function moved to a method of their own, called in
     * their place. `from` and `to` are the selection. The locals the
     * statements use become arguments; a local they declare that is used
     * after them is returned. Null when the selection is not whole
     * statements of a function body, leaves it (return, break, continue),
     * or declares more than one local used after it.
     */
    public static function extractMethod(text:String, from:Int, to:Int, methodName:String):Null<{call:TextReplace, method:TextReplace}> {
        // The selection, without the spaces around it
        while (from < to && StringTools.isSpace(text, from)) from++;
        while (to > from && StringTools.isSpace(text, to - 1)) to--;
        if (to <= from) return null;
        final selected = text.substring(from, to);
        final last = selected.charAt(selected.length - 1);
        if (last != ';' && last != '}') return null;
        if (!balanced(selected)) return null;
        if (~/\b(return|break|continue)\b/.match(codeOnly(selected))) return null;
        // The function it is in: the last `function` of the class before it whose body holds it
        final enclosing = enclosingFunction(text, from, to);
        if (enclosing == null) return null;
        final before = text.substring(enclosing.bodyOpen + 1, from);
        final after = text.substring(to, enclosing.bodyClose);
        // What is known before: the arguments of the function and the locals declared in it
        final known = declaredNames(enclosing.arguments + ';' + codeOnly(before));
        final used = usedNames(codeOnly(selected));
        final arguments = [for (name in used) if (known.exists(name) && !declaredNames(codeOnly(selected)).exists(name)) name];
        // What the statements declare and the rest of the function uses: returned
        final declaredInside = declaredNames(codeOnly(selected));
        final usedAfter = usedNames(codeOnly(after));
        final returned = [for (name in declaredInside.keys()) if (usedAfter.contains(name)) name];
        if (returned.length > 1) return null;
        final indent = indentOf(text, from);
        final memberIndent = indentOf(text, enclosing.start);
        final innerIndent = memberIndent + '    ';
        final args = [for (name in arguments) {
            final type = known.get(name);
            type != null && type != '' ? '$name:$type' : name;
        }].join(', ');
        final callArgs = arguments.join(', ');
        // The body: the statements at the indentation of a method, then what is returned
        final lines = selected.split('\n');
        final body = new StringBuf();
        for (index in 0...lines.length) {
            final line = lines[index];
            final stripped = index == 0 ? line : (StringTools.startsWith(line, indent) ? line.substr(indent.length) : StringTools.ltrim(line));
            body.add(innerIndent + stripped + '\n');
        }
        var returnType = '';
        var call = '$methodName($callArgs);';
        if (returned.length == 1) {
            final name = returned[0];
            final type = declaredInside.get(name);
            returnType = type != null && type != '' ? ':$type' : '';
            body.add(innerIndent + 'return $name;\n');
            call = 'var $name = $methodName($callArgs);';
        }
        else returnType = ':Void';
        final method = '\n\n' + innerIndent.substr(4) + (enclosing.isStatic ? 'static ' : '') + 'function $methodName($args)$returnType {\n' + body.toString() + innerIndent.substr(4) + '}';
        return {
            call: { start: from, end: to, text: call },
            method: { start: enclosing.bodyClose + 1, end: enclosing.bodyClose + 1, text: method }
        };
    }

    /** A name for a new method that no field of the text has: `extracted`, then `extracted2`... */
    public static function freeName(text:String, base:String):String {
        var name = base;
        var count = 2;
        while (new EReg('\\b' + name + '\\b', '').match(text)) {
            name = base + count;
            count++;
        }
        return name;
    }

    static function balanced(text:String):Bool {
        var depth = 0;
        var i = 0;
        while (i < text.length) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                i = skipped;
                continue;
            }
            final c = text.charAt(i);
            if (c == '{' || c == '(' || c == '[') depth++;
            else if (c == '}' || c == ')' || c == ']') {
                depth--;
                if (depth < 0) return false;
            }
            i++;
        }
        return depth == 0;
    }

    /** The text with its strings and comments made spaces: what the code says, at the same places. */
    public static function codeOnly(text:String):String {
        final out = new StringBuf();
        var i = 0;
        while (i < text.length) {
            final skipped = skipNonCode(text, i);
            if (skipped != -1) {
                for (j in i...skipped) out.add(text.charAt(j) == '\n' ? '\n' : ' ');
                i = skipped;
                continue;
            }
            out.add(text.charAt(i));
            i++;
        }
        return out.toString();
    }

    /** The names declared by `var`, `final`, a function argument or a loop, with their type when written. */
    static function declaredNames(code:String):Map<String, String> {
        final result:Map<String, String> = new Map();
        final local = ~/\b(var|final)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(:\s*([^=;]+?))?\s*[=;]/;
        var rest = code;
        while (local.match(rest)) {
            result.set(local.matched(2), local.matched(4) != null ? StringTools.trim(local.matched(4)) : '');
            rest = local.matchedRight();
        }
        final loop = ~/\bfor\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s+in\b/;
        rest = code;
        while (loop.match(rest)) {
            result.set(loop.matched(1), '');
            rest = loop.matchedRight();
        }
        // The arguments, given as `(a:Int, b)` before the `;` that ends them here
        final argument = ~/(?:^|[(,])\s*\??([A-Za-z_][A-Za-z0-9_]*)\s*(:\s*([^,()=;]+))?\s*(=[^,();]*)?(?=[,)])/;
        final close = code.indexOf(';');
        rest = close != -1 ? code.substr(0, close) : '';
        while (argument.match(rest)) {
            if (!result.exists(argument.matched(1))) result.set(argument.matched(1), argument.matched(3) != null ? StringTools.trim(argument.matched(3)) : '');
            rest = argument.matchedRight();
        }
        return result;
    }

    /** The names used alone (not as the field of something), in the order they first come. */
    static function usedNames(code:String):Array<String> {
        final result:Array<String> = [];
        final word = ~/[A-Za-z_][A-Za-z0-9_]*/;
        var offset = 0;
        var rest = code;
        while (word.match(rest)) {
            final at = word.matchedPos();
            final start = offset + at.pos;
            final name = word.matched(0);
            final before = start > 0 ? code.charAt(start - 1) : ' ';
            if (before != '.' && !result.contains(name)) result.push(name);
            offset = start + at.len;
            rest = code.substr(offset);
        }
        return result;
    }

    static function indentOf(text:String, at:Int):String {
        final start = lineStart(text, at);
        var end = start;
        while (end < text.length && (text.charAt(end) == ' ' || text.charAt(end) == '\t')) end++;
        return text.substring(start, end);
    }

    /** The function of a class whose body holds the range: where it starts, its arguments, its body, whether it is static. */
    static function enclosingFunction(text:String, from:Int, to:Int):Null<{start:Int, arguments:String, bodyOpen:Int, bodyClose:Int, isStatic:Bool}> {
        final code = codeOnly(text);
        final keyword = ~/\bfunction\s+([A-Za-z_][A-Za-z0-9_]*)\s*(<[^>]*>)?\s*\(/;
        var best = null;
        var offset = 0;
        var rest = code;
        while (keyword.match(rest)) {
            final at = keyword.matchedPos();
            final start = offset + at.pos;
            offset = start + at.len;
            rest = code.substr(offset);
            // Its arguments, then its body
            var depth = 1;
            var i = offset;
            while (i < code.length && depth > 0) {
                if (code.charAt(i) == '(') depth++;
                else if (code.charAt(i) == ')') depth--;
                i++;
            }
            final arguments = code.substring(offset, i - 1);
            final open = code.indexOf('{', i);
            final semicolon = code.indexOf(';', i);
            if (open == -1 || (semicolon != -1 && semicolon < open)) continue;
            final close = matchingBrace(code, open);
            if (close == -1 || !(open < from && to <= close)) continue;
            // The first one, the outermost: the method goes among the fields of the class, not in a local function
            final line = code.substring(lineStart(code, start), start);
            if (best == null) best = { start: start, arguments: '(' + arguments + ')', bodyOpen: open, bodyClose: close, isStatic: ~/\bstatic\b/.match(line) };
        }
        return best;
    }

}
