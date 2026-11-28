package hxls.core.workspace;

import hxls.core.syntax.TokenTreeManager;
import languageServerProtocol.Types;

/** What an offset given to a document counts. */
enum abstract DocumentOffsetKind(Int) {
    /** UTF-16 units: an index in the text. */
    final Utf16;

    /** Bytes of UTF-8: what the tokens of the document count. */
    final Utf8;
}

/**
 * A document the client has open: its text as the client sees it, which
 * may differ from the file.
 *
 * Three ways to say where something is:
 * - an offset in `text`, in UTF-16 code units (what a Haxe `String` counts);
 * - a `Position` of the protocol, a line and UTF-16 code units in it;
 * - what the compiler counts, Unicode characters: `toCompiler*` and
 *   `fromCompiler*` go between the two.
 */
class Document {

    public final uri:DocumentUri;

    /** The path of the file, or null when the uri is not one of a file. */
    public final path:Null<String>;

    public final languageId:String;

    public var version(default, null):Int;

    public var text(default, null):String;

    /** A number no other text of any document has: it changes each time the text does. */
    public var revision(default, null):Int;

    static var nextRevision:Int = 1;

    public var lineCount(get, never):Int;

    /** Where each line starts in `text`. Computed when asked for, dropped when the text changes. */
    var lineOffsets:Null<Array<Int>> = null;

    /** The tokens of the text and their tree, or null when the text could not be read as Haxe. Built when asked for. */
    public var tokens(get, never):Null<TokenTreeManager>;

    var builtTokens:Null<TokenTreeManager> = null;

    var tokensTried:Bool = false;

    /** Whether the text has a character outside the basic plane, which the compiler and the protocol count differently. */
    var surrogates:Null<Bool> = null;

    public function new(uri:DocumentUri, languageId:String, version:Int, text:String) {
        this.uri = uri;
        this.path = Uri.toPath(uri.toString());
        this.languageId = languageId;
        this.version = version;
        this.text = text;
        this.revision = nextRevision++;
    }

    /** Applies the changes of a `textDocument/didChange`, in order. */
    public function update(changes:Array<TextDocumentContentChangeEvent>, version:Int):Void {
        for (listener in updateListeners.copy()) listener(this, changes, version);
        this.version = version;
        for (change in changes) {
            final range:Null<Range> = Reflect.field(change, 'range');
            if (range == null) {
                text = change.text;
            }
            else {
                final start = offsetAt(range.start);
                final end = offsetAt(range.end);
                text = text.substring(0, start) + change.text + text.substring(end);
            }
            lineOffsets = null;
            surrogates = null;
        }
        builtTokens = null;
        tokensTried = false;
        revision = nextRevision++;
    }

    function offsets():Array<Int> {
        var result = lineOffsets;
        if (result == null) {
            result = [0];
            var i = 0;
            final length = text.length;
            while (i < length) {
                final c = StringTools.fastCodeAt(text, i);
                i++;
                if (c == '\n'.code) result.push(i);
                else if (c == '\r'.code) {
                    if (i < length && StringTools.fastCodeAt(text, i) == '\n'.code) i++;
                    result.push(i);
                }
            }
            lineOffsets = result;
        }
        return result;
    }

    function get_lineCount():Int {
        return offsets().length;
    }

    public function positionAt(offset:Int, kind:DocumentOffsetKind = Utf16):Position {
        if (kind == Utf8) offset = fromByteOffset(offset);
        if (offset < 0) offset = 0;
        else if (offset > text.length) offset = text.length;
        final offsets = offsets();
        var low = 0;
        var high = offsets.length;
        while (low < high) {
            final mid = (low + high) >> 1;
            if (offsets[mid] > offset) high = mid;
            else low = mid + 1;
        }
        final line = low - 1;
        return { line: line, character: offset - offsets[line] };
    }

    public function offsetAt(position:Position):Int {
        final offsets = offsets();
        if (position.line >= offsets.length) return text.length;
        if (position.line < 0) return 0;
        final start = offsets[position.line];
        final next = position.line + 1 < offsets.length ? offsets[position.line + 1] : text.length;
        final offset = start + position.character;
        return offset < start ? start : (offset > next ? next : offset);
    }

    overload public extern inline function rangeAt(start:Int, end:Int, kind:DocumentOffsetKind = Utf16):Range {
        return { start: positionAt(start, kind), end: positionAt(end, kind) };
    }

    /** The range of a position of the parser: its `min` and `max` offsets. */
    overload public extern inline function rangeAt(pos:haxe.macro.Expr.Position, kind:DocumentOffsetKind = Utf16):Range {
        return rangeAt(pos.min, pos.max, kind);
    }

    /** The text of a line, with the characters that end it. */
    public function lineAt(line:Int):String {
        final offsets = offsets();
        if (line < 0 || line >= offsets.length) return '';
        return line == offsets.length - 1 ? text.substring(offsets[line]) : text.substring(offsets[line], offsets[line + 1]);
    }

