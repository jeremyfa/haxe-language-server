package hxls.core.features.codeAction;

import hxls.core.features.codeAction.CodeActionFeature.CodeActionContributor;
import hxls.core.features.codeAction.TextRefactors.TextReplace;
import hxls.core.helper.WorkspaceEditHelper;
import hxls.core.workspace.Uri;
import languageServerProtocol.Types.CodeAction;

/**
 * The refactorings of `TextRefactors` as actions on the code: on the name
 * of a type, « Move to its own file » and, for a class, « Extract
 * interface »; on statements selected in a function, « Extract method ».
 */
class TextRefactorsFeature implements CodeActionContributor {

    final server:Server;

    public function new(server:Server) {
        this.server = server;
    }

    public function createCodeActions(params:CodeActionParams):Array<CodeAction> {
        final only = params.context.only;
        final wantsExtract = only == null || only.contains(RefactorExtract);
        final wantsRewrite = only == null || only.contains(RefactorRewrite);
        if (!wantsExtract && !wantsRewrite) return [];
        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri) ?? return [];
        final path = doc.path ?? return [];
        final text = doc.text;
        final result:Array<CodeAction> = [];
        final start = doc.offsetAt(params.range.start);
        final end = doc.offsetAt(params.range.end);
        final edit = (change:TextReplace) -> WorkspaceEditHelper.replaceText({ start: doc.positionAt(change.start), end: doc.positionAt(change.end) }, change.text);
        final folder = haxe.io.Path.directory(path);
        if (start == end) {
            final type = TextRefactors.typeNamedAt(text, start);
            if (type == null) return result;
            if (wantsRewrite) {
                final moved = TextRefactors.moveToOwnFile(text, haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(path)), type);
                if (moved != null) {
                    final target = new DocumentUri(Uri.fromPath(folder + '/' + type.name + '.hx'));
                    result.push({
                        title: 'Move ${type.name} to its own file',
                        kind: RefactorRewrite,
                        edit: { documentChanges: [
                            WorkspaceEditHelper.createNewFile(target, false, false),
                            WorkspaceEditHelper.textDocumentEdit(target, [WorkspaceEditHelper.insertText({ line: 0, character: 0 }, moved.fileText)]),
                            WorkspaceEditHelper.textDocumentEdit(uri, [edit(moved.remove)])
                        ] }
                    });
                }
            }
            if (wantsExtract && type.kind == 'class') {
                final name = 'I' + type.name;
                final extracted = TextRefactors.extractInterface(text, type, name);
                if (extracted != null) {
                    final target = new DocumentUri(Uri.fromPath(folder + '/' + name + '.hx'));
                    result.push({
                        title: 'Extract interface $name',
                        kind: RefactorExtract,
                        edit: { documentChanges: [
                            WorkspaceEditHelper.createNewFile(target, false, false),
                            WorkspaceEditHelper.textDocumentEdit(target, [WorkspaceEditHelper.insertText({ line: 0, character: 0 }, extracted.fileText)]),
                            WorkspaceEditHelper.textDocumentEdit(uri, [edit(extracted.implement)])
                        ] }
                    });
                }
            }
            return result;
        }
        if (wantsExtract) {
            final name = TextRefactors.freeName(text, 'extracted');
            final extracted = TextRefactors.extractMethod(text, start, end, name);
            if (extracted != null) {
                result.push({
                    title: 'Extract method',
                    kind: RefactorExtract,
                    edit: { documentChanges: [WorkspaceEditHelper.textDocumentEdit(uri, [edit(extracted.call), edit(extracted.method)])] }
                });
            }
        }
        return result;
    }

}
