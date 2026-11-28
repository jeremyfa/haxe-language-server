package hxls.core.extensions;

import haxe.display.FsPath;
import hxls.core.workspace.Uri;

/** The path of the file a uri names. Throws for a uri that is not one of a file. */
function toFsPath(uri:DocumentUri):FsPath {
    final path = Uri.toPath(uri.toString());
    if (path == null) throw 'Invalid uri: $uri';
    return new FsPath(path);
}

function isFile(uri:DocumentUri):Bool {
    return Uri.isFile(uri.toString());
}

function isUntitled(uri:DocumentUri):Bool {
    return uri.toString().startsWith("untitled:");
}

function isHaxeFile(uri:DocumentUri):Bool {
    return uri.toString().endsWith(".hx");
}

function isHxmlFile(uri:DocumentUri):Bool {
    return uri.toString().endsWith(".hxml");
}
