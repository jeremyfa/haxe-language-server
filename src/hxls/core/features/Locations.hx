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
                if (text != null) documents.set(path, new Document(new DocumentUri(Uri.fromPath(path)), 'haxe', 0, text));
                left--;
                if (left == 0) finish();
            });
        }
    }

}
