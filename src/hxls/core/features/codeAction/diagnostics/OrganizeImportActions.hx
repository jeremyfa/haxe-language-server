package hxls.core.features.codeAction.diagnostics;

import hxls.core.display.Diagnostic.DiagnosticKind;
import hxls.core.features.codeAction.CodeActionFeature;
import hxls.core.features.codeAction.OrganizeImportsFeature;
import hxls.core.helper.DocHelper;
import languageServerProtocol.Types.CodeAction;

class OrganizeImportActions {
    public static function createOrganizeImportActions(server:Server, params:CodeActionParams, existingActions:Array<CodeAction>):Array<CodeAction> {
        var shouldQuickFix:Bool = true;
        var shouldOrganize:Bool = true;
        var shouldSort:Bool = true;

        if (params.context.only != null) {
            shouldQuickFix = params.context.only.contains(QuickFix);
            shouldOrganize = params.context.only.contains(SourceOrganizeImports);
            shouldSort = params.context.only.contains(CodeActionFeature.SourceSortImports);
        }
        if (!shouldQuickFix && !shouldOrganize && !shouldSort) {
            return [];
        }

        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            return [];
        }
        final map = server.diagnostics.getArgumentsMap(uri);
        final removeUnusedFixes = [
            for (item in map) {
                if ((item.kind : Int) == (cast DiagnosticKind.DKUnusedImport : Int)) {
                    WorkspaceEditHelper.removeText(DocHelper.untrimRange(doc, item.diagnostic.range));
                }
            }
        ];

        final sortFixes = OrganizeImportsFeature.organizeImports(doc, server, []);

        final unusedRanges:Array<Range> = removeUnusedFixes.map(edit -> edit.range);
        final organizeFixes = removeUnusedFixes.concat(OrganizeImportsFeature.organizeImports(doc, server, unusedRanges));

        @:nullSafety(Off) // ?
        final diagnostics = existingActions.filter(action -> action.title == hxls.core.features.Diagnostics.RemoveUnusedImportUsingTitle)
            .map(action -> action.diagnostics)
            .flatten()
            .array();

        final actions:Array<CodeAction> = [];

        if (shouldOrganize) {
            actions.push({
                title: hxls.core.features.Diagnostics.OrganizeImportsUsingsTitle,
                kind: SourceOrganizeImports,
                edit: WorkspaceEditHelper.create(server, params, organizeFixes),
                diagnostics: diagnostics
            });
        }
        if (shouldSort) {
            actions.push({
                title: hxls.core.features.Diagnostics.SortImportsUsingsTitle,
                kind: CodeActionFeature.SourceSortImports,
                edit: WorkspaceEditHelper.create(server, params, sortFixes)
            });
        }

        if (shouldQuickFix && diagnostics.length > 0 && removeUnusedFixes.length > 1) {
            actions.push({
                title: hxls.core.features.Diagnostics.RemoveAllUnusedImportsUsingsTitle,
                kind: QuickFix,
                edit: WorkspaceEditHelper.create(server, params, removeUnusedFixes),
                diagnostics: diagnostics
            });
        }

        return actions;
    }
}
