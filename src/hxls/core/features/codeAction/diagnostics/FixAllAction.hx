package hxls.core.features.codeAction.diagnostics;

import languageServerProtocol.Types.CodeAction;

class FixAllAction {
    public static function createFixAllAction(server:Server, params:CodeActionParams, existingActions:Array<CodeAction>):Array<CodeAction> {
        if ((params.context.only != null) && (!params.context.only.contains(SourceFixAll))) {
            return [];
        }
        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            return [];
        }

        final action:CodeAction = {
            title: hxls.core.features.Diagnostics.FixAllTitle,
            kind: SourceFixAll,
            command: {
                title: hxls.core.features.Diagnostics.FixAllTitle,
                command: "haxe.fixAll"
            },
            isPreferred: true
        }

        return [action];
    }
}
