package hxls.core.util;

/**
 * A value that comes later, or right away, or an error instead. Nothing
 * here waits or runs on its own: listeners are called by whoever settles
 * the future, at that moment, or at once when it is already settled.
 */
class Future<T> {

    var settled:Bool = false;

    var failed:Bool = false;

    var value:Null<T> = null;

    var error:Null<Any> = null;

    var listeners:Null<Array<{onValue:(value:T) -> Void, onError:(error:Any) -> Void}>> = null;

    /** `work` is run at once, and settles the future by calling one of its two arguments. */
    public function new(work:(resolve:(value:T) -> Void, reject:(error:Any) -> Void) -> Void) {
        try {
            work(settle, fail);
        }
        catch (e:haxe.Exception) {
            fail(e.message);
        }
    }

    /** A future that already has its value. */
    public static function resolve<T>(?value:T):Future<T> {
        return new Future<T>((resolve, _) -> resolve(@:nullSafety(Off) (value : T)));
    }

    /** A future that already failed. */
    public static function reject<T>(error:Any):Future<T> {
        return new Future<T>((_, reject) -> reject(error));
    }

    /**
     * The values of several futures, in their order, once all of them
     * came. Fails with the first one that fails. The futures may be of
     * different types: the values are told as `Dynamic`, to be typed by
     * who knows what each one is.
     */
    public static function all(futures:Array<Future<Dynamic>>):Future<Array<Dynamic>> {
        return new Future<Array<Dynamic>>((resolve, reject) -> {
            final values:Array<Dynamic> = [];
            var left = futures.length;
            var done = false;
            if (left == 0) {
                resolve(values);
                return;
            }
            for (i in 0...futures.length) {
                futures[i].handle(value -> {
                    values[i] = value;
                    left--;
                    if (left == 0 && !done) {
                        done = true;
                        resolve(values);
                    }
                }, error -> {
                    if (done) return;
                    done = true;
                    reject(error);
                });
            }
        });
    }

    function settle(value:T):Void {
        if (settled) return;
        settled = true;
        this.value = value;
        final told = listeners;
        listeners = null;
        if (told != null) {
            for (listener in told) listener.onValue(value);
        }
    }

    function fail(error:Any):Void {
        if (settled) return;
        settled = true;
        failed = true;
        this.error = error;
        final told = listeners;
        listeners = null;
        if (told != null) {
            for (listener in told) listener.onError(error);
        }
    }

    /** Calls one of the two once the future is settled. */
    public function handle(onValue:(value:T) -> Void, onError:(error:Any) -> Void):Void {
        if (settled) {
            if (failed) onError(@:nullSafety(Off) (error : Any));
            else onValue(@:nullSafety(Off) (value : T));
            return;
        }
        if (listeners == null) listeners = [];
        listeners.push({ onValue: onValue, onError: onError });
    }

    /** What `callback` makes of the value, as a future. An error goes through, and what `callback` throws is one. */
    public inline function then<R>(callback:(value:T) -> R):Future<R> {
        return map(callback);
    }

    public function map<R>(callback:(value:T) -> R):Future<R> {
        return new Future<R>((resolve, reject) -> handle(value -> {
            var result:R;
            try {
                result = callback(value);
            }
            catch (e:haxe.Exception) {
                reject(e.message);
                return;
            }
            resolve(result);
        }, reject));
    }

    /** Like `then`, for a callback that answers a future: the result is the value of that future. */
    public function next<R>(callback:(value:T) -> Future<R>):Future<R> {
        return new Future<R>((resolve, reject) -> handle(value -> {
            var inner:Future<R>;
            try {
                inner = callback(value);
            }
            catch (e:haxe.Exception) {
                reject(e.message);
                return;
            }
            inner.handle(resolve, reject);
        }, reject));
    }

    /** Calls `callback` when the future failed. */
    public function catchError(callback:(error:Any) -> Void):Future<T> {
        handle(_ -> {}, callback);
        return this;
    }

}
