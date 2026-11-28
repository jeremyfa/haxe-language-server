package hxls.core.features.documentSymbols;

import haxe.extern.EitherType;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.DocumentSymbol;
import languageServerProtocol.Types.SymbolInformation;

class DocumentSymbolsFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(DocumentSymbolRequest.type, onDocumentSymbols);
    }

    function onDocumentSymbols(params:DocumentSymbolParams, token:CancellationToken, resolve:Null<Array<EitherType<SymbolInformation, DocumentSymbol>>>->Void,
            reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            return reject.noFittingDocument(uri);
        }
        if (doc.tokens == null) {
            return reject.noTokens();
        }
        final symbols = new DocumentSymbolsResolver(doc).resolve();
        resolve(symbols);
    }
}
