package hxls.core;

import hxls.backend.Backend;
import jsonrpc.CancellationToken;
import jsonrpc.Protocol;
import jsonrpc.Types;
import languageServerProtocol.protocol.Protocol;

/**
 * The language server: messages of the Language Server Protocol come in
 * through `handleMessage` and go out through `onMessage`, as structures.
 * It does not know what carries them (a pipe, a queue between two
 * threads, a direct call), nor what system it runs on: see `hxls.host` and
 * `hxls.backend`.
 *
 * Everything here runs on the thread of its loop.
 */
class Server {

    public static inline final NAME:String = 'Haxe Language Server';

    public static inline final VERSION:String = '0.1.0';

    public final backend:Backend;

    public final loop:Loop;

    public final protocol:Protocol;

    /** A message for the client. */
    public var onMessage:(message:Message) -> Void = _ -> {};

    /** The client asked the server to exit: 0 after a shutdown request, 1 otherwise. */
    public var onExit:(code:Int) -> Void = _ -> {};

    /** What the client told of itself when it initialized the server, or null before that. */
    public var clientCapabilities(default, null):Null<ClientCapabilities> = null;

    public var initialized(default, null):Bool = false;

    public var shutdownRequested(default, null):Bool = false;

    public function new(backend:Backend, loop:Loop) {
        this.backend = backend;
        this.loop = loop;
        protocol = new Protocol(message -> onMessage(message));
        protocol.logError = message -> backend.log(message);
        loop.onError = error -> backend.log('Uncaught: ${error.message}\n${error.stack}');

        protocol.onRequest(InitializeRequest.type, onInitialize);
        protocol.onNotification(InitializedNotification.type, _ -> initialized = true);
        protocol.onRequest(ShutdownRequest.type, (_, _, resolve, _) -> {
            shutdownRequested = true;
            resolve(null);
        });
        protocol.onNotification(ExitNotification.type, _ -> onExit(shutdownRequested ? 0 : 1));
    }

    /** A message of the client. Has to be called on the thread of the loop. */
    public function handleMessage(message:Message):Void {
        final method:Null<String> = Reflect.field(message, 'method');
        final isRequest = method != null && Reflect.field(message, 'id') != null;
        // Before it is initialized, a server answers nothing but the request that does it
        if (clientCapabilities == null && isRequest && method != InitializeRequest.type) {
            final request:RequestMessage = cast message;
            onMessage(({
                jsonrpc: '2.0',
                id: request.id,
                error: { code: ErrorCodes.ServerNotInitialized, message: 'The server is not initialized' }
            } : ResponseMessage));
            return;
        }
        protocol.handleMessage(message);
    }

    function onInitialize(params:InitializeParams, token:CancellationToken, resolve:InitializeResult->Void, reject:jsonrpc.ResponseError<InitializeError>->Void):Void {
        clientCapabilities = params.capabilities;
        resolve({
            capabilities: capabilities(),
            serverInfo: { name: NAME, version: VERSION }
        });
    }

    /** What the server tells the client it can do. */
    function capabilities():ServerCapabilities {
        return {};
    }

}
