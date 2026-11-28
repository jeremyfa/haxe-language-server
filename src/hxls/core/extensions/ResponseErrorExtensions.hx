package hxls.core.extensions;

import hxls.core.compiler.CompilerSession.CompilerError;
import jsonrpc.ResponseError;
import jsonrpc.Types.ErrorCodes;
import jsonrpc.Types.NoData;

/** What rejects a request of the client with what the compiler complained of. */
function handler(reject:ResponseError<NoData>->Void):(error:CompilerError) -> Void {
    return error -> reject(error.cancelled ? new ResponseError(ErrorCodes.RequestCancelled, error.message) : ResponseError.internalError(error.message));
}

function noTokens(reject:ResponseError<NoData>->Void) {
    reject(ResponseError.internalError("Unable to build token tree"));
}

function noFittingDocument(reject:ResponseError<NoData>->Void, uri:DocumentUri) {
    reject(ResponseError.internalError('Unable to find document for URI $uri, or feature is not supported for this file type / scheme'));
}
