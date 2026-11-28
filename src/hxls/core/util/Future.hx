package hxls.core.util;

/**
 * A value that comes later, or right away. Nothing here waits or runs on
 * its own: `then` is called by whoever settles the value, at that moment,
 * or at once when the value is already there.
 */
class Future<T> {

    var settled:Bool = false;

    var value:Null<T> = null;

    var listeners:Null<Array<(value:T) -> Void>> = null;

    /** `work` is run at once, and gives the value by calling its argument. */
    public function new(work:(resolve:(value:T) -> Void) -> Void) {
        work(settle);
    }

    /** A future that already has its value. */
    public static function resolve<T>(value:T):Future<T> {
        return new Future<T>(resolve -> resolve(value));
    }

    function settle(value:T):Void {
        if (settled) return;
        settled = true;
        this.value = value;
        final told = listeners;
        listeners = null;
        if (told != null) {
            for (listener in told) listener(value);
        }
    }

    public function then(listener:(value:T) -> Void):Void {
        if (settled) {
            listener(@:nullSafety(Off) (value : T));
            return;
        }
        if (listeners == null) listeners = [];
        listeners.push(listener);
    }

}
