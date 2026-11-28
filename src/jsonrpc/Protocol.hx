package jsonrpc;

import haxe.extern.EitherType;
import jsonrpc.Types;

typedef CancelParams = {
    /** The id of the request to cancel. */
    var id:RequestId;
}

class CancelNotification {
    public static inline final type = new NotificationType<CancelParams>("$/cancelRequest");
}

typedef ProgressToken = EitherType<Int, String>;

typedef ProgressParams<T> = {
    var token:ProgressToken;
    var value:T;
}

class ProgressNotification {
    public static inline final type = new NotificationType<ProgressParams<Any>>("$/progress");
}

/** The kind of values a progress reports. */
class ProgressType<P> {
    public function new() {}
}

typedef RequestHandler<P, R, E> = (params:P, token:CancellationToken, resolve:(response:R) -> Void, reject:(error:ResponseError<E>) -> Void) -> Void;

typedef NotificationHandler<P> = (params:P) -> Void;

/**
 * One end of a JSON-RPC conversation, whatever carries the messages.
 *
 * Messages that come in are given to `handleMessage`, messages that go
 * out are given to `writeMessage`. Nothing here waits or runs on its own:
 * a handler answers when it calls `resolve` or `reject`, now or later.
 */
class Protocol {

    /** Sends a message to the other end. */
    public var writeMessage:(message:Message) -> Void;

    /** Called with what went wrong in a handler, or with a message that made no sense. */
    public var logError:(message:String) -> Void = _ -> {};

    /** Called for a request no handler was registered for. Answers `MethodNotFound` by default. */
    public var onUnknownRequest:Null<(message:RequestMessage, resolve:(result:Any) -> Void, reject:(error:ResponseError<Any>) -> Void) -> Void> = null;

    final requestHandlers:Map<String, RequestHandler<Any, Any, Any>> = new Map();

    final notificationHandlers:Map<String, NotificationHandler<Any>> = new Map();

    /** The requests that came in and were not answered yet, by id. */
    final incoming:Map<String, CancellationToken> = new Map();

    /** The requests that were sent and not answered yet, by id. */
    final outgoing:Map<String, {resolve:(result:Any) -> Void, reject:(error:ResponseErrorData) -> Void}> = new Map();

    var nextRequestId:Int = 1;

    public function new(writeMessage:(message:Message) -> Void) {
        this.writeMessage = writeMessage;
    }

    /** A message from the other end: a request, a notification, or the response to a request sent from here. */
    public function handleMessage(message:Message):Void {
        final method:Null<String> = Reflect.field(message, 'method');
        final hasId = Reflect.hasField(message, 'id') && Reflect.field(message, 'id') != null;
        if (method != null) {
            if (hasId) handleRequest(cast message);
            else handleNotification(cast message);
        }
        else if (Reflect.hasField(message, 'id')) {
            handleResponse(cast message);
        }
        else {
            logError('A message that is neither a request, a notification nor a response was dropped');
        }
    }

    static inline function keyOf(id:RequestId):String {
        return Std.string(id);
    }

    function handleRequest(request:RequestMessage):Void {
        final key = keyOf(request.id);
        final token = new CancellationToken();
        incoming.set(key, token);
        var answered = false;

        final resolve = (result:Any) -> {
            if (answered) return;
            answered = true;
            incoming.remove(key);
            final response:ResponseMessage = { jsonrpc: '2.0', id: request.id, result: result };
            // A request always gets a `result`, null when there is nothing to tell
            if (result == null) Reflect.setField(response, 'result', null);
            writeMessage(response);
        };
        final reject = (error:ResponseError<Any>) -> {
            if (answered) return;
            answered = true;
            incoming.remove(key);
            final data:ResponseErrorData = { code: error.code, message: error.message };
            if (error.data != null) data.data = error.data;
            final response:ResponseMessage = { jsonrpc: '2.0', id: request.id, error: data };
            writeMessage(response);
        };

        final handler = requestHandlers.get(request.method);
        if (handler == null) {
            if (onUnknownRequest != null) onUnknownRequest(request, resolve, reject);
            else reject(new ResponseError<Any>(ErrorCodes.MethodNotFound, 'Unhandled method ${request.method}'));
            return;
        }
        try {
            handler(request.params, token, resolve, reject);
        }
        catch (e:haxe.Exception) {
            logError('Request ${request.method} failed: ${e.message}\n${e.stack}');
            reject(new ResponseError<Any>(ErrorCodes.InternalError, 'Request ${request.method} failed: ${e.message}'));
        }
    }

    function handleNotification(notification:NotificationMessage):Void {
        if (notification.method == CancelNotification.type) {
            final params:CancelParams = notification.params;
            final token = params != null ? incoming.get(keyOf(params.id)) : null;
            if (token != null) token.cancel();
            return;
        }
        final handler = notificationHandlers.get(notification.method);
        // A notification nobody listens to is dropped, as the protocol asks
        if (handler == null) return;
        try {
            handler(notification.params);
        }
        catch (e:haxe.Exception) {
            logError('Notification ${notification.method} failed: ${e.message}\n${e.stack}');
        }
    }

    function handleResponse(response:ResponseMessage):Void {
        if (response.id == null) {
            logError('A response without an id was dropped' + (response.error != null ? ': ' + response.error.message : ''));
            return;
        }
        final key = keyOf(response.id);
        final pending = outgoing.get(key);
        if (pending == null) return;
        outgoing.remove(key);
        try {
            if (response.error != null) pending.reject(response.error);
            else pending.resolve(response.result);
        }
        catch (e:haxe.Exception) {
            logError('The handler of the response $key failed: ${e.message}\n${e.stack}');
        }
    }

    public function onRequest<P, R, E>(type:RequestType<P, R, E>, handler:RequestHandler<P, R, E>):Void {
        requestHandlers.set(type, cast handler);
    }

    public function onNotification<P>(type:NotificationType<P>, handler:NotificationHandler<P>):Void {
        notificationHandlers.set(type, cast handler);
    }

    /** Whether a request of this name is handled. */
    public function handlesRequest(method:String):Bool {
        return requestHandlers.exists(method);
    }

    public function sendNotification<P>(type:NotificationType<P>, ?params:P):Void {
        final message:NotificationMessage = { jsonrpc: '2.0', method: type };
        if (params != null) message.params = params;
        writeMessage(message);
    }

    /**
     * Sends a request. `resolve` or `reject` is called when its response
     * comes. Cancelling `token` tells the other end, which may still answer.
     */
    public function sendRequest<P, R, E>(type:RequestType<P, R, E>, params:P, ?token:CancellationToken, resolve:(result:R) -> Void,
            ?reject:(error:ResponseErrorData) -> Void):Void {
        final id = nextRequestId++;
        final message:RequestMessage = { jsonrpc: '2.0', id: id, method: type };
        if (params != null) message.params = params;
        outgoing.set(keyOf(id), {
            resolve: cast resolve,
            reject: reject != null ? reject : error -> logError('Request ${(type : String)} was rejected: ${error.message}')
        });
        if (token != null) {
            token.onCancel(() -> {
                if (outgoing.exists(keyOf(id))) sendNotification(CancelNotification.type, { id: id });
            });
        }
        writeMessage(message);
    }

    public inline function sendProgress<P>(type:ProgressType<P>, token:ProgressToken, value:P):Void {
        sendNotification(ProgressNotification.type, { token: token, value: value });
    }

}
