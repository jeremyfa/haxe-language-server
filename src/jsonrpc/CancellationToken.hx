package jsonrpc;

/**
 * Tells a request handler that its answer is not wanted anymore. A
 * handler that takes time looks at `canceled` before going on, or asks to
 * be told with `onCancel`.
 */
class CancellationToken {

    public var canceled(default, null):Bool = false;

    var listeners:Null<Array<() -> Void>> = null;

    public function new() {}

    /** Calls `listener` when the request is cancelled, right away when it already is. */
    public function onCancel(listener:() -> Void):Void {
        if (canceled) {
            listener();
            return;
        }
        // The token that is never cancelled keeps nothing
        if (this == none) return;
        if (listeners == null) listeners = [];
        listeners.push(listener);
    }

    /** For the side that owns the token. */
    public function cancel():Void {
        if (canceled) return;
        canceled = true;
        final told = listeners;
        listeners = null;
        if (told != null) {
            for (listener in told) listener();
        }
    }

    /** A token that is never cancelled. */
    public static final none:CancellationToken = new CancellationToken();

}
