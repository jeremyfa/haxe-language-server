package jsonrpc;

/** What a request handler rejects with. */
class ResponseError<T> {

    public final code:Int;

    public final message:String;

    public final data:Null<T>;

    public function new(code:Int, message:String, ?data:T) {
        this.code = code;
        this.message = message;
        this.data = data;
    }

    public static function internalError<T>(message:String):ResponseError<T> {
        return new ResponseError<T>(jsonrpc.Types.ErrorCodes.InternalError, message);
    }

    public function toString():String {
        return 'ResponseError($code, $message)';
    }

}
