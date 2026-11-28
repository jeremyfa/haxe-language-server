package hxls.core.features.codeAction.diagnostics;


import hxls.core.helper.DocHelper;

class UnusedImportActions {
    public static function createUnusedImportActions(server:Server, params:CodeActionParams, diagnostic:Diagnostic):Array<CodeAction> {
        if ((params.context.only != null) && (!params.context.only.contains(QuickFix))) {
            return [];
        }
        final doc = server.documents.getHaxe(params.textDocument.uri);
        if (doc == null || diagnostic.range == null) {
            return [];
        }
        return [
            {
                title: hxls.core.features.Diagnostics.RemoveUnusedImportUsingTitle,
                kind: QuickFix,
                edit: WorkspaceEditHelper.create(server, params, [
                    {
                        range: DocHelper.untrimRange(doc, diagnostic.range.sure()),
                        newText: ""
                    }
                ]),
                diagnostics: [diagnostic],
                isPreferred: true
            }
        ];
    }
}
