package hxls;

import jsonrpc.CancellationToken;
import jsonrpc.Protocol;
import jsonrpc.ResponseError;
import jsonrpc.Types;
import utest.Assert;

class ProtocolTest extends utest.Test {

    static final add = new RequestType<{a:Int, b:Int}, Int, NoData>('math/add');

    static final ping = new NotificationType<{text:String}>('test/ping');

    var sent:Array<Message> = [];

    var protocol:Protocol;

    function setup() {
        sent = [];
        protocol = new Protocol(message -> sent.push(message));
    }

    function json(message:Message):String {
        // Through a parse, so that the order of the fields does not depend on the target
        final value:Dynamic = message;
        final fields = Reflect.fields(value);
        fields.sort(Reflect.compare);
        return [for (field in fields) field + '=' + haxe.Json.stringify(Reflect.field(value, field))].join(' ');
    }

    function testRequestIsAnswered() {
        protocol.onRequest(add, (params, _, resolve, _) -> resolve(params.a + params.b));
        protocol.handleMessage(({ jsonrpc: '2.0', id: 7, method: 'math/add', params: { a: 2, b: 3 } } : RequestMessage));
        Assert.equals(1, sent.length);
        Assert.equals('id=7 jsonrpc="2.0" result=5', json(sent[0]));
    }

    function testAnswerLater() {
        var later:Null<Int->Void> = null;
        protocol.onRequest(add, (params, _, resolve, _) -> later = resolve);
        protocol.handleMessage(({ jsonrpc: '2.0', id: 'x', method: 'math/add', params: { a: 1, b: 1 } } : RequestMessage));
        Assert.equals(0, sent.length);
        later(2);
        later(3);
        Assert.equals(1, sent.length);
        Assert.equals('id="x" jsonrpc="2.0" result=2', json(sent[0]));
    }

    function testNullResultIsWritten() {
        protocol.onRequest(new RequestType<Any, Any, NoData>('nothing'), (_, _, resolve, _) -> resolve(null));
        protocol.handleMessage(({ jsonrpc: '2.0', id: 1, method: 'nothing' } : RequestMessage));
        Assert.isTrue(Reflect.hasField(sent[0], 'result'));
        Assert.equals('id=1 jsonrpc="2.0" result=null', json(sent[0]));
    }

    function testUnknownRequest() {
        protocol.handleMessage(({ jsonrpc: '2.0', id: 1, method: 'who/knows' } : RequestMessage));
        final response:ResponseMessage = cast sent[0];
        Assert.equals(ErrorCodes.MethodNotFound, response.error.code);
    }

    function testRejectAndThrow() {
        protocol.onRequest(add, (_, _, _, reject) -> reject(new ResponseError(ErrorCodes.InvalidParams, 'no')));
        protocol.handleMessage(({ jsonrpc: '2.0', id: 1, method: 'math/add' } : RequestMessage));
        protocol.onRequest(add, (_, _, _, _) -> throw 'boom');
        protocol.handleMessage(({ jsonrpc: '2.0', id: 2, method: 'math/add' } : RequestMessage));
        final first:ResponseMessage = cast sent[0];
        final second:ResponseMessage = cast sent[1];
        Assert.equals(ErrorCodes.InvalidParams, first.error.code);
        Assert.equals('no', first.error.message);
        Assert.equals(ErrorCodes.InternalError, second.error.code);
    }

    function testNotification() {
        var got:Null<String> = null;
        protocol.onNotification(ping, params -> got = params.text);
        protocol.handleMessage(({ jsonrpc: '2.0', method: 'test/ping', params: { text: 'hi' } } : NotificationMessage));
        protocol.handleMessage(({ jsonrpc: '2.0', method: 'test/unknown' } : NotificationMessage));
        Assert.equals('hi', got);
        Assert.equals(0, sent.length);
    }

    function testCancelReachesTheHandler() {
        var token:Null<CancellationToken> = null;
        var told = 0;
        protocol.onRequest(add, (_, t, _, _) -> {
            token = t;
            t.onCancel(() -> told++);
        });
        protocol.handleMessage(({ jsonrpc: '2.0', id: 4, method: 'math/add' } : RequestMessage));
        Assert.isFalse(token.canceled);
        protocol.handleMessage(({ jsonrpc: '2.0', method: "$/cancelRequest", params: { id: 4 } } : NotificationMessage));
        Assert.isTrue(token.canceled);
        Assert.equals(1, told);
    }

    function testSendRequest() {
        var result = -1;
        var error:Null<String> = null;
        protocol.sendRequest(add, { a: 1, b: 2 }, value -> result = value);
        protocol.sendRequest(add, { a: 1, b: 2 }, value -> result = value, e -> error = e.message);
        final first:RequestMessage = cast sent[0];
        final second:RequestMessage = cast sent[1];
        Assert.equals('math/add', first.method);
        Assert.notEquals(first.id, second.id);
        protocol.handleMessage(({ jsonrpc: '2.0', id: first.id, result: 3 } : ResponseMessage));
        protocol.handleMessage(({ jsonrpc: '2.0', id: second.id, error: { code: 1, message: 'bad' } } : ResponseMessage));
        Assert.equals(3, result);
        Assert.equals('bad', error);
    }

    function testCancelASentRequest() {
        final token = new CancellationToken();
        protocol.sendRequest(add, { a: 1, b: 2 }, token, _ -> {});
        token.cancel();
        Assert.equals(2, sent.length);
        final cancel:NotificationMessage = cast sent[1];
        Assert.equals("$/cancelRequest", cancel.method);
    }

}
