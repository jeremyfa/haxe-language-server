package hxls.core.features.codeAction;

import hxls.core.display.Diagnostic.DiagnosticKind;
import hxls.core.features.codeAction.CodeActionFeature;
import hxls.core.features.codeAction.diagnostics.AddTypeHintActions;
import hxls.core.features.codeAction.diagnostics.CompilerErrorActions;
import hxls.core.features.codeAction.diagnostics.FixAllAction;
import hxls.core.features.codeAction.diagnostics.MissingFieldsActions;
import hxls.core.features.codeAction.diagnostics.OrganizeImportActions;
import hxls.core.features.codeAction.diagnostics.ParserErrorActions;
import hxls.core.features.codeAction.diagnostics.ReplaceableCodeActions;
import hxls.core.features.codeAction.diagnostics.UnresolvedIdentifierActions;
import hxls.core.features.codeAction.diagnostics.UnusedImportActions;
import hxls.core.features.codeAction.diagnostics.UpdateSyntaxActions;
import languageServerProtocol.Types.CodeAction;

using Lambda;
using tokentree.TokenTreeAccessHelper;
using tokentree.utils.TokenTreeCheckUtils;

private enum FieldInsertionMode {
    IntoClass(rangeClass:Range, rangeEnd:Range);
}

class DiagnosticsCodeActionFeature implements CodeActionContributor {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
    }

    public function createCodeActions<T>(params:CodeActionParams) {
        if (!params.textDocument.uri.isFile()) {
            return [];
        }
        var actions:Array<CodeAction> = [];
        for (diagnostic in params.context.diagnostics) {
            final kind = diagnostic.data?.kind;
            if (kind == null || !(kind is Int)) { // our codes are int, so we don't handle other stuff
                continue;
            }
            final code:DiagnosticKind<T> = (cast kind);
            actions = actions.concat(switch code {
                case DKUnusedImport: UnusedImportActions.createUnusedImportActions(server, params, diagnostic);
                case DKUnresolvedIdentifier: UnresolvedIdentifierActions.createUnresolvedIdentifierActions(server, params, diagnostic);
                case DKCompilerError: CompilerErrorActions.createCompilerErrorActions(server, params, diagnostic);
                case ReplaceableCode: ReplaceableCodeActions.createReplaceableCodeActions(server, params, diagnostic);
                case DKParserError: ParserErrorActions.createParserErrorActions(server, params, diagnostic);
                case MissingFields: MissingFieldsActions.createMissingFieldsActions(server, params, diagnostic);
                case _: [];
            });
        }
        actions = OrganizeImportActions.createOrganizeImportActions(server, params, actions).concat(actions);
        actions = UpdateSyntaxActions.createUpdateSyntaxActions(server, params, actions).concat(actions);
        actions = AddTypeHintActions.createAddTypeHintActions(server, params, actions).concat(actions);
        actions = FixAllAction.createFixAllAction(server, params, actions).concat(actions);
        actions = actions.filterDuplicates((a, b) -> a.title == b.title);
        return actions;
    }
}
