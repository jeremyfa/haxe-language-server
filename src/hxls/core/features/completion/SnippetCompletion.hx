package hxls.core.features.completion;

import haxe.display.Display;
import hxls.core.features.completion.CompletionFeature.CompletionItemOrigin;
import hxls.core.helper.DocHelper;
import hxls.core.helper.Set;
import hxls.core.helper.SnippetHelper;
import hxls.core.syntax.TokenContext;
import hxls.core.util.Future;
import languageServerProtocol.Types.CompletionItem;
import languageServerProtocol.protocol.Protocol.CompletionParams;

using haxe.io.Path;

typedef SnippetCompletionContextData = {
    final doc:Document;
    final params:CompletionParams;
    final replaceRange:Range;
    final tokenContext:TokenContext;
}

class SnippetCompletion {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
    }

    public function createItems<T1, T2>(data:SnippetCompletionContextData, displayItems:Array<DisplayItem<T1>>):Future<{
        items:Array<CompletionItem>,
        itemsToIgnore:Set<DisplayItem<T1>>
    }> {
        final fsPath = data.doc.uri.toFsPath().toString();

        final pos = data.params.position;
        final isRestOfLineEmpty = data.doc.lineAt(pos.line).substr(pos.character).trim().length == 0;

        final itemsToIgnore = new Set<DisplayItem<T1>>();
        for (item in displayItems) {
            switch item.kind {
                case Keyword:
                    final kwd:KeywordKind = item.args.name;
                    switch kwd {
                        case Class, Interface, Enum, Abstract, Typedef if (isRestOfLineEmpty):
                            itemsToIgnore.add(item);
                        case Package, Var, Final, Function:
                            itemsToIgnore.add(item);
                        case _:
                    }
                case _:
            };
        }

        var items = [];
        function result() {
            return {items: items, itemsToIgnore: itemsToIgnore};
        }
        inline function block(i:Int) {
            return '{\n\t$$$i\n}';
        }
        final body = block(0);

        function add(label:String, detail:String, code:String, ?sortText:String) {
            items.push(createItem(label, detail, code, data.replaceRange, sortText));
        }

        final addVar = add.bind("var", "var name:T;", 'var $${1:name}:$${2:T};');
        final addFinal = add.bind("final", "final name:T;", 'final $${1:name}:$${2:T};');
        final addFunction = add.bind("function", "function name()", 'function $${1:name}($$2) $body');

        function addReadonly(isDefaultPrivate:Bool) {
            final prefix = if (isDefaultPrivate) "public " else "";
            add("readonly", prefix + "var name(default, null):T;", prefix + 'var $${1:name}(default, null):$${2:T};');
        }
        function addProperty(isDefaultPrivate:Bool) {
            final propertyPrefix = if (isDefaultPrivate) "public " else "";
            final accessorPrefix = if (isDefaultPrivate) "" else "private ";
            add("property", propertyPrefix
                + "var name(get, set):T;", propertyPrefix
                + 'var $${1:name}(get, set):$${2:T};

${accessorPrefix}function get_$${1:name}():$${2:T} ${block(3)}

${accessorPrefix}function set_$${1:name}($${1:name}:$${2:T}):$${2:T} $body');
        }
        function addMain(explicitStatic:Bool) {
            final main = (if (explicitStatic) "static " else "") + "function main()";
            add("main", main, '$main $body');
        }

        function addExprLevel() {
            add("final", "final name", "final ${1:name}");
            add("var", "var name", "var ${1:name}");
            addFunction();
        }

        final supportsModuleLevelStatics = server.compiler.major > 4 || server.compiler.minor >= 2;

        switch data.tokenContext {
            case Root(pos):
                final moduleName = fsPath.withoutDirectory().untilFirstDot();
                final name = '$${1:$moduleName}';
                final abstractName = name + '($${2:T})';
                return new Future(function(resolve, _) {
                    if (isRestOfLineEmpty) {
                        items = [
                            {label: "class", code: 'class $name $body'},
                            {label: "interface", code: 'interface $name $body'},
                            {label: "enum", code: 'enum $name $body'},
                            {label: "typedef", code: 'typedef $name = '},
                            {label: "struct", code: 'typedef $name = $body'},
                            {label: "abstract", code: 'abstract $abstractName $body'},
                            {label: "enum abstract", code: 'enum abstract $abstractName $body'}
                        ].map(function(item:{label:String, code:String}) {
                            return createItem(item.label, item.label + " " + moduleName, item.code, data.replaceRange);
                        });
                    }

                    if (supportsModuleLevelStatics) {
                        addVar();
                        addFinal();
                        addReadonly(false);
                        addProperty(false);
                        addFunction();
                        addMain(false);
                    }

                    if (pos == BeforePackage) {
                        server.determinePackage.onDeterminePackage({fsPath: fsPath}, null, pack -> {
                            final code = if (pack.pack == "") "package;" else 'package ${pack.pack};';
                            add("package", code, code);
                            resolve(result());
                        }, _ -> resolve(result()));
                    } else {
                        resolve(result());
                    }
                });

            case Type(type):
                final isClass = type.kind == Class || type.kind == MacroClass;
                final isAbstract = type.kind == Abstract || type.kind == EnumAbstract;
                final canInsertClassFields = type.field == null && (isClass || isAbstract);
                if (canInsertClassFields) {
                    if (type.kind == EnumAbstract) {
                        add("var", "var Name;", 'var $${1:Name}$$2;', "~");
                        add("final", "final Name;", 'final $${1:Name}$$2;', "~");
                    } else {
                        addVar();
                        addFinal();
                        addReadonly(true);
                    }

                    addFunction();
                    addProperty(true);

                    final constructor = "public function new";
                    add("new", '$constructor()', '$constructor($1) $body');

                    if (isClass) {
                        addMain(true);
                    }
                }

                if (type.field != null) {
                    addExprLevel();
                }

            case ModuleLevelStatic(_):
                addExprLevel();
        }

        return Future.resolve(result());
    }

    function createItem(label:String, detail:String, code:String, replaceRange:Range, ?sortText:String):CompletionItem {
        return {
            label: label,
            detail: detail,
            kind: Snippet,
            sortText: if (sortText == null) "~~" /*sort to the end*/ else sortText,
            textEdit: {
                range: replaceRange,
                newText: code
            },
            insertTextFormat: Snippet,
            documentation: {
                kind: MarkDown,
                value: DocHelper.printCodeBlock(SnippetHelper.prettify(code), Haxe)
            },
            data: {
                origin: CompletionItemOrigin.Custom
            }
        }
    }
}
