package hxls.core.features;

import haxe.display.Display;
import hxls.core.compiler.FileAnswers;
import hxls.core.display.DisplayPrinter;
import hxls.core.util.Fields;
import hxls.core.util.Future;
import jsonrpc.CancellationToken;
import jsonrpc.ResponseError;
import jsonrpc.Types.NoData;
import languageServerProtocol.Types.InlayHint;
import languageServerProtocol.protocol.InlayHints;
import tokentree.TokenTree;
import tokentree.utils.TokenTreeCheckUtils;

using tokentree.TokenTreeAccessHelper;

class InlayHintFeature {
    /**
     * The method of the compilers that tell, for a whole file, the types and the names
     * its code leaves unwritten. With another compiler each hint is one hover.
     */
    public static inline final METHOD:String = 'display/inlayHints';

    final server:Server;
    final answers:FileAnswers;
    final printer:DisplayPrinter;
    final cache:InlayHintCache;
    final hoverRequests:Array<HoverRequestContext<Any>> = [];

    var inlayHintsVariableTypes:Bool = false;
    var inlayHintsParameterNames:Bool = false;
    var inlayHintsParameterTypes:Bool = false;
    var inlayHintsFunctionReturnTypes:Bool = false;
    var inlayHintsConditionls:Bool = false;

    public function new(server:Server) {
        this.server = server;

        answers = new FileAnswers(server, METHOD);
        cache = new InlayHintCache();
        printer = new DisplayPrinter(true, Qualified, {
            argumentTypeHints: true,
            returnTypeHint: NonVoid,
            useArrowSyntax: false,
            placeOpenBraceOnNewLine: false,
            explicitPublic: true,
            explicitPrivate: true,
            explicitNull: true
        });

        server.protocol.onRequest(InlayHintRequest.type, onInlayHint);
    }

    function onInlayHint(params:InlayHintParams, token:CancellationToken, resolve:Array<InlayHint>->Void, reject:ResponseError<NoData>->Void) {
        final uri = params.textDocument.uri;
        final doc = server.documents.getHaxe(uri);
        if (doc == null) {
            return reject.noFittingDocument(uri);
        }
        var fileName:String = uri.toFsPath().toString();
        registerChangeHandler(doc, fileName);

        var startPos = doc.offsetAt(params.range.start);
        var endPos = doc.offsetAt(params.range.end);

        var inlayHints:Array<InlayHint> = [];
        var root:Null<TokenTree> = doc?.tokens?.tree;
        if (root == null) {
            return reject.noFittingDocument(uri);
        }
        #if debug_inlayhints
        trace('[inlayHints] requesting inlay hints for $fileName lines ${params.range.start.line}-${params.range.end.line}');
        #end
        removeCancelledRequests();

        inlayHintsVariableTypes = server.config.user?.inlayHints?.variableTypes ?? false;
        inlayHintsParameterNames = server.config.user?.inlayHints?.parameterNames ?? false;
        inlayHintsParameterTypes = server.config.user?.inlayHints?.parameterTypes ?? false;
        inlayHintsFunctionReturnTypes = server.config.user?.inlayHints?.functionReturnTypes ?? false;
        inlayHintsConditionls = server.config.user?.inlayHints?.conditionals ?? false;

        if (!inlayHintsVariableTypes && !inlayHintsParameterNames && !inlayHintsParameterTypes && !inlayHintsFunctionReturnTypes && !inlayHintsConditionls) {
            resolve([]);
            return;
        }

        var promises:FuturedInlayHintResults = [];
        if (answers.supported()) {
            // One answer of the compiler for the file, in place of one hover for each hint
            if (inlayHintsVariableTypes || inlayHintsParameterNames || inlayHintsParameterTypes || inlayHintsFunctionReturnTypes) {
                promises.push(hintsFromCompiler(doc, root, startPos, endPos, token));
            }
            if (inlayHintsConditionls) {
                promises = promises.concat(findAllConditionals(doc, fileName, root, startPos, endPos, token));
            }
            Future.all(cast promises).then(function(told:Array<Dynamic>) {
                var hints:Array<InlayHint> = [];
                for (hintList in (cast told : Array<Null<Array<InlayHint>>>)) {
                    if (hintList != null) hints = hints.concat(hintList);
                }
                resolve(hints);
            }).catchError(function(_) {
                return Future.resolve();
            });
            return;
        }
        if (inlayHintsVariableTypes) {
            promises = promises.concat(findAllVars(doc, fileName, root, startPos, endPos, token));
        }
        if (inlayHintsParameterNames || inlayHintsFunctionReturnTypes || inlayHintsParameterTypes) {
            promises = promises.concat(findAllPOpens(doc, fileName, root, startPos, endPos, token));
        }
        if (inlayHintsConditionls) {
            promises = promises.concat(findAllConditionals(doc, fileName, root, startPos, endPos, token));
        }

        if (promises.length <= 0) {
            resolve([]);
            return;
        }
        Future.all(cast promises).then(function(told:Array<Dynamic>) {
            final inlayHints:Array<Array<InlayHint>> = cast told;
            var hints:Array<InlayHint> = [];
            for (hintList in inlayHints) {
                if (hintList == null) {
                    continue;
                }
                hints = hints.concat(hintList);
            }
            resolve(hints);
        }).catchError(function(_) {
            return Future.resolve();
        });
    }

