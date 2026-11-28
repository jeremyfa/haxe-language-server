package hxls.core.features;

import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.CodeLens;

class CodeLensFeature {
    final server:Server;
    final cache = new Map<String, Array<CodeLens>>();

    public function new(server:Server) {
        this.server = server;

        server.protocol.onRequest(CodeLensRequest.type, onCodeLens);
    }

    function getCodeLensFromStatistics(uri:DocumentUri, statistics:Array<StatisticsObject>) {
        final actions:Array<CodeLens> = [];
        function addRelation(kind:String, plural:String, range:Range, relations:Null<Array<Relation>>) {
            if (relations == null) {
                relations = [];
            }
            final title = relations.length + " " + kind + (relations.length == 1 ? "" : plural);
            final action = if (relations.length == 0) {
                {
                    command: {
                        title: title,
                        command: "",
                        arguments: []
                    },
                    range: range
                };
            } else {
                final args:Array<Dynamic> = [
                    uri,
                    range.start,
                    relations.filter(function(c) {
                        // HaxeFoundation/haxe#9092
                        return c.range != null;
                    }).map(function(c) {
                        var cRange = c.range;
                        // multi-line ranges are not useful, VSCode navigates to the end of them
                        if (c.range.start.line != c.range.end.line) {
                            final nextLineStart = {character: 0, line: c.range.start.line + 1};
                            cRange = {start: c.range.start, end: nextLineStart};
                        }
                        return {range: cRange, uri: c.file.toUri()}
                    })
                ];
                {
                    command: {
                        title: title,
                        command: "haxe.showReferences",
                        arguments: args
                    },
                    range: range
                };
            }
            actions.push(action);
        }
        for (statistic in statistics) {
            if (statistic.kind == null) {
                continue; // Shouldn't happen, but you never know
            }
            final range = statistic.range;
            switch statistic.kind {
                case ClassType:
                    if (statistic.subclasses != null) {
                        addRelation("subclass", "es", range, statistic.subclasses);
                    }
                case InterfaceType:
                    addRelation("implementation", "s", range, statistic.implementers);
                    if (statistic.subclasses != null) {
                        addRelation("subinterface", "s", range, statistic.subclasses);
                    }
                case EnumType:
                    addRelation("reference", "s", range, statistic.references);
                case EnumField:
                    addRelation("reference", "s", range, statistic.references);
                case ClassField:
                    if (statistic.overrides != null) {
                        addRelation("override", "s", range, statistic.overrides);
                    }
                    addRelation("reference", "s", range, statistic.references);
                    if (statistic.implementers != null) {
                        addRelation("implementation", "s", range, statistic.implementers);
                    }
                case _:
                    // Kinds nothing is shown for (a local variable), and the ones a newer compiler may tell
            }
        }
        return actions;
    }

    function onCodeLens(params:CodeLensParams, token:CancellationToken, resolve:Array<CodeLens>->Void, reject:ResponseError<NoData>->Void) {
        if (server.config.user.enableCodeLens == false) {
            return resolve([]);
        }
        final uri = params.textDocument.uri;
        final doc:Null<Document> = server.documents.getHaxe(uri);
        if (doc == null || !uri.isFile()) {
            return reject.noFittingDocument(uri);
        }
        final key = uri.toString();
        final found = (data:Array<Statistics>) -> {
            for (statistics in data) {
                if (statistics == null || statistics.file == null) continue;
                if (statistics.file.toUri().toString() == hxls.core.workspace.Uri.normalize(key)) {
                    final codeLens = getCodeLensFromStatistics(uri, statistics.statistics);
                    cache[key] = codeLens;
                    resolve(codeLens);
                    return;
                }
            }
            resolve([]);
        };
        final failed = (error:hxls.core.compiler.CompilerSession.CompilerError) -> {
            // What was told last is better than nothing while the code does not compile
            final lens = cache[key];
            if (lens != null) resolve(lens);
            else reject.handler()(error);
        };
        final compiler = server.compiler;
        if (compiler.supports('display/statistics')) {
            server.callHaxe(new haxe.display.Protocol.HaxeRequestMethod<Any, haxe.display.Protocol.Response<Array<Statistics>>>('display/statistics'),
                { file: doc.uri.toFsPath(), contents: doc.text }, token, data -> found(data != null ? data : []), failed, Background);
            return;
        }
        // A compiler that only knows the arguments of before the display protocol: it reads the text as its standard input
        final args = compiler.displayArguments().concat(['--display', doc.uri.toFsPath() + '@0@statistics']);
        compiler.run('@statistics', args, { token: token, stdin: doc.text, priority: Background }, text -> {
            var data:Array<Statistics> = [];
            try {
                if (text != '') data = haxe.Json.parse(text);
            }
            catch (e:haxe.Exception) {
                reject(ResponseError.internalError('The statistics the compiler told could not be read'));
                return;
            }
            found(data);
        }, failed);
    }
}

private enum abstract StatisticObjectKind(String) {
    final ClassType = "class type";
    final InterfaceType = "interface type";
    final EnumType = "enum type";
    final ClassField = "class field";
    final EnumField = "enum field";
}

private typedef Relation = {
    final file:FsPath;
    final range:Range;
}

private typedef StatisticsObject = {
    final range:Range;
    final ?kind:StatisticObjectKind;
    final ?implementers:Array<Relation>;
    final ?subclasses:Array<Relation>;
    final ?overrides:Array<Relation>;
    final ?references:Array<Relation>;
}

private typedef Statistics = {
    final file:FsPath;
    final statistics:Array<StatisticsObject>;
}
