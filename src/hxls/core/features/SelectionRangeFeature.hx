package hxls.core.features;

import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.SelectionRange;
import languageServerProtocol.protocol.SelectionRange;

/**
 * What a selection grows to: from the token at a position to each piece
 * of code around it, as the tree of tokens of the document tells.
 */
class SelectionRangeFeature {

    final server:Server;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(SelectionRangeRequest.type, onSelectionRange);
    }

    function onSelectionRange(params:SelectionRangeParams, token:CancellationToken, resolve:Null<Array<SelectionRange>>->Void,
            reject:ResponseError<NoData>->Void):Void {
        final doc = server.documents.getHaxe(params.textDocument.uri);
        if (doc == null) {
            reject.noFittingDocument(params.textDocument.uri);
            return;
        }
        final tokens = doc.tokens;
        if (tokens == null) {
            reject.noTokens();
            return;
        }
        final whole:Range = { start: { line: 0, character: 0 }, end: doc.positionAt(doc.text.length) };
        final result:Array<SelectionRange> = [];
        for (position in params.positions) {
            // From the outside in: the whole document, then each tree the position is in
            final ranges:Array<Range> = [whole];
            var node = tokens.getTokenAtOffset(doc.offsetAt(position));
            final chain:Array<Range> = [];
            var first = true;
            while (node != null && node.pos != null) {
                if (first) {
                    chain.push(doc.rangeOf(tokens.getPos(node)));
                    first = false;
                }
                chain.push(doc.rangeOf(tokens.getTreePos(node)));
                node = node.parent;
            }
            chain.reverse();
            for (range in chain) {
                final last = ranges[ranges.length - 1];
                // Each one strictly inside the one before
                if (last.contains(range) && !(last.start.isEqual(range.start) && last.end.isEqual(range.end))) ranges.push(range);
            }
            var selection:Null<SelectionRange> = null;
            for (range in ranges) {
                final next:SelectionRange = { range: range };
                if (selection != null) next.parent = selection;
                selection = next;
            }
            if (selection != null) result.push(selection);
        }
        resolve(result);
    }

}
