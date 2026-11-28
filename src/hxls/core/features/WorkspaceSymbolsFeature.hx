package hxls.core.features;

import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.SymbolInformation;
import languageServerProtocol.Types.SymbolKind;

private enum abstract ModuleSymbolKind(Int) {
    final Class = 1;
    final Interface;
    final Enum;
    final TypeAlias;
    final Abstract;
    final Field;
    final Property;
    final Method;
    final Constructor;
    final Function;
    final Variable;
    final Struct;
    final EnumAbstract;
    final Operator;
    final EnumMember;
    final Constant;
    final Module;
}

private typedef ModuleSymbolEntry = {
    final name:String;
    final kind:ModuleSymbolKind;
    final range:Range;
    final ?containerName:String;
    final ?isDeprecated:Bool;
}

private typedef SymbolReply = {
    final file:FsPath;
    final symbols:Array<ModuleSymbolEntry>;
}

class WorkspaceSymbolsFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
        server.protocol.onRequest(WorkspaceSymbolRequest.type, onWorkspaceSymbols);
    }

    /** The symbols the compiler found, as the protocol tells them. */
    function convert(data:Array<SymbolReply>):Array<SymbolInformation> {
        final result:Array<SymbolInformation> = [];
        for (file in data) {
            if (file == null || file.file == null || file.symbols == null) continue;
            final uri = file.file.toUri();
            final open = server.documents.getByPath(file.file.toString());
            for (symbol in file.symbols) {
                if (symbol.range == null) continue;
                final information = moduleSymbolEntryToSymbolInformation(symbol, uri);
                if (open != null) information.location.range = open.fromCompilerRange(symbol.range);
                result.push(information);
            }
        }
        return result;
    }

    function onWorkspaceSymbols(params:WorkspaceSymbolParams, token:CancellationToken, resolve:Array<SymbolInformation>->Void,
            reject:ResponseError<NoData>->Void) {
        final compiler = server.compiler;
        if (compiler.supports('display/workspaceSymbols')) {
            server.callHaxe(new haxe.display.Protocol.HaxeRequestMethod<Any, haxe.display.Protocol.Response<Array<SymbolReply>>>('display/workspaceSymbols'),
                { filter: params.query }, token, data -> resolve(convert(data != null ? data : [])), reject.handler());
            return;
        }
        // A compiler that only knows the arguments of before the display protocol
        final args = compiler.displayArguments().concat(['--display', '?@0@workspace-symbols@' + params.query]);
        compiler.run('@workspace-symbols', args, { token: token }, text -> {
            var data:Array<SymbolReply> = [];
            try {
                if (text != '') data = haxe.Json.parse(text);
            }
            catch (e:haxe.Exception) {
                reject(ResponseError.internalError('The symbols the compiler told could not be read: ${e.message}'));
                return;
            }
            resolve(convert(data));
        }, reject.handler());
    }

    function moduleSymbolEntryToSymbolInformation(entry:ModuleSymbolEntry, uri:DocumentUri):SymbolInformation {
        final result:SymbolInformation = {
            name: entry.name,
            kind: switch entry.kind {
                case Class | Abstract: SymbolKind.Class;
                case Interface | TypeAlias: SymbolKind.Interface;
                case Enum: SymbolKind.Enum;
                case Constructor: SymbolKind.Constructor;
                case Field: SymbolKind.Field;
                case Method: SymbolKind.Method;
                case Function: SymbolKind.Function;
                case Property: SymbolKind.Property;
                case Variable: SymbolKind.Variable;
                case Struct: SymbolKind.Struct;
                case EnumAbstract: SymbolKind.Enum;
                case Operator: SymbolKind.Operator;
                case EnumMember: SymbolKind.EnumMember;
                case Constant: SymbolKind.Constant;
                case Module: SymbolKind.Module;
            },
            location: {
                uri: uri,
                range: entry.range
            }
        };
        if (entry.containerName != null) {
            result.containerName = entry.containerName;
        }
        if (entry.isDeprecated != null && entry.isDeprecated) {
            result.tags = [Deprecated];
        }
        return result;
    }
}
