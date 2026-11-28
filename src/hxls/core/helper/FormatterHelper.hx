package hxls.core.helper;

import formatter.Formatter;
import tokentree.TokenTreeBuilder;

/** Formats pieces of code the server writes (an extracted variable, sorted imports), with the settings of the project. */
class FormatterHelper {
    public static function formatText(doc:Document, server:Server, code:String, entryPoint:TokenTreeEntryPoint):String {
        final path = doc.path;
        final origin = path != null ? SourceFile(path) : Snippet;
        final config = server.formatting.configFor(path);
        try {
            switch Formatter.format(Code(code, origin), config, null, entryPoint) {
                case Success(formattedCode):
                    return formattedCode;
                case Failure(_):
                case Disabled:
            }
        } catch (e:haxe.Exception) {}
        return code;
    }

    public static function formatSnippet(server:Server, path:FsPath, code:String, entryPoint:TokenTreeEntryPoint, ?indentOffset:Int):String {
        final config = server.formatting.configFor(path.toString());
        try {
            switch Formatter.format(Code(code, Snippet), config, null, entryPoint, null, indentOffset) {
                case Success(formattedCode):
                    return formattedCode;
                case Failure(_):
                case Disabled:
            }
        } catch (e:haxe.Exception) {}
        return code;
    }
}
