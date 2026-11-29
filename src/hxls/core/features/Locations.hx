package hxls.core.features;

import hxls.core.workspace.Document;
import hxls.core.workspace.Uri;
import languageServerProtocol.Types;

/** A place the compiler tells: a file and a range in it, counted the way the compiler counts. */
typedef CompilerLocation = {
    var file:FsPath;
    var range:Range;
}

/** A place as the protocol tells it, with the text of its file when it could be read. */
typedef ResolvedLocation = {
    var uri:DocumentUri;
    var range:Range;

    /** The open document of the file, or one made from the file for the time of the request. */
    var document:Null<Document>;
}

/**
 * Turns the places the compiler tells into places of the protocol. The
 * compiler counts characters where the protocol counts UTF-16 units, so
 * the text of each file is needed: the one of the editor for an open
 * document, the one of the disk otherwise.
 */
class Locations {

    /** How many documents read from the disk are kept, the last ones asked. */
    static inline final KEPT:Int = 48;

    static final kept:Array<{path:String, document:Document}> = [];

    /**
     * The document of a file that is not open, for the text the disk has
     * now. The last ones are kept: what is worked out from a document (its
     * tokens, most of all) takes most of a second for a file of ten thousand
     * lines, and the same file is asked again and again (the one of a type
     * that is used everywhere). A file that changed gives another document.
     */
    static function fromDisk(path:String, text:String):Document {
        for (index in 0...kept.length) {
            final entry = kept[index];
            if (entry.path != path) continue;
            kept.splice(index, 1);
            if (entry.document.text == text) {
                kept.push(entry);
                return entry.document;
            }
            break;
        }
        final document = new Document(new DocumentUri(Uri.fromPath(path)), 'haxe', 0, text);
        kept.push({ path: path, document: document });
        if (kept.length > KEPT) kept.shift();
        return document;
    }

    public static function resolve(server:Server, locations:Array<CompilerLocation>, then:(resolved:Array<ResolvedLocation>) -> Void):Void {
        final documents:Map<String, Null<Document>> = new Map();
        final toRead:Array<String> = [];
        for (location in locations) {
            if (location == null) continue;
            final path = location.file.toString();
            if (documents.exists(path)) continue;
            final open = server.documents.getByPath(path);
            documents.set(path, open);
            if (open == null) toRead.push(path);
        }
        final finish = () -> {
            final result:Array<ResolvedLocation> = [];
            for (location in locations) {
                if (location == null) continue;
                final path = location.file.toString();
                final document = documents.get(path);
                result.push({
                    uri: new DocumentUri(Uri.fromPath(path)),
                    range: document != null ? document.fromCompilerRange(location.range) : location.range,
                    document: document
                });
            }
            then(result);
        };
        var left = toRead.length;
        if (left == 0) {
            finish();
            return;
        }
        for (path in toRead) {
            server.backend.fileSystem.readText(path, text -> {
                if (text != null) documents.set(path, fromDisk(path, text));
                left--;
                if (left == 0) finish();
            });
        }
    }

}
