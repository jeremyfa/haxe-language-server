package hxls.core;

import hxls.core.util.Fields;

enum abstract Transport(String) to String {
    /** Standard input and output up to Haxe 4, a socket from Haxe 5. */
    final Auto = 'auto';
    final Stdio = 'stdio';
    final Socket = 'socket';
}

typedef FunctionFormattingConfig = {
    var argumentTypeHints:Bool;
    var returnTypeHint:ReturnTypeHintOption;
    var useArrowSyntax:Bool;
    var placeOpenBraceOnNewLine:Bool;
    var explicitPublic:Bool;
    var explicitPrivate:Bool;
    var explicitNull:Bool;
}

enum abstract ReturnTypeHintOption(String) {
    final Always = "always";
    final Never = "never";
    final NonVoid = "non-void";
}

enum abstract ImportStyle(String) {
    final Module = "module";
    final Type = "type";
}

enum abstract PostfixCompletionLevel(String) {
    final Full = "full";
    final Filtered = "filtered";
    final Off = "off";
}

enum abstract ImportsSortOrderConfig(String) {
    final AllAlphabetical = "all-alphabetical";
    final StdlibThenLibsThenProject = "stdlib -> libs -> project";
    final NonProjectThenProject = "non-project -> project";
}

typedef InlayHintConfig = {
    var variableTypes:Bool;
    var parameterNames:Bool;
    var parameterTypes:Bool;
    var functionReturnTypes:Bool;
    var conditionals:Bool;
}

/** The `haxe` section of the settings of the client: every field is there, with its default when the client said nothing. */
typedef UserConfig = {
    var enableCodeLens:Bool;
    var enableDiagnostics:Bool;
    var enableSignatureHelpDocumentation:Bool;
    var buildCompletionCache:Bool;
    var codeGeneration:{
        var functions:{
            var anonymous:FunctionFormattingConfig;
            var field:FunctionFormattingConfig;
        };
        var imports:{
            var enableAutoImports:Bool;
            var style:ImportStyle;
        };
        var switch_:{
            var parentheses:Bool;
        };
    };
    var exclude:Array<String>;
    var postfixCompletion:{
        var level:PostfixCompletionLevel;
    };
    var importsSortOrder:ImportsSortOrderConfig;
    var maxCompletionItems:Int;
    var renameSourceFolders:Array<String>;
    var inlayHints:InlayHintConfig;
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
    /** The settings of the user, with the defaults where nothing was said. */
    public var user(default, null):UserConfig = defaultUser();

    /** How long after the last change of a document its diagnostics are asked, in seconds. */
    public var diagnosticsDelay:Float = 0.4;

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

    static function defaultUser():UserConfig {
        return {
            enableCodeLens: false,
            enableDiagnostics: true,
            enableSignatureHelpDocumentation: true,
            buildCompletionCache: true,
            codeGeneration: {
                functions: {
                    anonymous: {
                        argumentTypeHints: false,
                        returnTypeHint: Never,
                        useArrowSyntax: true,
                        placeOpenBraceOnNewLine: false,
                        explicitPublic: false,
                        explicitPrivate: false,
                        explicitNull: false
                    },
                    field: {
                        argumentTypeHints: true,
                        returnTypeHint: NonVoid,
                        useArrowSyntax: false,
                        placeOpenBraceOnNewLine: false,
                        explicitPublic: false,
                        explicitPrivate: false,
                        explicitNull: false
                    }
                },
                imports: { style: Type, enableAutoImports: true },
                switch_: { parentheses: false }
            },
            exclude: ['zpp_nape'],
            postfixCompletion: { level: Full },
            importsSortOrder: AllAlphabetical,
            maxCompletionItems: 1000,
            renameSourceFolders: ['src', 'source', 'Source', 'test', 'tests'],
            inlayHints: {
                variableTypes: false,
                parameterNames: false,
                parameterTypes: false,
                functionReturnTypes: false,
                conditionals: false
            }
        };
    }

    /** Reads the `haxe` section of the settings of the client: what it holds goes over the defaults. */
    public function readSettings(settings:Null<Any>):Void {
        final haxe = Fields.get(settings, 'haxe');
        final fresh:Any = defaultUser();
        if (haxe != null) {
            overlay(fresh, haxe);
            // `switch` is a keyword of Haxe: the setting is kept under another name
            final generation = Fields.get(haxe, 'codeGeneration');
            final wanted = Fields.get(generation, 'switch');
            if (wanted != null) overlay(Fields.path(fresh, ['codeGeneration', 'switch_']), wanted);
        }
        user = fresh;
    }

    /** Copies into `target` the fields of `source` it already has, with the same kind of value, going into objects. */
    static function overlay(target:Null<Any>, source:Any):Void {
        if (target == null) return;
        for (name in Reflect.fields(target)) {
            final value:Null<Any> = Reflect.field(source, name);
            if (value == null) continue;
            final current:Null<Any> = Reflect.field(target, name);
            if (Fields.isArray(current)) {
                if (Fields.isArray(value)) Reflect.setField(target, name, value);
            }
            else if (Fields.isString(current)) {
                if (Fields.isString(value)) Reflect.setField(target, name, value);
            }
            else if (Std.isOfType(current, Bool)) {
                if (Std.isOfType(value, Bool)) Reflect.setField(target, name, value);
            }
            else if (Std.isOfType(current, Float)) {
                if (Std.isOfType(value, Float)) Reflect.setField(target, name, value);
            }
            else overlay(current, value);
        }
    }

}
