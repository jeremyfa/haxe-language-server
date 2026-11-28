package hxls.core.features.hxml;

import haxe.io.Path;
import hxls.core.features.hxml.HxmlContextAnalyzer;
import hxls.core.features.hxml.data.Defines;
import hxls.core.features.hxml.data.Flags;
import hxls.core.features.hxml.data.Shared;
import hxls.core.helper.VscodeCommands;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.CompletionItem;
import languageServerProtocol.Types.CompletionList;

using Lambda;

class CompletionFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
    }

    public function onCompletion(params:CompletionParams, token:CancellationToken, resolve:CompletionList->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc = server.documents.getHxml(uri);
        if (doc == null) {
            return reject.noFittingDocument(uri);
        }
        final pos = params.position;
        final line = doc.lineAt(pos.line);
        final textBefore = line.substr(0, pos.character);
        final textAfter = line.substr(pos.character);
        final hxmlContext = analyzeHxmlContext(textBefore, pos);

        function resolveItems(items) {
            resolve({
                isIncomplete: false,
                items: items
            });
        }
        final range = hxmlContext.range;
        switch hxmlContext.element {
            case Flag(_):
                resolveItems(createFlagCompletion(range, textAfter));
            case EnumValue(_, values):
                resolveItems(createEnumValueCompletion(range, values));
            case Define():
                resolveItems(createDefineCompletion(range));
            case File(path):
                createFilePathCompletion(range, path, true, resolveItems);
            case Directory(path):
                createFilePathCompletion(range, path, false, resolveItems);
            case LibraryName(_):
                createLibraryNameCompletion(range, resolve, reject);
            case DefineValue(_) | Unknown:
                [];
        }
    }

    function createFlagCompletion(range:Range, textAfter:String):Array<CompletionItem> {
        final items = [];
        function addFlag(flag:Flag, name:String) {
            final textEdit:TextEdit = {
                range: range,
                newText: name
            };
            final item:CompletionItem = {
                label: name,
                textEdit: textEdit,
                filterText: name,
                kind: Function,
                documentation: {
                    kind: MarkDown,
                    value: flag.description
                },
                insertTextFormat: Snippet
            }
            final arg = flag.argument;
            if (arg != null) {
                item.label += " " + arg.name;
                if (textAfter.charAt(0) != " ") {
                    textEdit.newText += " ";
                }
                if (arg.insertion != null) {
                    var insertion = arg.insertion;
                    if (!insertion.contains("$")) {
                        insertion = '$${1:$insertion}';
                    }
                    textEdit.newText += insertion;
                }
                if (arg.kind != null) {
                    item.command = TriggerSuggest;
                }
            }
            items.push(item);
        }
        for (flag in HxmlFlags.flatten()) {
            addFlag(flag, flag.name);
            if (flag.shortName != null) {
                addFlag(flag, flag.shortName);
            }
        }
        return items;
    }

    function createEnumValueCompletion(range, values:EnumValues):Array<CompletionItem> {
        final items:Array<CompletionItem> = [
            for (value in values)
                {
                    label: value.name,
                    kind: EnumMember,
                    textEdit: {
                        range: range,
                        newText: value.name
                    },
                    documentation: value.description
                }
        ];
        items[0].preselect = true;
        return items;
    }

    function createDefineCompletion(range:Range):Array<CompletionItem> {
        final haxeVersion = server.haxeVersion();
        return getDefines(false).map(define -> {
            final name = define.getRealName();
            final textEdit:TextEdit = {
                range: range,
                newText: name
            };
            final item:CompletionItem = {
                label: name,
                kind: Constant,
                textEdit: textEdit,
                documentation: {
                    kind: MarkDown,
                    value: define.printDetails(haxeVersion)
                }
            }
            if (define.hasParams()) {
                textEdit.newText += "=";
                item.command = TriggerSuggest;
            }
            if (!define.isAvailable(haxeVersion)) {
                item.tags = [Deprecated];
            }
            return item;
        });
    }

    final IgnoredFiles:ReadOnlyArray<String> = ["haxe_libraries", "node_modules", "dump"];

    /** The files and folders next to what is typed, read through the backend: paths are from the folder of the project. */
    function createFilePathCompletion(range:Range, path:Null<String>, includeFiles:Bool, then:(items:Array<CompletionItem>) -> Void):Void {
        final typed = path != null ? path : "";
        final root = server.config.workspacePath;
        final absolute = (relative:String) -> haxe.io.Path.isAbsolute(relative) || root == null ? relative : Path.join([root, relative]);
        final fileSystem = server.backend.fileSystem;
        final list = (directory:String) -> {
            fileSystem.readDirectory(absolute(directory), names -> {
                if (names == null) {
                    then([]);
                    return;
                }
                final kept = names.filter(file -> !(file.startsWith(".") || file.startsWith("$") || IgnoredFiles.contains(file)));
                kept.sort(Reflect.compare);
                final items = new Array<CompletionItem>();
                var left = kept.length;
                final finish = () -> {
                    items.sort((a, b) -> Reflect.compare(a.label, b.label));
                    items.push({
                        label: "..",
                        insertText: "../",
                        kind: Folder,
                        command: TriggerSuggest
                    });
                    then(items);
                };
                if (left == 0) {
                    finish();
                    return;
                }
                for (file in kept) {
                    fileSystem.stat(absolute(Path.join([directory, file])), stat -> {
                        final isDirectory = stat != null && stat.isDirectory;
                        if (stat != null && (includeFiles || isDirectory)) {
                            final item:CompletionItem = {
                                label: file,
                                kind: if (isDirectory) Folder else File
                            }
                            if (isDirectory && includeFiles) {
                                item.insertText = file + "/";
                                item.command = TriggerSuggest;
                            }
                            items.push(item);
                        }
                        left--;
                        if (left == 0) finish();
                    });
                }
            });
        };
        // What is typed is a folder when it ends like one and is one, else what comes before its last name
        final endsLikeFolder = typed.endsWith("/") || typed.endsWith("\\");
        final parent = () -> {
            final directory = Path.directory(typed);
            list(directory.trim() == "" ? "." : directory);
        };
        if (!endsLikeFolder) {
            parent();
            return;
        }
        fileSystem.stat(absolute(typed), stat -> {
            if (stat != null && stat.isDirectory) list(typed);
            else parent();
        });
    }

    function createLibraryNameCompletion(range:Range, resolve:CompletionList->Void, reject:ResponseError<NoData>->Void) {
        server.protocol.sendRequest(Server.ListLibraries, null, null, function(libraries) {
            resolve({
                isIncomplete: false,
                items: libraries.map(lib -> ({
                    label: lib.name,
                    kind: Folder,
                    textEdit: {
                        newText: lib.name,
                        range: range
                    }
                } : CompletionItem))
            });
        }, function(_) {
            reject(ResponseError.internalError("unable to retrieve library names"));
        });
    }
}
