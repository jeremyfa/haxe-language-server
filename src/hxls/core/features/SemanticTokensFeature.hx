package hxls.core.features;

import hxls.core.compiler.FileAnswers;
import hxls.core.util.Fields;
import hxls.core.workspace.Document;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.SemanticTokens;
import languageServerProtocol.protocol.SemanticTokens;

private typedef Token = {
    var line:Int;
    var start:Int;
    var length:Int;
    var type:Int;
    var modifiers:Int;
}

/**
 * The names of a file colored by what they are: a local, an argument, a
 * field, a method, a type and its kind. The compiler tells it from the
 * typed code (`display/semanticTokens`, a method of the compilers that
 * have it): with another compiler there are no tokens, and the grammar of
 * the editor colors the file alone.
 */
class SemanticTokensFeature {

    public static inline final METHOD:String = 'display/semanticTokens';

    public static final TYPES:Array<String> = [
        'class', 'interface', 'enum', 'type', 'typeParameter', 'parameter', 'variable', 'property', 'enumMember', 'function', 'method', 'macro'
    ];

    public static final MODIFIERS:Array<String> = ['declaration', 'static', 'readonly'];

    /** What the compiler calls a kind, as a type of the protocol. */
    static final KINDS:Map<String, String> = [
        'class' => 'class',
        'interface' => 'interface',
        'enum' => 'enum',
        'enumAbstract' => 'enum',
        'abstract' => 'class',
        'typedef' => 'type',
        'typeParameter' => 'typeParameter',
        'parameter' => 'parameter',
        'variable' => 'variable',
        'property' => 'property',
        'enumMember' => 'enumMember',
        'function' => 'function',
        'method' => 'method',
        'macro' => 'macro'
    ];

    final server:Server;
    final answers:FileAnswers;

    public function new(server:Server) {
        this.server = server;
        answers = new FileAnswers(server, METHOD);
        server.protocol.onRequest(SemanticTokensRequest.type, onFull);
        server.protocol.onRequest(SemanticTokensRangeRequest.type, onRange);
    }

    function onFull(params:SemanticTokensParams, token:CancellationToken, resolve:Null<SemanticTokens>->Void, reject:ResponseError<NoData>->Void):Void {
        tokensOf(params.textDocument.uri, null, token, resolve, reject);
    }

    function onRange(params:SemanticTokensRangeParams, token:CancellationToken, resolve:Null<SemanticTokens>->Void, reject:ResponseError<NoData>->Void):Void {
        tokensOf(params.textDocument.uri, params.range, token, resolve, reject);
    }

    function tokensOf(uri:DocumentUri, range:Null<Range>, token:CancellationToken, resolve:Null<SemanticTokens>->Void, reject:ResponseError<NoData>->Void):Void {
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            reject.noFittingDocument(uri);
            return;
        }
        final revision = doc.revision;
        answers.get(doc, told -> {
            final rows = Fields.asArray(told);
            // The text moved on while the compiler worked: the client asks again for the new one
            if (rows == null || token.canceled || doc.revision != revision) {
                resolve(null);
                return;
            }
            resolve({ data: encode(read(doc, rows, range)) });
        });
    }

    /** The rows the compiler told, kept where the text reads the name they tell. */
    static function read(doc:Document, rows:Array<Any>, range:Null<Range>):Array<Token> {
        final tokens:Array<Token> = [];
        for (row in rows) {
            final cells = Fields.asArray(row);
            if (cells == null || cells.length < 8) continue;
            final startLine:Int = cells[0];
            final endLine:Int = cells[2];
            if (startLine != endLine) continue;
            if (range != null && (startLine < range.start.line || startLine > range.end.line)) continue;
            final name = Fields.asString(cells[4]);
            final kind = Fields.asString(cells[5]);
            if (name == null || kind == null) continue;
            final type = KINDS.get(kind);
            if (type == null) continue;
            final from = doc.fromCompilerPosition({ line: startLine, character: (cells[1] : Int) });
            final to = doc.fromCompilerPosition({ line: startLine, character: (cells[3] : Int) });
            final line = doc.lineAt(startLine);
            var start = from.character;
            var end = to.character;
            if (start < 0 || end > line.length || end <= start) continue;
            final inPath:Bool = cells[7] == true;
            if (inPath) {
                // The position is the one of a whole path (`pack.Name<T>`): the name ends what comes before its parameters
                var written = line.substring(start, end);
                final params = written.indexOf('<');
                if (params != -1) written = written.substr(0, params);
                written = StringTools.rtrim(written);
                if (!StringTools.endsWith(written, name)) continue;
                start = start + written.length - name.length;
                end = start + name.length;
            } else if (line.substring(start, end) != name) continue;
            // A whole name, not the end or the start of a longer one
            if (start > 0 && isNameCharacter(StringTools.fastCodeAt(line, start - 1))) continue;
            if (end < line.length && isNameCharacter(StringTools.fastCodeAt(line, end))) continue;
            var modifiers = 0;
            for (modifier in (Fields.asArray(cells[6]) ?? [])) {
                final index = MODIFIERS.indexOf(Fields.asString(modifier) ?? '');
                if (index != -1) modifiers |= 1 << index;
            }
            tokens.push({ line: startLine, start: start, length: end - start, type: TYPES.indexOf(type), modifiers: modifiers });
        }
        tokens.sort((a, b) -> a.line != b.line ? a.line - b.line : (a.start != b.start ? a.start - b.start : b.length - a.length));
        // One token for a place: the first one told wins
        final kept:Array<Token> = [];
        for (token in tokens) {
            final last = kept.length > 0 ? kept[kept.length - 1] : null;
            if (last != null && last.line == token.line && token.start < last.start + last.length) continue;
            kept.push(token);
        }
        return kept;
    }

    static inline function isNameCharacter(code:Int):Bool {
        return (code >= 'a'.code && code <= 'z'.code) || (code >= 'A'.code && code <= 'Z'.code) || (code >= '0'.code && code <= '9'.code) || code == '_'.code;
    }

    /** Five numbers for a token, each place told from the token before, as the protocol wants. */
    static function encode(tokens:Array<Token>):Array<Int> {
        final data:Array<Int> = [];
        var line = 0;
        var start = 0;
        for (token in tokens) {
            final deltaLine = token.line - line;
            data.push(deltaLine);
            data.push(deltaLine == 0 ? token.start - start : token.start);
            data.push(token.length);
            data.push(token.type);
            data.push(token.modifiers);
            line = token.line;
            start = token.start;
        }
        return data;
    }

}
