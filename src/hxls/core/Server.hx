package hxls.core;

import haxe.display.Protocol;
import hxls.backend.Backend;
import hxls.core.compiler.CompilerSession;
import hxls.core.features.CodeLensFeature;
import hxls.core.features.ColorProviderFeature;
import hxls.core.features.SemanticTokensFeature;
import hxls.core.features.DeterminePackageFeature;
import hxls.core.features.Diagnostics;
import hxls.core.features.FormattingFeature;
import hxls.core.features.HoverFeature;
import hxls.core.features.InlayHintFeature;
import hxls.core.features.Navigation;
import hxls.core.features.SelectionRangeFeature;
import hxls.core.features.SignatureHelpFeature;
import hxls.core.features.WorkspaceSymbolsFeature;
import hxls.core.features.MoveFilesFeature;
import hxls.core.features.codeAction.CodeActionFeature;
import hxls.core.features.documentSymbols.DocumentSymbolsFeature;
import hxls.core.features.foldingRange.FoldingRangeFeature;
import hxls.core.features.completion.CompletionFeature;
import hxls.core.util.Fields;
import hxls.core.workspace.Document;
import hxls.core.workspace.Documents;
import hxls.core.workspace.Uri;
import jsonrpc.CancellationToken;
import jsonrpc.Protocol;
import jsonrpc.Types;
import languageServerProtocol.Types;
import languageServerProtocol.protocol.Progress;
import languageServerProtocol.protocol.Protocol;

/** What the server tells of the compiler it runs, for a client that shows it. */
typedef ServerStatus = {
    /** `stopped`, `starting`, `cache` (ready, the cache is being built), `ready` or `failed`. */
    var state:String;

    /**
     * Why the server failed. With `ready`: what keeps the project from being
     * read (a library that is not installed), when the compiler runs but
     * answers nothing about it.
     */
    var ?message:String;

    /** The version of the compiler, once known. */
    var ?haxeVersion:String;

    /**
     * With `ready`: the first error the compiler gave about the code when it
     * could not read the project (`File.hx:12: characters 4-9 : ...`). It is
     * read again when a file is saved.
     */
    var ?cacheError:String;
}

/**
 * The language server: messages of the Language Server Protocol come in
 * through `handleMessage` and go out through `onMessage`, as structures.
 * It does not know what carries them (a pipe, a queue between two
 * threads, a direct call), nor what system it runs on: see `hxls.host` and
 * `hxls.backend`.
 *
 * Everything here runs on the thread of its loop.
 */
class Server {

    public static inline final NAME:String = 'Haxe Language Server';

    public static inline final VERSION:String = '0.1.0';

    /** Tells the client what the project is, as arguments of the compiler. The name is the one vshaxe sends. */
    public static inline final DidChangeDisplayArguments = new jsonrpc.Types.NotificationType<{arguments:Array<String>}>('haxe/didChangeDisplayArguments');

    /** Tells how to run the compiler. The name is the one vshaxe sends. */
    public static inline final DidChangeDisplayServerConfig = new jsonrpc.Types.NotificationType<Any>('haxe/didChangeDisplayServerConfig');

    /** Asks the package of a file. The name is the one vshaxe sends. */
    public static inline final DeterminePackage = new jsonrpc.Types.RequestType<{fsPath:String}, {pack:String}, NoData>('haxe/determinePackage');

    /** Asks the client for the libraries that can be named after `-lib`. The name is the one vshaxe answers. */
    public static inline final ListLibraries = new jsonrpc.Types.RequestType<NoData, Array<{name:String}>, NoData>('haxe/listLibraries');

    /** Asks the client to run one of its commands. The name is the one vshaxe handles. */
    public static inline final ExecuteClientCommand = new jsonrpc.Types.NotificationType<{command:String, arguments:Array<Any>}>('haxe/executeClientCommand');

    /** Asks for a check of the whole project. The name is the one vshaxe sends. */
    public static inline final RunGlobalDiagnostics = new jsonrpc.Types.NotificationType<NoData>('haxe/runGlobalDiagnostics');

    /** Sent to the client when a check of the whole project starts and when it is over. */
    public static inline final GlobalDiagnosticsNotification = new jsonrpc.Types.NotificationType<{running:Bool}>('haxe/globalDiagnostics');

