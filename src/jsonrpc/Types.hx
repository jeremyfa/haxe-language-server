package jsonrpc;

import haxe.extern.EitherType;

/**
 * The messages of JSON-RPC 2.0, as the Language Server Protocol uses them.
 *
 * The names of this package are the ones the typedefs of the protocol
 * (`languageServerProtocol`) refer to.
 */
typedef Message = {
    /** Always `2.0`. */
    var jsonrpc:String;
}

typedef RequestId = EitherType<Int, String>;

/** A request: whoever handles it has to send a response back. */
typedef RequestMessage = Message & {
    var id:RequestId;
    var method:String;
    var ?params:Any;
}

/** The response to a request: a `result` on success, an `error` otherwise. */
typedef ResponseMessage = Message & {
    var id:Null<RequestId>;
    var ?result:Any;
    var ?error:ResponseErrorData;
}

typedef ResponseErrorData = {
    var code:Int;
    var message:String;
    var ?data:Any;
}

/** A notification: nothing is sent back. */
typedef NotificationMessage = Message & {
    var method:String;
    var ?params:Any;
}

/** The name of a request, with the types of its params, of its result and of the data of its error. */
abstract RequestType<TParams, TResponse, TError>(String) to String {
    public inline function new(method:String) this = method;
}

/** The name of a notification, with the type of its params. */
abstract NotificationType<TParams>(String) to String {
    public inline function new(method:String) this = method;
}

/** For the requests whose error carries no data. */
enum NoData {}

/** The error codes of JSON-RPC and of the Language Server Protocol. */
class ErrorCodes {
    public static inline final ParseError:Int = -32700;
    public static inline final InvalidRequest:Int = -32600;
    public static inline final MethodNotFound:Int = -32601;
    public static inline final InvalidParams:Int = -32602;
    public static inline final InternalError:Int = -32603;
    public static inline final ServerNotInitialized:Int = -32002;
    public static inline final UnknownErrorCode:Int = -32001;
    public static inline final RequestFailed:Int = -32803;
    public static inline final ServerCancelled:Int = -32802;
    public static inline final ContentModified:Int = -32801;
    public static inline final RequestCancelled:Int = -32800;
}
