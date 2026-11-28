package hxls.core.features;

import haxe.display.Display;
import hxls.core.helper.DocHelper.printCodeBlock;
import hxls.core.helper.DocHelper;
import hxls.core.helper.TypeHelper.*;
import hxls.core.display.DisplayPrinter;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.Hover;
import languageServerProtocol.Types.MarkupKind;

class HoverFeature {
    final server:Server;

    public function new(server:Server) {
        this.server = server;
    }

    public function onHover(params:TextDocumentPositionParams, token:CancellationToken, resolve:Null<Hover>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc:Null<Document> = server.documents.getHaxe(uri);
        if (doc == null || !uri.isFile()) {
            return reject.noFittingDocument(uri);
        }
        final offset = doc.toCompilerOffset(doc.offsetAt(params.position));
        handleJsonRpc(params, token, resolve, reject, doc, offset);
    }

    function handleJsonRpc(params:TextDocumentPositionParams, token:CancellationToken, resolve:Null<Hover>->Void, reject:ResponseError<NoData>->Void,
            doc:Document, offset:Int) {
        server.callHaxe(DisplayMethods.Hover, {file: doc.uri.toFsPath(), contents: doc.text, offset: offset}, token, function(hover) {
            if (hover == null || hover.range == null) {
                resolve(null);
            } else {
                final range = doc.fromCompilerRange(hover.range);
                resolve(createHover(printContent(doc, hover), hover.item.getDocumentation(), range));
            }
            return null;
        }, reject.handler());
    }

    function printContent<T>(doc:Document, hover:HoverDisplayItemOccurence<T>):HoverContent {
        final printer = new DisplayPrinter(true, Qualified, {
            argumentTypeHints: true,
            returnTypeHint: NonVoid,
            useArrowSyntax: false,
            placeOpenBraceOnNewLine: false,
            explicitPublic: true,
            explicitPrivate: true,
            explicitNull: true
        });
        final item = hover.item;
        function getType() {
            return hover.item.type.sure();
        }
        function printType():HoverContent {
            final type = printer.printType(getType());
            return {definition: printCodeBlock(type, HaxeType)};
        }
        final result:HoverContent = switch item.kind {
            case Type:
                final typeDefinition = printer.printEmptyTypeDefinition(hover.item.args);
                {definition: printCodeBlock(typeDefinition, Haxe)}
            case Local:
                // Read as a value that may be missing: on a static target a number that is not there reads as zero
                final origin:Null<LocalOrigin> = cast hxls.core.util.Fields.get(item.args, 'origin');
                final languageId = if (origin == Argument) HaxeArgument else Haxe;
                final local = printer.printLocalDefinition(hover.item.args, getType());
                if (origin == null) {
                    {
                        definition: printCodeBlock(local, languageId),
                    }
                } else {
                    {
                        definition: printCodeBlock(local, languageId),
                        origin: printer.printLocalOrigin(origin)
                    }
                }
            case ClassField | EnumAbstractField:
                final field = printer.printClassFieldDefinition(item.args, getType(), item.kind == EnumAbstractField);
                {
                    definition: printCodeBlock(field, Haxe),
                    origin: printer.printClassFieldOrigin(item.args.origin, item.kind)
                }
            case EnumField:
                final field = printer.printEnumFieldDefinition(item.args.field, getType());
                {
                    definition: printCodeBlock(field, Haxe),
                    origin: printer.printEnumFieldOrigin(item.args.origin)
                }
            case Metadata:
                {definition: printCodeBlock(item.args.name, Haxe)};
            case Define:
                final value = item.args.value;
                {definition: if (value == null) "_not defined_" else printCodeBlock('"$value"', Haxe)};
            case Literal:
                final value = item.args.name;
                final sourceText = doc.textIn(hover.range);
                if (value != sourceText && getType().getDotPath() != Std_String) {
                    return {definition: printCodeBlock(value, Haxe)};
                } else {
                    printType();
                }
            case _:
                printType();
        }

        final expected = hover.expected;
        if (expected != null && expected.name != null && expected.name.kind == FunctionArgument) {
            var argument = expected.name.name;
            if (expected.type != null) {
                final printer = new DisplayPrinter(PathPrinting.Never);
                argument += ":" + printer.printType(expected.type);
            }
            result.additionalSections = ['*for argument `$argument`*'];
            if (expected.name.doc != null) {
                result.additionalSections.push(DocHelper.markdownFormat(expected.name.doc));
            }
        }

        return result;
    }

    function createHover(content:HoverContent, ?documentation:String, ?range:Range):Hover {
        if (documentation != null) {
            documentation = DocHelper.markdownFormat(documentation).trim();
            if (documentation != "") {
                documentation = "\n" + documentation;
            }
        }
        if (content.origin != null) {
            if (documentation == null) {
                documentation = "";
            }
            documentation = '*${content.origin}*\n' + documentation;
        }

        var sections = [content.definition];
        if (documentation != null && documentation != "") {
            sections.push(documentation);
        }
        if (content.additionalSections != null) {
            sections = sections.concat(content.additionalSections);
        }
        final hover:Hover = {
            contents: {
                kind: MarkDown,
                value: sections.join("\n\n---\n")
            }
        };
        if (range != null) {
            hover.range = range;
        }
        return hover;
    }
}

private typedef HoverContent = {
    definition:String,
    ?origin:String,
    ?additionalSections:Array<String>
}
