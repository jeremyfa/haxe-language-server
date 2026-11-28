package hxls.core.util;

/** Short ways to say what to do with a value that may be null. Brought in everywhere under `hxls.core` by its `import.hx`. */
class Nulls {

    /** The value, known not to be null. Throws when it is. */
    public static inline function sure<T>(value:Null<T>):T {
        if (value == null) throw new haxe.Exception('A value that had to be there is null');
        return @:nullSafety(Off) (value : T);
    }

    /** The value, or `fallback` when it is null. */
    public static inline function or<T>(value:Null<T>, fallback:T):T {
        return value == null ? fallback : @:nullSafety(Off) (value : T);
    }

    /** What `callback` makes of the value, or null when the value is null. */
    public static inline function let<T, R>(value:Null<T>, callback:(value:T) -> R):Null<R> {
        return value == null ? null : callback(@:nullSafety(Off) (value : T));
    }

    /** Whether the value is there and `condition` holds for it. */
    public static inline function check<T>(value:Null<T>, condition:(value:T) -> Bool):Bool {
        return value != null && condition(@:nullSafety(Off) (value : T));
    }

}
