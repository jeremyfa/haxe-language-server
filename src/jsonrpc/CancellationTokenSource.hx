package jsonrpc;

/** The side that owns a cancellation token: it gives the token away and keeps the right to cancel it. */
class CancellationTokenSource {

    public final token:CancellationToken = new CancellationToken();

    public function new() {}

    public function cancel():Void {
        token.cancel();
    }

}
