package hxls;

import hxls.core.Loop;
import hxls.core.Server;
import jsonrpc.Types;
import support.FakeBackend;
import utest.Assert;

class ServerTest extends utest.Test {

    var backend:FakeBackend;

    var loop:Loop;

    var server:Server;

    var sent:Array<Message> = [];

    var exits:Array<Int> = [];

    function setup() {
        backend = new FakeBackend();
        loop = new Loop(() -> backend.time);
        server = new Server(backend, loop);
        sent = [];
        exits = [];
        server.onMessage = message -> sent.push(message);
        server.onExit = code -> exits.push(code);
    }

    function request(id:Int, method:String, ?params:Any):ResponseMessage {
        server.handleMessage(({ jsonrpc: '2.0', id: id, method: method, params: params } : RequestMessage));
        loop.runPending();
        final responses = sent.filter(message -> Reflect.field(message, 'method') == null && Reflect.field(message, 'id') == id);
        Assert.equals(1, responses.length, 'one response to $method');
        return cast responses[0];
    }

    function notify(method:String, ?params:Any):Void {
        server.handleMessage(({ jsonrpc: '2.0', method: method, params: params } : NotificationMessage));
        loop.runPending();
    }

    function testNothingBeforeInitialize() {
        final response = request(1, 'textDocument/hover', {});
        Assert.equals(ErrorCodes.ServerNotInitialized, response.error.code);
    }

    function testLifeCycle() {
        final response = request(1, 'initialize', { capabilities: {} });
        Assert.isNull(response.error);
        final result:{capabilities:{}, serverInfo:{name:String, version:String}} = response.result;
        Assert.notNull(result.capabilities);
        Assert.equals(Server.NAME, result.serverInfo.name);
        Assert.isFalse(server.initialized);
        notify('initialized', {});
        Assert.isTrue(server.initialized);
        Assert.isNull(request(2, 'shutdown').error);
        notify('exit');
        Assert.same([0], exits);
    }

    function testACompilerThatDoesNotStartIsTold() {
        request(1, 'initialize', { capabilities: {} });
        notify('initialized', {});
        final states = [for (message in sent) if (Reflect.field(message, 'method') == 'haxe/serverStatus') (Reflect.field(Reflect.field(message, 'params'), 'state') : String)];
        Assert.same(['starting', 'failed'], states);
        Assert.equals(1, sent.filter(message -> Reflect.field(message, 'method') == 'window/showMessage').length);
    }

    function testExitWithoutShutdown() {
        request(1, 'initialize', { capabilities: {} });
        notify('exit');
        Assert.same([1], exits);
    }

}
