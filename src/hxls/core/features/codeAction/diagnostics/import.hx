package hxls.core.features.codeAction.diagnostics;

import hxls.core.features.codeAction.CodeActionFeature;
import hxls.core.helper.WorkspaceEditHelper;
import hxls.core.syntax.TokenTreeUtils;
import hxls.core.util.Future;
import jsonrpc.CancellationTokenSource;
import languageServerProtocol.Types.CodeAction;
import languageServerProtocol.Types.Diagnostic;

using Lambda;
using tokentree.TokenTreeAccessHelper;
using tokentree.utils.TokenTreeCheckUtils;
