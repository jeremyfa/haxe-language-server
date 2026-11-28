package hxls.core.features.codeAction.diagnostics;

import hxls.core.util.Future;
import jsonrpc.CancellationToken;
import languageServerProtocol.Types.DefinitionLink;
import tokentree.TokenTree;

class ChangeFinalToVarAction {
    public static function createChangeFinalToVarAction(server:Server, action:CodeAction, params:CodeActionParams,
            diagnostic:Diagnostic):Null<Future<CodeAction>> {
        if ((params.context.only != null) && (!params.context.only.contains(QuickFix))) {
            return null;
        }
        final document = server.documents.getHaxe(params.textDocument.uri);
        if (document == null || diagnostic.range == null)
            return null;
        var tokenSource = new CancellationTokenSource();

        final varToken = document.tokens?.getTokenAtOffset(document.offsetAt(diagnostic.range.start));
        if (varToken == null)
            return null;
        final gotoFuture = new Future(function(resolve:(definitions:Array<DefinitionLink>) -> Void, reject) {
            server.navigation.onGotoDefinition({
                textDocument: params.textDocument,
                position: document.positionAt(varToken.pos.min, Utf8)
            }, tokenSource.token, array -> {
                resolve(array);
            }, error -> reject(error));
        });

        final actionFuture = Future.all([gotoFuture]).then(results -> {
            final definitions:Array<DefinitionLink> = results[0];
            final definition = definitions[0] ?? return action;
            final definitionDoc = server.documents.getHaxe(definition.targetUri);
            if (definitionDoc == null)
                return action;
            final varDefinitionToken = definitionDoc.tokens?.getTokenAtOffset(definitionDoc.offsetAt(definition.targetSelectionRange.start));
            final kwdFinal = getFinalKwd(varDefinitionToken) ?? return action;
            final range = document.rangeAt(kwdFinal.pos.min, kwdFinal.pos.max, Utf8);
            action.edit = WorkspaceEditHelper.create(definitionDoc, [{range: range, newText: "var"}]);
            return action;
        });
        return actionFuture;
    }

    static function getFinalKwd(token:Null<TokenTree>) {
        final kwdFinal = token?.parent;
        if (kwdFinal == null)
            return null;
        if (!kwdFinal.tok.match(Kwd(KwdFinal)))
            return null;
        return kwdFinal;
    }
}
