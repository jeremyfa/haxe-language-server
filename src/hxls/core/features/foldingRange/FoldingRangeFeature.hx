package hxls.core.features.foldingRange;

import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.FoldingRange;
import languageServerProtocol.protocol.FoldingRange;

class FoldingRangeFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(FoldingRangeRequest.type, onFoldingRange);
    }

    function onFoldingRange(params:FoldingRangeParams, token:CancellationToken, resolve:Array<FoldingRange>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            return reject.noFittingDocument(uri);
        }
        if (doc.tokens == null) {
            return reject.noTokens();
        }
        final ranges = new FoldingRangeResolver(doc, server.clientCapabilities.textDocument).resolve();
        resolve(ranges);
    }
}