    /** Sent to the client when the state of the compiler changes. */
    /** The client wants a `haxe/requestDone` for each request the compiler answers, or no longer. */
    public static inline final TraceRequests = new jsonrpc.Types.NotificationType<{on:Bool}>('haxe/traceRequests');

    /** A request the compiler answered, while the client traces them: the file is null and the line 0 when it is about none. */
    public static inline final RequestDoneNotification = new jsonrpc.Types.NotificationType<{label:String, ?file:String, line:Int, seconds:Float, failed:Bool}>('haxe/requestDone');

    public static inline final StatusNotification = new jsonrpc.Types.NotificationType<ServerStatus>('haxe/serverStatus');

    public final backend:Backend;

    public final loop:Loop;

    public final protocol:Protocol;

    public final config:Config = new Config();

    public final documents:Documents = new Documents();

    public final compiler:CompilerSession;

    public final diagnostics:Diagnostics;

    public final determinePackage:DeterminePackageFeature;

    public final navigation:Navigation;

    public final formatting:FormattingFeature;

    /** The features that need to know the client: made when it initializes the server. */
    public var completion(default, null):Null<CompletionFeature> = null;

    public var hover(default, null):Null<HoverFeature> = null;

    public var signatureHelp(default, null):Null<SignatureHelpFeature> = null;

    /** What the client can do beyond the protocol, as it told when it initialized the server. */
    public var experimental(default, null):Null<{?supportedCommands:Array<String>, ?forceCommandResolveSupport:Bool}> = null;

    /** Whether the client has a command of its own (to insert a snippet from a code action, for one). */
    public function hasClientCommandSupport(command:String):Bool {
        final commands = Fields.strings(experimental, 'supportedCommands');
        return commands != null && commands.contains(command);
    }

    /** The version of the compiler that runs, 0.0.0 before it told. */
    public function haxeVersion():hxls.core.helper.SemVer {
        return new hxls.core.helper.SemVer(compiler.major, compiler.minor, compiler.patch);
    }

    /** The package of the file the user is in, as the client last told. */
    public var latestActiveFilePackage:String = '';

    /** A message for the client. */
    public var onMessage:(message:Message) -> Void = _ -> {};

    /** The client asked the server to exit: 0 after a shutdown request, 1 otherwise. */
    public var onExit:(code:Int) -> Void = _ -> {};

    /** What the client told of itself when it initialized the server, or null before that. */
    public var clientCapabilities(default, null):Null<ClientCapabilities> = null;

    public var initialized(default, null):Bool = false;

    public var shutdownRequested(default, null):Bool = false;

    var progressId:Int = 0;

    /** The progress that is shown for the compiler, when there is one. */
    var compilerProgress:Null<String> = null;

    /** Whether the client was told to ask again for what the typed code tells, since the compiler is ready. */
    var typedRefreshed:Bool = false;

