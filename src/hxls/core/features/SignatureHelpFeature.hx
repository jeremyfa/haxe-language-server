package hxls.core.features;

import haxe.Json;
import haxe.display.Display.DisplayMethods;
import haxe.display.Display.SignatureInformation as HaxeSignatureInformation;
import haxe.display.Display.SignatureItem as HaxeSignatureItem;
import haxe.display.JsonModuleTypes.JsonFunctionArgument;
import haxe.extern.EitherType;
import hxls.core.syntax.TokenTreeUtils;
import hxls.core.helper.DocHelper;
import hxls.core.helper.IdentifierHelper.addNamesToSignatureType;
import hxls.core.display.DisplayPrinter;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.MarkupContent;
import languageServerProtocol.Types.MarkupKind;
import languageServerProtocol.Types.ParameterInformation;
import languageServerProtocol.Types.SignatureHelp;
import languageServerProtocol.Types.SignatureInformation;

class SignatureHelpFeature {
    final server:Server;
    final labelOffsetSupport:Bool;

    public function new(server:Server) {
        this.server = server;
        labelOffsetSupport = server.clientCapabilities.textDocument?.signatureHelp?.signatureInformation?.parameterInformation?.labelOffsetSupport == true;
        server.protocol.onRequest(SignatureHelpRequest.type, onSignatureHelp);
    }

    function onSignatureHelp(params:SignatureHelpParams, token:CancellationToken, resolve:Null<SignatureHelp>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc:Null<Document> = server.documents.getHaxe(uri);
        if (doc == null || !uri.isFile()) {
            return reject.noFittingDocument(uri);
        }
        handleJsonRpc(params, token, resolve, reject, doc);
    }

    function handleJsonRpc(params:SignatureHelpParams, cancellationToken:CancellationToken, resolve:Null<SignatureHelp>->Void,
            reject:ResponseError<NoData>->Void, doc:Document) {
        final triggerKind = params?.context?.triggerKind;
        final wasAutoTriggered = switch triggerKind {
            case null: false; // err on the side of showing too often for LSP clients that don't support triggerKind
            case TriggerCharacter: true;
            case ContentChange | Invoked: false;
        }

        /**
            close signature hint inside of callback argument scope:
            ```haxe
            foo(0, |(name, age) -> {}|);
            ```
        **/
        var token = doc.tokens?.getTokenAtOffset(doc.offsetAt(params.position));
        while (token != null) {
            final isCall = TokenTreeUtils.isCallPOpen(token);
            if (isCall) {
                break;
            }
            final isInFuction = TokenTreeUtils.isFunctionBrOpen(token);
            if (isInFuction) {
                resolve(null);
                return;
            }
            token = token.parent;
        }
        final params = {
            file: doc.uri.toFsPath(),
            contents: doc.text,
            offset: doc.toCompilerOffset(doc.offsetAt(params.position)),
            wasAutoTriggered: wasAutoTriggered
        }
        server.callHaxe(DisplayMethods.SignatureHelp, params, cancellationToken, function(result) {
            if (result == null) {
                resolve(null);
            } else {
                resolve(createSignatureHelp(result));
            }
            return null;
        }, reject.handler());
    }

    function createSignatureHelp(item:HaxeSignatureItem):SignatureHelp {
        final printer = new DisplayPrinter();
        var labelOffset = 1; // ( or [
        function createSignatureParameter(arg:JsonFunctionArgument):ParameterInformation {
            return {
                label: {
                    final printed = printer.printFunctionArgument(arg);
                    if (labelOffsetSupport) {
                        final range = [labelOffset, labelOffset + printed.length];
                        labelOffset += printed.length;
                        labelOffset += 2; // comma and space
                        range;
                    } else {
                        printed;
                    }
                }
            }
        }
        function createSignatureInformation(info:HaxeSignatureInformation):SignatureInformation {
            final label = if (item.kind == ArrayAccess) {
                printer.printArrayAccess(info);
            } else {
                printer.printType({kind: TFun, args: {args: info.args, ret: info.ret}});
            }
            final signature:SignatureInformation = {
                label: label,
                parameters: info.args.map(createSignatureParameter)
            };
            // Left out, not null, when there is nothing to tell
            final documentation = getSignatureDocumentation(info.documentation);
            if (documentation != null) signature.documentation = documentation;
            return signature;
        }
        return {
            activeSignature: item.activeSignature,
            activeParameter: item.activeParameter,
            signatures: (item.signatures ?? []).map(createSignatureInformation),
        };
    }

    function getSignatureDocumentation(documentation:Null<String>):Null<EitherType<String, MarkupContent>> {
        if (documentation != null && server.config.user.enableSignatureHelpDocumentation) {
            return {
                kind: MarkupKind.MarkDown,
                value: DocHelper.markdownFormat(documentation)
            };
        }
        return null;
    }
}