    function findAllConditionals(doc:Document, fileName:String, root:TokenTree, startPos:Int, endPos:Int,
            token:CancellationToken):FuturedInlayHintResults {
        var promises:FuturedInlayHintResults = [];
        var allConditionals:Array<TokenTree> = root.filterCallback(function(token:TokenTree, _) {
            if (startPos > token.pos.min) {
                return GoDeeper;
            }
            if (endPos < token.pos.min) {
                return GoDeeper;
            }
            return switch (token.tok) {
                case Sharp("end"):
                    FoundSkipSubtree;
                default:
                    GoDeeper;
            }
        });
        for (c in allConditionals) {
            var parent = c.parent;
            while (parent != null) {
                switch (parent.tok) {
                    case Sharp("if"):
                        break;
                    default:
                        parent = parent.parent;
                }
            }
            if (parent == null) {
                continue;
            }

            var conditionToken:Null<TokenTree> = parent.getFirstChild();
            if (conditionToken == null) {
                continue;
            }
            var pos = conditionToken.getPos();
            var conditionStart = doc.fromByteOffset(pos.min);
            var conditionEnd = doc.fromByteOffset(pos.max);
            var text = " // " + doc.text.substring(conditionStart, conditionEnd);

            var insertPos = doc.fromByteOffset(c.pos.max);
            var indexOfText = doc.text.indexOf(text, insertPos);
            if (indexOfText - insertPos >= 0 && indexOfText - insertPos < 5) {
                continue;
            }

            var hint:InlayHint = {
                position: doc.positionAt(insertPos),
                label: text,
                kind: Type,
                textEdits: [
                    {
                        range: doc.rangeAt(insertPos, insertPos),
                        newText: text
                    }
                ],
                paddingRight: false,
                paddingLeft: true
            };
            if (hint == null) {
                continue;
            }
            promises.push(Future.resolve(cast [hint]));
        }
        return promises;
    }

