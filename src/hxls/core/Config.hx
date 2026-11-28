package hxls.core;

import hxls.core.util.Fields;

enum abstract Transport(String) to String {
    /** Standard input and output up to Haxe 4, a socket from Haxe 5. */
    final Auto = 'auto';
    final Stdio = 'stdio';
    final Socket = 'socket';
}

/**
 * What the client can set. The names read here are the ones the server
 * of vshaxe reads, so that a client written for it works as it is.
 */
class Config {

    /** The compiler to run. */
    public var haxePath:String = 'haxe';

    /** Arguments of the compiler server itself, before `--wait`. */
    public var serverArguments:Array<String> = [];

    /** The arguments that tell what the project is: class paths, defines, target. Null until the client tells. */
    public var displayArguments:Null<Array<String>> = null;

    /** The folder of the project, null when the client opened none. */
    public var workspacePath:Null<String> = null;

    public var transport:Transport = Auto;

    /** Compiles the project once when the compiler starts, so that the first requests are fast. */
    public var buildCompletionCache:Bool = true;

    public var enableDiagnostics:Bool = true;

    /** How long after the last change of a document its diagnostics are asked, in seconds. */
    public var diagnosticsDelay:Float = 0.4;

    public var maxCompletionItems:Int = 1000;

    /** Packages left out of completion. */
    public var exclude:Array<String> = ['zpp_nape'];

    /** What the compiler server prints of its own work. */
    public var printCompletion:Bool = false;

    public var printReusing:Bool = false;

    public function new() {}

    /** Reads the `initializationOptions` of the client. */
    public function readInitOptions(options:Null<Any>):Void {
        readDisplayServer(Fields.get(options, 'displayServerConfig'));
        final arguments = Fields.strings(options, 'displayArguments');
        if (arguments != null) displayArguments = arguments;
    }

    /** Reads what tells how to run the compiler. Answers whether something changed. */
    public function readDisplayServer(value:Null<Any>):Bool {
        if (value == null) return false;
        var changed = false;
        final path = Fields.string(value, 'path');
        if (path != null && path != haxePath) {
            haxePath = path;
            changed = true;
        }
        final arguments = Fields.strings(value, 'arguments');
        if (arguments != null && arguments.join('\n') != serverArguments.join('\n')) {
            serverArguments = arguments;
            changed = true;
        }
        final print = Fields.get(value, 'print');
        if (print != null) {
            printCompletion = Fields.bool(print, 'completion', printCompletion);
            printReusing = Fields.bool(print, 'reusing', printReusing);
        }
        final wanted = Fields.string(value, 'transport');
        if (wanted != null && wanted != transport && (wanted == Auto || wanted == Stdio || wanted == Socket)) {
            transport = cast wanted;
            changed = true;
        }
        return changed;
    }

    /** Reads the `haxe` section of the settings of the client. */
    public function readSettings(settings:Null<Any>):Void {
        final haxe = Fields.get(settings, 'haxe');
        if (haxe == null) return;
        enableDiagnostics = Fields.bool(haxe, 'enableDiagnostics', enableDiagnostics);
        buildCompletionCache = Fields.bool(haxe, 'buildCompletionCache', buildCompletionCache);
        maxCompletionItems = Fields.int(haxe, 'maxCompletionItems', maxCompletionItems);
        final excluded = Fields.strings(haxe, 'exclude');
        if (excluded != null) exclude = excluded;
    }

}
