package hxls.core.util;

/**
 * Typed reads in a value whose shape is not known when compiling (what a
 * client sends as options, what a compiler answers): each one gives the
 * field when it is there with the right type, a default otherwise.
 */
class Fields {

    public static inline function isString(value:Null<Any>):Bool {
        return Std.isOfType(value, String);
    }

    public static inline function isArray(value:Null<Any>):Bool {
        return Std.isOfType(value, Array);
    }

    /** The value when it is a string, null otherwise. */
    public static function asString(value:Null<Any>):Null<String> {
        return Std.isOfType(value, String) ? (value : String) : null;
    }

    /** The value when it is an array, null otherwise. */
    public static function asArray(value:Null<Any>):Null<Array<Any>> {
        return Std.isOfType(value, Array) ? (value : Array<Any>) : null;
    }

    public static function get(value:Null<Any>, name:String):Null<Any> {
        if (value == null || !Reflect.isObject(value) || Std.isOfType(value, String) || Std.isOfType(value, Array)) return null;
        return Reflect.field(value, name);
    }

    /** A field reached through several names, one inside the other. */
    public static function path(value:Null<Any>, names:Array<String>):Null<Any> {
        var current = value;
        for (name in names) {
            current = get(current, name);
            if (current == null) return null;
        }
        return current;
    }

    public static function string(value:Null<Any>, name:String, ?fallback:String):Null<String> {
        final found = get(value, name);
        return Std.isOfType(found, String) ? (found : String) : fallback;
    }

    public static function bool(value:Null<Any>, name:String, fallback:Bool):Bool {
        final found = get(value, name);
        return Std.isOfType(found, Bool) ? (found : Bool) : fallback;
    }

    public static function int(value:Null<Any>, name:String, fallback:Int):Int {
        final found = get(value, name);
        return Std.isOfType(found, Int) ? (found : Int) : (Std.isOfType(found, Float) ? Std.int((found : Float)) : fallback);
    }

    public static function float(value:Null<Any>, name:String, fallback:Float):Float {
        final found = get(value, name);
        return Std.isOfType(found, Float) ? (found : Float) : fallback;
    }

    public static function array(value:Null<Any>, name:String):Null<Array<Any>> {
        final found = get(value, name);
        return Std.isOfType(found, Array) ? (found : Array<Any>) : null;
    }

    /** An array field with its strings only, or null when the field is not an array. */
    public static function strings(value:Null<Any>, name:String):Null<Array<String>> {
        final found = array(value, name);
        if (found == null) return null;
        return [for (item in found) if (Std.isOfType(item, String)) (item : String)];
    }

}
