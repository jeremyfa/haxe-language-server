package hxls.core.extensions;

import haxe.display.JsonModuleTypes;
import hxls.core.Config.FunctionFormattingConfig;

function shouldPrintReturn(config:FunctionFormattingConfig, signature:JsonFunctionSignature) {
    if (config.useArrowSyntax == true) {
        return false;
    }
    final returnStyle = config.returnTypeHint;
    return returnStyle == Always || (returnStyle == NonVoid && !signature.ret.isVoid());
}
