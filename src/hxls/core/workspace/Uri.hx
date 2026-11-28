package hxls.core.workspace;

/** Between the uris of the protocol and the paths of the file system. */
class Uri {

    /** The path a `file:` uri names, or null for any other uri. */
    public static function toPath(uri:String):Null<String> {
        if (!StringTools.startsWith(uri, 'file://')) return null;
        var rest = uri.substr(7);
        // An authority (file://server/share) is kept as the start of a network path
        var authority = '';
        if (!StringTools.startsWith(rest, '/')) {
            final slash = rest.indexOf('/');
            authority = slash == -1 ? rest : rest.substr(0, slash);
            rest = slash == -1 ? '/' : rest.substr(slash);
        }
        var path = decode(rest);
        if (authority != '' && authority != 'localhost') return '\\\\' + authority + StringTools.replace(path, '/', '\\');
        // /c:/folder is the Windows path c:\folder
        if (path.length >= 3 && path.charCodeAt(0) == '/'.code && isLetter(path.charCodeAt(1)) && path.charCodeAt(2) == ':'.code) {
            path = path.charAt(1).toLowerCase() + path.substr(2);
            return StringTools.replace(path, '/', '\\');
        }
        return path;
    }

    /** The `file:` uri of a path. */
    public static function fromPath(path:String):String {
        var normal = StringTools.replace(path, '\\', '/');
        if (StringTools.startsWith(normal, '//')) {
            // A network path: its server is the authority
            final slash = normal.indexOf('/', 2);
            final authority = slash == -1 ? normal.substr(2) : normal.substring(2, slash);
            return 'file://' + authority + encode(slash == -1 ? '/' : normal.substr(slash));
        }
        if (normal.length >= 2 && isLetter(normal.charCodeAt(0)) && normal.charCodeAt(1) == ':'.code) {
            normal = '/' + normal.charAt(0).toLowerCase() + normal.substr(1);
        }
        return 'file://' + encode(normal);
    }

    /** The same uri written the one way this server writes them, to compare two of them. */
    public static function normalize(uri:String):String {
        final path = toPath(uri);
        return path == null ? uri : fromPath(path);
    }

    public static inline function isFile(uri:String):Bool {
        return StringTools.startsWith(uri, 'file://');
    }

    public static function hasExtension(uri:String, extension:String):Bool {
        return StringTools.endsWith(uri.toLowerCase(), '.' + extension);
    }

    static inline function isLetter(code:Null<Int>):Bool {
        return code != null && ((code >= 'a'.code && code <= 'z'.code) || (code >= 'A'.code && code <= 'Z'.code));
    }

    static function decode(text:String):String {
        if (text.indexOf('%') == -1) return text;
        return try StringTools.urlDecode(StringTools.replace(text, '+', '%2B')) catch (e:haxe.Exception) text;
    }

    /** Percent-encodes a path the way editors do: everything but letters, digits, `-._~` and `/`. */
    static function encode(path:String):String {
        final bytes = haxe.io.Bytes.ofString(path);
        final out = new StringBuf();
        for (i in 0...bytes.length) {
            final c = bytes.get(i);
            if ((c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '-'.code || c == '.'.code
                || c == '_'.code || c == '~'.code || c == '/'.code) {
                out.addChar(c);
            }
            else {
                out.add('%');
                out.add(StringTools.hex(c, 2));
            }
        }
        return out.toString();
    }

}
