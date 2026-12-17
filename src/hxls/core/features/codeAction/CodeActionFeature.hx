package hxls.core.features.codeAction;

import hxls.core.features.codeAction.diagnostics.AddTypeHintActions;
import hxls.core.features.codeAction.diagnostics.ChangeFinalToVarAction;
import hxls.core.features.codeAction.diagnostics.MissingArgumentsAction;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.CodeAction;
import languageServerProtocol.Types.Diagnostic;

interface CodeActionContributor {
    function createCodeActions(params:CodeActionParams):Array<CodeAction>;
}

/** What an action still has to work out when it is chosen. Kept in the data of the action, which goes to the client and back. */
enum abstract CodeActionResolveType(String) {
    final MissingArg = "missingArg";
    final ChangeFinalToVar = "changeFinalToVar";
    final AddTypeHint = "addTypeHint";
}

typedef CodeActionResolveData = {
    ?type:CodeActionResolveType,
    params:CodeActionParams,
    ?diagnostic:Diagnostic
}

class CodeActionFeature {
    public static inline final SourceSortImports = "source.sortImports";
    public static inline final SourceFixAll = "source.fixAll";

    final server:Server;
    final contributors:Array<CodeActionContributor> = [];
    final hasCommandResolveSupport:Bool;

    public function new(server:Server) {
        this.server = server;
        hasCommandResolveSupport = server.clientCapabilities.textDocument?.codeAction?.resolveSupport?.properties?.contains("command") ?? false;
        if (!hasCommandResolveSupport) {
            hasCommandResolveSupport = server.experimental?.forceCommandResolveSupport ?? false;
        }
        server.protocol.onRequest(CodeActionRequest.type, onCodeAction);
        server.protocol.onRequest(CodeActionResolveRequest.type, onCodeActionResolve);

        registerContributor(new ExtractVarFeature(server));
        registerContributor(new ExtractConstantFeature(server));
        registerContributor(new TextRefactorsFeature(server));
        registerContributor(new DiagnosticsCodeActionFeature(server));
    }

    public function registerContributor(contributor:CodeActionContributor) {
        contributors.push(contributor);
    }

    function onCodeAction(params:CodeActionParams, token:CancellationToken, resolve:Array<CodeAction>->Void, reject:ResponseError<NoData>->Void) {
        var codeActions = [];
        for (contributor in contributors) {
            codeActions = codeActions.concat(contributor.createCodeActions(params));
        }
        resolve(codeActions);
    }

    function onCodeActionResolve(action:CodeAction, token:CancellationToken, resolve:CodeAction->Void, reject:ResponseError<NoData>->Void) {
        final data:Null<CodeActionResolveData> = action.data;
        final type = data?.type;
        final params = data?.params;
        final diagnostic = data?.diagnostic;
        if (type == null || params == null) {
            resolve(action);
            return;
        }
        switch (type) {
            case MissingArg, ChangeFinalToVar:
                // async actions from diagnostic errors
                if (diagnostic == null) {
                    resolve(action);
                    return;
                }
            case AddTypeHint:
        }
        switch (type) {
            case MissingArg, ChangeFinalToVar, AddTypeHint:
                final promise = switch type {
                    case MissingArg:
                        MissingArgumentsAction.createMissingArgumentsAction(server, action, params, diagnostic);
                    case ChangeFinalToVar:
                        ChangeFinalToVarAction.createChangeFinalToVarAction(server, action, params, diagnostic);
                    case AddTypeHint:
                        AddTypeHintActions.createAddTypeHintAction(server, action, params);
                }
                if (promise == null) {
                    reject(ResponseError.internalError("failed to resolve missing arguments action"));
                    return;
                }
                promise.then(action -> {
                    resolve(action);
                    final command = action.command;
                    if (command == null || hasCommandResolveSupport)
                        return;
                    server.protocol.sendNotification(Server.ExecuteClientCommand, {
                        command: command.command,
                        arguments: command.arguments ?? []
                    });
                }).catchError((e) -> reject(e));
        }
    }
}
