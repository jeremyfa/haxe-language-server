package hxls.core.extensions;

import haxe.display.FsPath;
import hxls.core.workspace.Uri;

function toUri(path:FsPath):DocumentUri {
    return new DocumentUri(Uri.fromPath(path.toString()));
}