    public function new(backend:Backend, loop:Loop) {
        this.backend = backend;
        this.loop = loop;
        protocol = new Protocol(message -> onMessage(message));
        protocol.logError = message -> backend.log(message);
        loop.onError = error -> backend.log('Uncaught: ${error.message}\n${error.stack}');

        compiler = new CompilerSession(backend, loop, config);
        compiler.onLog = (text, level) -> log(text, level);
        compiler.onProblem = message -> showMessage(MessageType.Error, message);
        compiler.onProgress = title -> showCompilerProgress(title);
        compiler.onStateChange.push(onCompilerStateChange);
        // A project the compiler could not read is read again once a file is saved: the error may be fixed
        documents.onSave.push(document -> compiler.retryCache(document.path));

        protocol.onRequest(InitializeRequest.type, onInitialize);
        protocol.onNotification(InitializedNotification.type, _ -> {
            initialized = true;
            compiler.start();
        });
        protocol.onRequest(ShutdownRequest.type, (_, _, resolve, _) -> {
            shutdownRequested = true;
            compiler.stop();
            resolve(null);
        });
        protocol.onNotification(ExitNotification.type, _ -> {
            compiler.stop();
            onExit(shutdownRequested ? 0 : 1);
        });

        protocol.onNotification(DidOpenTextDocumentNotification.type, params -> documents.didOpen(params));
        protocol.onNotification(DidChangeTextDocumentNotification.type, params -> documents.didChange(params));
        protocol.onNotification(DidCloseTextDocumentNotification.type, params -> documents.didClose(params));
        protocol.onNotification(DidSaveTextDocumentNotification.type, params -> documents.didSave(params));
        protocol.onNotification(DidChangeWatchedFilesNotification.type, onDidChangeWatchedFiles);
        protocol.onNotification(RunGlobalDiagnostics, _ -> diagnostics.checkProject(0));
        protocol.onNotification(TraceRequests, params -> {
            compiler.onRequestDone = params != null && params.on ? (label, path, line, seconds, failed) -> {
                final told:{label:String, ?file:String, line:Int, seconds:Float, failed:Bool} = { label: label, line: line, seconds: seconds, failed: failed };
                if (path != null) told.file = path;
                protocol.sendNotification(RequestDoneNotification, told);
            } : null;
        });
        protocol.onNotification(DidChangeConfigurationNotification.type, params -> {
            final hintsBefore = haxe.Json.stringify(config.user?.inlayHints);
            config.readSettings(params.settings);
            diagnostics.refreshAll();
            // Which hints are wanted changed: those the client shows are the ones of before
            if (haxe.Json.stringify(config.user?.inlayHints) != hintsBefore
                && Fields.path(clientCapabilities, ['workspace', 'inlayHint', 'refreshSupport']) == true) {
                protocol.sendRequest(languageServerProtocol.protocol.InlayHints.InlayHintRefreshRequest.type, null, _ -> {}, _ -> {});
            }
        });
        protocol.onNotification(DidChangeDisplayArguments, params -> {
            final arguments = Fields.strings(params, 'arguments');
            if (arguments == null) return;
            final before = config.displayArguments;
            if (before != null && before.join('\n') == arguments.join('\n')) return;
            config.displayArguments = arguments;
            if (initialized) compiler.restart('the arguments of the project changed');
        });
        protocol.onNotification(DidChangeDisplayServerConfig, params -> {
            if (config.readDisplayServer(params) && initialized) compiler.restart('the way to run the compiler changed');
        });

        documents.onClose.push(document -> {
            // What the compiler knows goes back to the file
            final path = document.path;
            if (path != null && document.languageId == 'haxe') compiler.forget(path);
        });

        diagnostics = new Diagnostics(this);
        determinePackage = new DeterminePackageFeature(this);
        navigation = new Navigation(this);
        formatting = new FormattingFeature(this);
        new DocumentSymbolsFeature(this);
        new WorkspaceSymbolsFeature(this);
        new MoveFilesFeature(this);
        new SelectionRangeFeature(this);
    }

    /**
     * Calls a method of the compiler for a request of the client. When
     * the params give the text of an open document, the compiler is first
     * made to forget what it typed of an older text of that file.
     */
    public function callHaxe<P, R>(method:HaxeRequestMethod<P, Response<R>>, params:Null<P>, ?token:CancellationToken, resolve:(result:R) -> Void,
            reject:(error:CompilerError) -> Void, priority:Priority = Normal):Void {
        final options:RequestOptions = { priority: priority };
        if (token != null) options.token = token;
        final path = Fields.string(params, 'file');
        if (path != null && Fields.get(params, 'contents') != null) {
            final document = documents.getByPath(path);
            if (document != null) options.file = { path: path, revision: document.revision };
        }
        compiler.call(method, params, options, resolve, reject);
    }

    /** A message of the client. Has to be called on the thread of the loop. */
    public function handleMessage(message:Message):Void {
        final method:Null<String> = Reflect.field(message, 'method');
        final isRequest = method != null && Reflect.field(message, 'id') != null;
        // Before it is initialized, a server answers nothing but the request that does it
        if (clientCapabilities == null && isRequest && method != InitializeRequest.type) {
            final request:RequestMessage = cast message;
            onMessage(({
                jsonrpc: '2.0',
                id: request.id,
                error: { code: ErrorCodes.ServerNotInitialized, message: 'The server is not initialized' }
            } : ResponseMessage));
            return;
        }
        protocol.handleMessage(message);
    }

