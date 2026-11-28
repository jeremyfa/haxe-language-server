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
        final before = sent.length;
        server.handleMessage(({ jsonrpc: '2.0', id: id, method: method, params: params } : RequestMessage));
        loop.runPending();
        Assert.equals(before + 1, sent.length, 'one response to $method');
        return cast sent[sent.length - 1];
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

    function testExitWithoutShutdown() {
        request(1, 'initialize', { capabilities: {} });
        notify('exit');
        Assert.same([1], exits);
    }

}