    /** The range of the line an offset is in, without the spaces that end it. */
    public function lineRangeAt(offsetInLine:Int):Range {
        final start = positionAt(offsetInLine);
        final line = lineAt(start.line);
        return { start: { line: start.line, character: 0 }, end: { line: start.line, character: StringTools.rtrim(line).length } };
    }

    /** The text of a range, or the whole text. */
    public function textIn(?range:Range):String {
        if (range == null) return text;
        return text.substring(offsetAt(range.start), offsetAt(range.end));
    }

    /** Called before each change of the text, with the changes that come. */
    final updateListeners:Array<(document:Document, changes:Array<TextDocumentContentChangeEvent>, version:Int) -> Void> = [];

    public function addUpdateListener(listener:(document:Document, changes:Array<TextDocumentContentChangeEvent>, version:Int) -> Void):Void {
        updateListeners.push(listener);
    }

    public function removeUpdateListener(listener:(document:Document, changes:Array<TextDocumentContentChangeEvent>, version:Int) -> Void):Void {
        updateListeners.remove(listener);
    }

    function get_tokens():Null<TokenTreeManager> {
        if (!tokensTried) {
            tokensTried = true;
            try {
                builtTokens = TokenTreeManager.create(text);
            }
            catch (e:haxe.Exception) {
                builtTokens = null;
            }
        }
        return builtTokens;
    }

    /** The range of a position in the text, as the parser tells it: `min` and `max` offsets. */
    public function rangeOf(pos:haxe.macro.Expr.Position):Range {
        return rangeAt(pos.min, pos.max);
    }

    /** The spaces and tabs a line starts with. */
    public function indentAt(line:Int):String {
        final content = lineAt(line);
        var end = 0;
        while (end < content.length) {
            final c = StringTools.fastCodeAt(content, end);
            if (c != ' '.code && c != '\t'.code) break;
            end++;
        }
        return content.substr(0, end);
    }

    /** The character at a position, or an empty string past the end. */
    public function characterAt(position:Position):String {
        final offset = offsetAt(position);
        return offset < text.length ? text.charAt(offset) : '';
    }

    /** An offset counted in bytes of UTF-8 (what the tokens of the document count) as an offset in `text`. */
    public function fromByteOffset(byteOffset:Int):Int {
        var bytes = 0;
        var i = 0;
        final length = text.length;
        while (i < length && bytes < byteOffset) {
            final c = StringTools.fastCodeAt(text, i);
            if (c < 0x80) bytes += 1;
            else if (c < 0x800) bytes += 2;
            else if (c >= 0xD800 && c < 0xDC00) {
                // A pair of units is one character of four bytes
                bytes += 4;
                i++;
            }
            else bytes += 3;
            i++;
        }
        return i;
    }

    /** An offset in `text` counted in bytes of UTF-8. */
    public function toByteOffset(offset:Int):Int {
        var bytes = 0;
        var i = 0;
        final end = offset < text.length ? offset : text.length;
        while (i < end) {
            final c = StringTools.fastCodeAt(text, i);
            if (c < 0x80) bytes += 1;
            else if (c < 0x800) bytes += 2;
            else if (c >= 0xD800 && c < 0xDC00) {
                bytes += 4;
                i++;
            }
            else bytes += 3;
            i++;
        }
        return bytes;
    }

    function hasSurrogates():Bool {
        var result = surrogates;
        if (result == null) {
            result = false;
            for (i in 0...text.length) {
                final c = StringTools.fastCodeAt(text, i);
                if (c >= 0xD800 && c < 0xDC00) {
                    result = true;
                    break;
                }
            }
            surrogates = result;
        }
        return result;
    }

    /** An offset in `text` as the compiler counts it: in characters. */
    public function toCompilerOffset(offset:Int):Int {
        if (!hasSurrogates()) return offset;
        var result = offset;
        final end = offset < text.length ? offset : text.length;
        for (i in 0...end) {
            final c = StringTools.fastCodeAt(text, i);
            if (c >= 0xD800 && c < 0xDC00) result--;
        }
        return result;
    }

    /** An offset the compiler gave, in characters, as an offset in `text`. */
    public function fromCompilerOffset(offset:Int):Int {
        if (!hasSurrogates()) return offset;
        var characters = 0;
        var i = 0;
        final length = text.length;
        while (i < length && characters < offset) {
            final c = StringTools.fastCodeAt(text, i);
            if (c >= 0xD800 && c < 0xDC00) i++;
            i++;
            characters++;
        }
        return i;
    }

    /** A position the compiler gave (a line and characters in it) as a position of the protocol. */
    public function fromCompilerPosition(position:Position):Position {
        if (!hasSurrogates()) return position;
        final line = lineAt(position.line);
        var characters = 0;
        var i = 0;
        while (i < line.length && characters < position.character) {
            final c = StringTools.fastCodeAt(line, i);
            if (c >= 0xD800 && c < 0xDC00) i++;
            i++;
            characters++;
        }
        return { line: position.line, character: i + (position.character - characters) };
    }

    public function fromCompilerRange(range:Range):Range {
        if (!hasSurrogates()) return range;
        return { start: fromCompilerPosition(range.start), end: fromCompilerPosition(range.end) };
    }

}