    function onInitialize(params:InitializeParams, token:CancellationToken, resolve:InitializeResult->Void, reject:jsonrpc.ResponseError<InitializeError>->Void):Void {
        clientCapabilities = params.capabilities;
        final folders = Fields.array(params, 'workspaceFolders');
        final rootUri = Fields.string(params, 'rootUri');
        final rootPath = Fields.string(params, 'rootPath');
        if (folders != null && folders.length > 0) {
            final uri = Fields.string(folders[0], 'uri');
            if (uri != null) config.workspacePath = Uri.toPath(uri);
        }
        if (config.workspacePath == null && rootUri != null) config.workspacePath = Uri.toPath(rootUri);
        if (config.workspacePath == null && rootPath != null) config.workspacePath = rootPath;
        config.readInitOptions(Fields.get(params, 'initializationOptions'));
        experimental = cast Fields.path(params, ['initializationOptions', 'experimentalClientCapabilities']);
        final completion = this.completion = new CompletionFeature(this);
        final hover = this.hover = new HoverFeature(this);
        signatureHelp = new SignatureHelpFeature(this);
        // Haxe files and hxml files each have their own
        final hxmlCompletion = new hxls.core.features.hxml.CompletionFeature(this);
        final hxmlHover = new hxls.core.features.hxml.HoverFeature(this);
        protocol.onRequest(CompletionRequest.type, (params, token, resolve, reject) -> {
            if (documents.getHaxe(params.textDocument.uri) != null) completion.onCompletion(params, token, resolve, reject);
            else if (documents.getHxml(params.textDocument.uri) != null) hxmlCompletion.onCompletion(params, token, resolve, reject);
            else reject.noFittingDocument(params.textDocument.uri);
        });
        protocol.onRequest(CompletionResolveRequest.type, (item, token, resolve, reject) -> {
            // Only the items of the Haxe completion carry what to resolve them with
            if (item.data != null) completion.onCompletionResolve(item, token, resolve, reject);
            else resolve(item);
        });
        protocol.onRequest(HoverRequest.type, (params, token, resolve, reject) -> {
            if (documents.getHxml(params.textDocument.uri) != null) hxmlHover.onHover(params, token, resolve, reject);
            else hover.onHover(params, token, resolve, reject);
        });
        new FoldingRangeFeature(this);
        new CodeActionFeature(this);
        new CodeLensFeature(this);
        new InlayHintFeature(this);
        new ColorProviderFeature(this);
        new SemanticTokensFeature(this);
        resolve({
            capabilities: capabilities(),
            serverInfo: { name: NAME, version: VERSION }
        });
    }

    /** What the server tells the client it can do. */
    function capabilities():ServerCapabilities {
        return {
            textDocumentSync: {
                openClose: true,
                change: TextDocumentSyncKind.Incremental,
                save: { includeText: false }
            },
            completionProvider: {
                triggerCharacters: ['.', '@', ':', ' ', '>', "$", '-', '/', '\\', '='],
                resolveProvider: true
            },
            signatureHelpProvider: {
                triggerCharacters: ['(', ',']
            },
            hoverProvider: true,
            definitionProvider: true,
            typeDefinitionProvider: true,
            implementationProvider: true,
            referencesProvider: true,
            renameProvider: { prepareProvider: true },
            documentSymbolProvider: true,
            workspaceSymbolProvider: true,
            foldingRangeProvider: true,
            selectionRangeProvider: true,
            documentFormattingProvider: true,
            documentRangeFormattingProvider: true,
            codeActionProvider: {
                codeActionKinds: [
                    CodeActionKind.QuickFix,
                    CodeActionKind.SourceOrganizeImports,
                    CodeActionFeature.SourceSortImports,
                    CodeActionKind.RefactorExtract,
                    CodeActionKind.RefactorRewrite,
                    CodeActionFeature.SourceFixAll
                ],
                resolveProvider: true
            },
            codeLensProvider: { resolveProvider: false },
            inlayHintProvider: true,
            semanticTokensProvider: {
                legend: { tokenTypes: SemanticTokensFeature.TYPES, tokenModifiers: SemanticTokensFeature.MODIFIERS },
                full: true,
                range: true
            },
            colorProvider: true,
            workspace: {
                fileOperations: {
                    // A Haxe file that moves keeps its package and the imports that name it right
                    willRename: { filters: [{ pattern: { glob: '**/*.hx', matches: languageServerProtocol.protocol.FileOperations.FileOperationPatternKind.file } }] }
                }
            }
        };
    }

    function callFileMethod(method:String, path:String):Void {
        if (!compiler.isReady() || !compiler.supports(method)) return;
        compiler.call(new HaxeRequestMethod<Any, Response<Any>>(method), { file: path }, _ -> {}, error -> {
            if (!error.cancelled) log('$method failed: ${error.message}');
        });
    }

