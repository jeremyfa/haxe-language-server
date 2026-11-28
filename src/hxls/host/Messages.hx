package hxls.host;

/** Messages as plain data: structures, arrays, strings, numbers. */
class Messages {

    /**
     * A copy that shares nothing that can change with the original, so
     * that it can be handed to another thread. Strings are shared: they
     * cannot change.
     */
    public static function clone(value:Null<Any>):Null<Any> {
        if (value == null) return null;
        if (Std.isOfType(value, String) || Std.isOfType(value, Float) || Std.isOfType(value, Bool)) return value;
        if (Std.isOfType(value, Array)) {
            final source:Array<Any> = value;
            final copy:Array<Any> = [];
            for (item in source) copy.push(clone(item));
            return copy;
        }
        if (Reflect.isObject(value)) {
            final copy:{} = {};
            for (name in Reflect.fields(value)) Reflect.setField(copy, name, clone(Reflect.field(value, name)));
            return copy;
        }
        return value;
    }

}
