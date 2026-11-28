package hxls.core.features;

import haxe.display.Display;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;

class DeterminePackageFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(Server.DeterminePackage, onDeterminePackage);
    }

    public function onDeterminePackage(params:{fsPath:String}, token:Null<CancellationToken>, resolve:{pack:String}->Void, reject:ResponseError<NoData>->Void) {
        handleJsonRpc(new FsPath(params.fsPath), token, resolve, reject);
    }

    function handleJsonRpc(path:FsPath, token:Null<CancellationToken>, resolve:{pack:String}->Void, reject:ResponseError<NoData>->Void) {
        server.callHaxe(DisplayMethods.DeterminePackage, {file: path}, token, function(result) {
            if (result == null) {
                reject(ResponseError.internalError("unable to determine package of module"));
                return null;
            }
            resolve({pack: result.join(".")});
            return null;
        }, reject.handler());
    }

}