    function onDidChangeWatchedFiles(params:DidChangeWatchedFilesParams):Void {
        for (change in params.changes) {
            final path = Uri.toPath(change.uri.toString());
            if (path == null || !Uri.hasExtension(change.uri.toString(), 'hx')) continue;
            if (change.type == FileChangeType.Created) callFileMethod('server/moduleCreated', path);
            else callFileMethod('server/invalidate', path);
        }
    }

    /** The defines a compiler of Haxe 5 tells it knows: what the completion of hxml files proposes instead of its own list. */
    function readDefines():Void {
        hxls.core.features.hxml.data.Defines.setDefines(null);
        if (compiler.major < 5 || !compiler.supports('display/defines')) return;
        compiler.call(new HaxeRequestMethod<Any, Response<Array<haxe.display.Display.Define>>>('display/defines'), { compiler: true, user: true },
            defines -> hxls.core.features.hxml.data.Defines.setDefines(defines), error -> {
                if (!error.cancelled) log('The defines of the compiler could not be read: ${error.message}');
            });
    }

    var definesReadFor:Int = -1;

    function onCompilerStateChange():Void {
        if (compiler.state == Ready && !compiler.cacheBuilt || compiler.state == Ready && definesReadFor == -1) {
            definesReadFor = 0;
            readDefines();
        }
        if (compiler.state != Ready) definesReadFor = -1;
        // What is told from the typed code could not be before: the client asks again
        if (compiler.state == Ready && compiler.cacheBuilt && !typedRefreshed) {
            typedRefreshed = true;
            if (Fields.path(clientCapabilities, ['workspace', 'semanticTokens', 'refreshSupport']) == true) {
                protocol.sendRequest(languageServerProtocol.protocol.SemanticTokens.SemanticTokensRefreshRequest.type, null, _ -> {}, _ -> {});
            }
            if (Fields.path(clientCapabilities, ['workspace', 'inlayHint', 'refreshSupport']) == true) {
                protocol.sendRequest(languageServerProtocol.protocol.InlayHints.InlayHintRefreshRequest.type, null, _ -> {}, _ -> {});
            }
        }
        if (compiler.state != Ready) typedRefreshed = false;
        final status:ServerStatus = switch compiler.state {
            case Stopped: { state: 'stopped' };
            case Starting: { state: 'starting' };
            case Ready: compiler.cacheBuilt && compiler.cacheProblem != null
                ? { state: 'ready', message: compiler.cacheProblem }
                : { state: compiler.cacheBuilt ? 'ready' : 'cache' };
            case Failed(message): { state: 'failed', message: message };
        }
        if (compiler.state == Ready && compiler.cacheBuilt && compiler.cacheError != null) status.cacheError = compiler.cacheError;
        if (compiler.versionText != '') status.haxeVersion = compiler.versionText;
        protocol.sendNotification(StatusNotification, status);
    }

    function showCompilerProgress(title:Null<String>):Void {
        final shown = compilerProgress;
        if (shown != null) {
            compilerProgress = null;
            protocol.sendProgress(WorkDoneProgress.type, shown, ({ kind: End } : WorkDoneProgressEnd));
        }
        if (title == null) return;
        if (Fields.path(clientCapabilities, ['window', 'workDoneProgress']) != true) return;
        final token = 'haxe-' + (progressId++);
        compilerProgress = token;
        protocol.sendRequest(WorkDoneProgressCreateRequest.type, { token: token }, _ -> {}, _ -> {});
        protocol.sendProgress(WorkDoneProgress.type, token, ({ kind: Begin, title: 'Haxe: $title...' } : WorkDoneProgressBegin));
    }

    /** A line for the log of the client, with its level (`MessageType`: 1 an error, 2 a warning, 3 an information, 4 a plain line). */
    public function log(text:String, level:Int = 4):Void {
        if (clientCapabilities == null) {
            backend.log(text);
            return;
        }
        protocol.sendNotification(LogMessageNotification.type, { type: (cast level : MessageType), message: text });
    }

    /** Something the client shows to the user. */
    public function showMessage(type:MessageType, message:String):Void {
        protocol.sendNotification(ShowMessageNotification.type, { type: type, message: message });
    }

}