    /**
     * The hints of a range from what the compiler told of the whole file. Where a hint goes is
     * still read from the tokens (after the name of a variable, after the arguments of a function),
     * what it tells comes from the typed code.
     */
    /** The name of the function whose first argument starts at an offset of a text, or null when the offset is not there. */
    static function calledBefore(text:String, offset:Int):Null<String> {
        var at = offset - 1;
        while (at >= 0 && StringTools.isSpace(text, at)) at--;
        if (at < 0 || text.charCodeAt(at) != '('.code) return null;
        final end = at;
        at--;
        final isPart = (c:Null<Int>) -> c != null
            && ((c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '_'.code);
        while (at >= 0 && isPart(text.charCodeAt(at))) at--;
        return at + 1 < end ? text.substring(at + 1, end) : null;
    }

    function hintsFromCompiler(doc:Document, root:TokenTree, startPos:Int, endPos:Int, token:CancellationToken):Future<Array<InlayHint>> {
        return new Future(function(resolve:(hints:Array<InlayHint>) -> Void, reject) {
            final revision = doc.revision;
            answers.get(doc, told -> {
                final facts = Fields.asArray(told);
                if (facts == null || token.canceled || doc.revision != revision) {
                    resolve([]);
                    return;
                }
                final hints:Array<InlayHint> = [];
                // By the place they start at, in bytes as the tokens count
                final variables:Map<Int, Any> = [];
                final returns:Map<Int, Any> = [];
                for (fact in facts) {
                    final range:Null<Range> = Fields.get(fact, 'range');
                    if (range == null) continue;
                    final from = doc.offsetAt(doc.fromCompilerPosition(range.start));
                    switch Fields.string(fact, 'kind') {
                        case 'variable':
                            variables.set(doc.toByteOffset(from), fact);
                        case 'return':
                            returns.set(doc.toByteOffset(from), fact);
                        case 'argument':
                            if (!inlayHintsParameterNames && !inlayHintsParameterTypes) continue;
                            if (from < startPos || from > endPos) continue;
                            var from = from;
                            var to = doc.offsetAt(doc.fromCompilerPosition(range.end));
                            // A string between single quotes is typed as what it holds: the value starts at its quote
                            final holder = doc.tokens?.getTokenAtOffset(from);
                            if (holder != null && holder.pos != null) {
                                switch holder.tok {
                                    case Const(CString(_, _)):
                                        final start = doc.fromByteOffset(holder.pos.min);
                                        if (start < from) {
                                            from = start;
                                            to = doc.fromByteOffset(holder.pos.max);
                                        }
                                    case _:
                                }
                            }
                            final written = doc.text.substring(from, to);
                            final name = Fields.string(fact, 'name') ?? '';
                            // Nothing to tell of a value left out, or of one that is already called as the argument,
                            // or of the argument a function is named after (`child(child: ...)`)
                            if (inlayHintsParameterNames && name != '' && written != '_' && written != name && calledBefore(doc.text, from) != name) {
                                hints.push({
                                    position: doc.positionAt(from),
                                    label: '$name:',
                                    kind: Parameter,
                                    paddingRight: true,
                                    paddingLeft: false
                                });
                            }
                            if (inlayHintsParameterTypes) {
                                final type = printed(Fields.get(fact, 'type'));
                                if (type != null && type != '') {
                                    hints.push({
                                        position: doc.positionAt(to),
                                        label: ' /* $type */',
                                        kind: Type,
                                        paddingRight: false,
                                        paddingLeft: true
                                    });
                                }
                            }
                        case _:
                    }
                }
                if (inlayHintsVariableTypes) {
                    for (place in variablePlaces(root, startPos, endPos)) {
                        final fact = variables.get(place.name.pos.min);
                        if (fact == null) continue;
                        final hint = typeHint(doc, printed(Fields.get(fact, 'type')), place.insertPos);
                        if (hint != null) hints.push(hint);
                    }
                }
                if (inlayHintsFunctionReturnTypes) {
                    for (pOpen in functionPlaces(root, startPos, endPos)) {
                        final pClose:Null<TokenTree> = pOpen.access().firstOf(PClose)?.token;
                        if (pClose == null) continue;
                        // A method is told at its name, a function written in an expression where it starts
                        var fact:Null<Any> = null;
                        var at:Null<TokenTree> = pOpen;
                        for (_ in 0...3) {
                            if (at == null || at.pos == null) break;
                            fact = returns.get(at.pos.min);
                            if (fact != null) break;
                            at = at.parent;
                        }
                        if (fact == null) continue;
                        final hint = typeHint(doc, printed(Fields.get(fact, 'type')), pClose.pos.max);
                        if (hint != null) hints.push(hint);
                    }
                }
                resolve(hints);
            });
        });
    }

    /** A type the compiler told, as it is written. Null for one that is not known yet. */
    function printed(type:Null<Any>):Null<String> {
        if (type == null || Fields.string(type, 'kind') == 'TMono') return null;
        return printer.printType(cast type);
    }

    function typeHint(doc:Document, type:Null<String>, insertPos:Int):Null<InlayHint> {
        if (type == null || type == '') return null;
        final text = ':$type';
        final position = doc.positionAt(doc.fromByteOffset(insertPos));
        return {
            position: position,
            label: text,
            kind: Type,
            textEdits: [
                {
                    range: { start: position, end: position },
                    newText: text
                }
            ],
            paddingRight: false,
            paddingLeft: true
        };
    }

    /** The parentheses of the arguments of the functions that write no return type. */
    function functionPlaces(root:TokenTree, startPos:Int, endPos:Int):Array<TokenTree> {
        final all:Array<TokenTree> = root.filterCallback(function(token:TokenTree, _) {
            if (startPos > token.pos.min || endPos < token.pos.min) return GoDeeper;
            return switch (token.tok) {
                case POpen: FoundGoDeeper;
                default: GoDeeper;
            }
        });
        return all.filter(pOpen -> {
            if (!TokenTreeCheckUtils.getPOpenType(pOpen).match(Parameter)) return false;
            if (pOpen.access().parent().firstOf(DblDot).exists()) return false;
            return !pOpen.access().parent().matches(Kwd(KwdNew)).exists();
        });
    }

    /** The names of the variables that write no type, with the place a type would go at. */
    function variablePlaces(root:TokenTree, startPos:Int, endPos:Int):Array<{name:TokenTree, insertPos:Int}> {
        final places:Array<{name:TokenTree, insertPos:Int}> = [];
        var allVars:Array<TokenTree> = root.filterCallback(function(token:TokenTree, _) {
            if (startPos > token.pos.min) {
                return GoDeeper;
            }
            if (endPos < token.pos.min) {
                return GoDeeper;
            }
            return switch (token.tok) {
                case Kwd(KwdVar):
                    FoundGoDeeper;
                case Kwd(KwdFinal):
                    if (!token.hasChildren()) {
                        return SkipSubtree;
                    }
                    FoundSkipSubtree;
                default:
                    GoDeeper;
            }
        });
        for (v in allVars) {
            var nameToken:Null<TokenTree> = v.getFirstChild();
            if (nameToken == null) {
                continue;
            }
            switch (nameToken.tok) {
                case Question:
                    nameToken = nameToken.getFirstChild();
                default:
            }
            if (nameToken == null) {
                continue;
            }
            if (nameToken.access().firstOf(DblDot).exists()) {
                continue;
            }
            var insertPos = nameToken.pos.max;
            var childs = nameToken.children;
            if (childs != null) {
                for (child in childs) {
                    switch (child.tok) {
                        case At:
                        case POpen:
                            var pos = child.getPos();
                            insertPos = pos.max;
                        default:
                            break;
                    }
                }
            }
            places.push({ name: nameToken, insertPos: insertPos });
        }
        return places;
    }

    function findAllVars(doc:Document, fileName:String, root:TokenTree, startPos:Int, endPos:Int, token:CancellationToken):FuturedInlayHintResults {
        var promises:FuturedInlayHintResults = [];
        var allVars:Array<TokenTree> = root.filterCallback(function(token:TokenTree, _) {
            if (startPos > token.pos.min) {
                return GoDeeper;
            }
            if (endPos < token.pos.min) {
                return GoDeeper;
            }
            return switch (token.tok) {
                case Kwd(KwdVar):
                    FoundGoDeeper;
                case Kwd(KwdFinal):
                    if (!token.hasChildren()) {
                        return SkipSubtree;
                    }
                    FoundSkipSubtree;
                default:
                    GoDeeper;
            }
        });
        for (v in allVars) {
            var nameToken:Null<TokenTree> = v.getFirstChild();
            if (nameToken == null) {
                continue;
            }
            switch (nameToken.tok) {
                case Question:
                    nameToken = nameToken.getFirstChild();
                default:
            }
            if (nameToken == null) {
                continue;
            }
            if (nameToken.access().firstOf(DblDot).exists()) {
                continue;
            }
            var insertPos = nameToken.pos.max;
            var childs = nameToken.children;
            if (childs != null) {
                for (child in childs) {
                    switch (child.tok) {
                        case At:
                        case POpen:
                            var pos = child.getPos();
                            insertPos = pos.max;
                        default:
                            break;
                    }
                }
            }
            var hint = hintFromCache(fileName, nameToken.index, nameToken.pos.min);
            if (hint != null) {
                promises.push(cast Future.resolve([hint]));
                continue;
            }
            var pos = doc.fromByteOffset(nameToken.pos.min);
            promises.push(resolveType(fileName, pos, token).next(function(hover) {
                if (hover == null) {
                    return Future.resolve();
                }
                var hint = makeTypeHint(doc, hover, insertPos, buildTypeHint);
                if (hint == null) {
                    return Future.resolve();
                }
                cacheHint(fileName, nameToken.index, nameToken.pos.min, hint);
                return Future.resolve(cast [hint]);
            }).catchError(function(_) {
                return Future.resolve();
            }));
        }
        return promises;
    }

    function findAllPOpens(doc:Document, fileName:String, root:TokenTree, startPos:Int, endPos:Int, token:CancellationToken):FuturedInlayHintResults {
        var promises:FuturedInlayHintResults = [];
        var allPOpens:Array<TokenTree> = root.filterCallback(function(token:TokenTree, _) {
            if (startPos > token.pos.min) {
                return GoDeeper;
            }
            if (endPos < token.pos.min) {
                return GoDeeper;
            }
            return switch (token.tok) {
                case POpen:
                    FoundGoDeeper;
                default:
                    GoDeeper;
            }
        });
        for (pOpen in allPOpens) {
            switch (TokenTreeCheckUtils.getPOpenType(pOpen)) {
                case At | SwitchCondition | WhileCondition | IfCondition | SharpCondition | Catch | ForLoop | Expression:
                case Parameter:
                    if (inlayHintsFunctionReturnTypes) {
                        promises = promises.concat(makeFunctionInlayHints(doc, fileName, pOpen, token));
                    }
                case Call:
                    if (inlayHintsParameterNames || inlayHintsParameterTypes) {
                        promises = promises.concat(makeCallInlayHints(doc, fileName, pOpen, token));
                    }
            }
        }
        return promises;
    }

    function makeFunctionInlayHints(doc:Document, fileName:String, pOpen:TokenTree, token:CancellationToken):FuturedInlayHintResults {
        var promises:FuturedInlayHintResults = [];

        if (pOpen.access().parent().firstOf(DblDot).exists()) {
            return promises;
        }
        if (pOpen.access().parent().matches(Kwd(KwdNew)).exists()) {
            return promises;
        }
        var pClose:Null<TokenTree> = pOpen.access().firstOf(PClose)?.token;
        if (pClose == null) {
            return promises;
        }

        var hint = hintFromCache(fileName, pOpen.index, pOpen.pos.min);
        if (hint != null) {
            promises.push(cast Future.resolve([hint]));
            return promises;
        }

        var insertPos = pClose.pos.max;
        var pos = doc.fromByteOffset(pOpen.pos.min);
        promises.push(resolveType(fileName, pos, token).next(function(hover) {
            if (hover == null) {
                return Future.resolve();
            }
            var hint = makeTypeHint(doc, hover, insertPos, buildReturnTypeHint);
            if (hint == null) {
                return Future.resolve();
            }
            cacheHint(fileName, pOpen.index, pOpen.pos.min, hint);
            return Future.resolve(cast [hint]);
        }).catchError(function(_) {
            return Future.resolve();
        }));

        return promises;
    }

    function makeTypeHint<T>(doc:Document, hover:HoverDisplayItemOccurence<T>, insertPos:Int, printFunc:TypePrintFunc<T>):Null<InlayHint> {
        var type = printFunc(hover);
        if (type == null) {
            return null;
        }
        var text = ':$type';
        var hint:InlayHint = {
            position: doc.positionAt(doc.fromByteOffset(insertPos)),
            label: text,
            kind: Type,
            textEdits: [
                {
                    range: doc.rangeAt(insertPos, insertPos),
                    newText: text
                }
            ],
            paddingRight: false,
            paddingLeft: true
        };
        return hint;
    }

    function makeCallInlayHints(doc:Document, fileName:String, pOpen:TokenTree, token:CancellationToken):FuturedInlayHintResults {
        var promises:FuturedInlayHintResults = [];

        var pClose:Null<TokenTree> = pOpen.access().firstOf(PClose).token;
        if (pClose == null) {
            return promises;
        }
        if (pClose.pos.min == pOpen.pos.max) {
            return promises;
        }
        var childs = pOpen.children;
        if (childs == null) {
            return promises;
        }
        for (paramChild in childs) {
            switch (paramChild.tok) {
                case PClose:
                    return promises;
                case Const(CIdent("_")):
                    continue;
                case Binop(_):
                    continue;
                default:
            }
            var insertPos:Int = paramChild.pos.min;
            var typeInsertPos = findParamTypePos(paramChild);
            var hoverTarget = findHoverTarget(paramChild);

            var cachedHints:Array<InlayHint> = [];
            if (inlayHintsParameterNames) {
                var hint = hintFromCache(fileName, hoverTarget.index, hoverTarget.pos.min);
                if (hint != null) {
                    cachedHints.push(hint);
                }
            }
            if (inlayHintsParameterTypes) {
                var hint = hintFromCache(fileName, hoverTarget.index, typeInsertPos);
                if (hint != null) {
                    cachedHints.push(hint);
                }
            }
            if (cachedHints.length > 0) {
                promises.push(Future.resolve(cachedHints));
                continue;
            }

            var pos = doc.fromByteOffset(hoverTarget.pos.min);
            promises.push(resolveType(fileName, pos, token).next(function(hover) {
                if (hover == null) {
                    return Future.resolve();
                }
                var hints:Array<InlayHint> = [];
                if (inlayHintsParameterNames) {
                    var name = buildParameterName(hover);
                    if (name == null) {
                        return Future.resolve();
                    }
                    if (name == "") {
                        name = "<unnamed>";
                    }
                    var text = '$name:';
                    var nameHint:InlayHint = {
                        position: doc.positionAt(doc.fromByteOffset(insertPos)),
                        label: text,
                        kind: Parameter,
                        paddingRight: true,
                        paddingLeft: false
                    };
                    cacheHint(fileName, hoverTarget.index, hoverTarget.pos.min, nameHint);
                    hints.push(nameHint);
                }

                if (inlayHintsParameterTypes) {
                    var type = buildTypeHint(hover);
                    if (type == null) {
                        return Future.resolve(hints);
                    }
                    if (type != "") {
                        var text = ' /* $type */';
                        var typeHint:InlayHint = {
                            position: doc.positionAt(doc.fromByteOffset(typeInsertPos)),
                            label: text,
                            kind: Type,
                            paddingRight: false,
                            paddingLeft: true
                        };
                        cacheHint(fileName, hoverTarget.index, typeInsertPos, typeHint);
                        hints.push(typeHint);
                    }
                }
                return Future.resolve(hints);
            }).catchError(function(_) {
                return Future.resolve();
            }));
        }

        return promises;
    }

    function findHoverTarget(token:TokenTree):TokenTree {
        var lastBinop:Null<TokenTree> = null;
        while (token.nextSibling != null) {
            switch (token.nextSibling.tok) {
                case Binop(_):
                    token = token.nextSibling;
                    lastBinop = token;
                default:
                    break;
            }
        }
        if (lastBinop != null) {
            return lastBinop;
        }
        if (!token.hasChildren()) {
            return token;
        }
        switch (token.tok) {
            case Kwd(KwdThis):
            case Kwd(_) | Comma | BrOpen:
                return token;
            default:
        }
        var lastChild = token.getLastChild();
        if (lastChild == null) {
            return token;
        }
        switch (lastChild.tok) {
            case Comma:
                lastChild = lastChild.previousSibling;
                if (lastChild == null) {
                    return token;
                }
                return findHoverTarget(lastChild);
            default:
                return findHoverTarget(lastChild);
        }
    }

    function findParamTypePos(token:TokenTree):Int {
        var lastChild = token.getLastChild();
        if (lastChild == null) {
            return token.pos.max;
        }
        if (lastChild.tok.match(Comma)) {
            if (lastChild.previousSibling == null) {
                return token.pos.max;
            }
            lastChild = lastChild.previousSibling;
        }
        if (lastChild == null) {
            return token.pos.max;
        }
        return lastChild.getPos().max;
    }

    public function resolveType<T>(fileName:String, pos:Int, token:CancellationToken):Future<Null<HoverDisplayItemOccurence<T>>> {
        var newRequest:HoverRequestContext<T> = {
            params: cast {
                file: cast fileName,
                offset: pos
            },
            token: token,
            resolve: null
        }
        var promise = new Future(function(resolve:(hover:Null<HoverDisplayItemOccurence<T>>) -> Void, reject) {
            newRequest.resolve = resolve;
        });
        hoverRequests.push(newRequest);
        if (hoverRequests.length != 1) {
            return promise;
        }
        requestHover(newRequest);
        return promise;
    }

    function requestHover<T>(request:HoverRequestContext<T>) {
        if (request.token.canceled) {
            hoverRequests.shift();
            nextHover();
            return;
        }

        // With the text of the editor, which may not be the one of the file, at an offset counted as the compiler counts
        final open = server.documents.getByPath(request.params.file.toString());
        final asked:{file:FsPath, offset:Int, ?contents:String} = { file: request.params.file, offset: request.params.offset };
        if (open != null) {
            asked.contents = open.text;
            asked.offset = open.toCompilerOffset(request.params.offset);
        }
        server.callHaxe(DisplayMethods.Hover, asked, request.token, function(hover) {
            if (request.resolve != null) {
                if (hover == null) {
                    request.resolve(null);
                } else {
                    request.resolve(hover);
                }
            }
            hoverRequests.shift();
            nextHover();
            return null;
        }, function(msg) {
            if (request.resolve != null) {
                request.resolve(null);
            }
            hoverRequests.shift();
            nextHover();
            return;
        });
    }

    function nextHover() {
        if (hoverRequests.length <= 0) {
            return;
        }
        requestHover(hoverRequests[0]);
    }

    function removeCancelledRequests() {
        while (hoverRequests.length > 0) {
            if (!hoverRequests[0].token.canceled) {
                return;
            }
            hoverRequests.shift();
        }
    }

    function buildParameterName<T>(hover:HoverDisplayItemOccurence<T>):Null<String> {
        return hover.expected?.name?.name;
    }

    function buildTypeHint<T>(hover:HoverDisplayItemOccurence<T>):Null<String> {
        var type = hover.item?.type;
        if (type == null) {
            return null;
        }
        return printer.printType(type);
    }

    function buildReturnTypeHint<T>(hover:HoverDisplayItemOccurence<T>):Null<String> {
        var type = hover.item.type?.args?.ret;
        if (type == null) {
            return null;
        }
        return printer.printType(type);
    }

    function registerChangeHandler(doc:Document, fileName:String) {
        if (cache.exists(fileName)) {
            return;
        }
        doc.removeUpdateListener(onDocChange);
        doc.addUpdateListener(onDocChange);
    }

    function onDocChange(doc:Document, changes:Array<TextDocumentContentChangeEvent>, version:Int) {
        var fileName:String = doc.uri.toFsPath().toString();
        cache.remove(fileName);
    }

    function hintFromCache(fileName:String, tokenIndex:Int, position:Int):Null<InlayHint> {
        var fileCache = cache.get(fileName);
        if (fileCache == null) {
            return null;
        }

        // somehow faster than `return fileCache.get('$position.$tokenIndex');`?
        var key = '$position.$tokenIndex';
        var hint = fileCache.get(key);
        return hint;
    }

    function cacheHint(fileName:String, tokenIndex:Int, position:Int, hint:InlayHint) {
        var fileCache = cache.get(fileName);
        if (fileCache == null) {
            fileCache = new Map<String, InlayHint>();
            cache.set(fileName, fileCache);
        }
        var key = '$position.$tokenIndex';
        fileCache.set(key, hint);
    }
}

typedef TypePrintFunc<T> = (hover:HoverDisplayItemOccurence<T>) -> Null<String>;
typedef InlayHintCache = Map<String, Map<String, InlayHint>>;
typedef FuturedInlayHintResults = Array<Future<Array<InlayHint>>>;

typedef HoverRequestContext<T> = {
    var params:PositionParams;
    var token:CancellationToken;
    var ?resolve:(hover:Null<HoverDisplayItemOccurence<T>>) -> Void;
}
