package hxls.core.features.completion;

import haxe.display.Display.CompletionMode;
import hxls.core.helper.ImportHelper.ImportPosition;
import hxls.core.syntax.TokenContext;

typedef CompletionContextData = {
    final replaceRange:Range;
    final mode:CompletionMode<Dynamic>;
    final doc:Document;
    final indent:String;
    final lineAfter:String;
    final params:CompletionParams;
    final importPosition:ImportPosition;
    final tokenContext:TokenContext;
    var isResolve:Bool;
}
