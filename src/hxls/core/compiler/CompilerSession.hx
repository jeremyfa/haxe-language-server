package hxls.core.compiler;

import haxe.display.Protocol;
import hxls.backend.Backend;
import hxls.core.util.Fields;
import jsonrpc.CancellationToken;

/** Which request goes first when several wait: the compiler takes one at a time. */
enum abstract Priority(Int) to Int {
    /** What the session itself asks when it starts. */
    final Startup = 0;

    /** What someone is waiting for while typing: completion, signature. */
    final Interactive = 1;
    final Normal = 2;

    /** What nobody waits for: diagnostics. */
    final Background = 3;

    /** The first compilation that fills the cache. */
    final Idle = 4;
}

enum SessionState {
    Stopped;
    Starting;
    Ready;
    Failed(message:String);
}

class CompilerError {

    public final message:String;

    /** The request was cancelled, or dropped because the compiler stopped: nothing is wrong with it. */
    public final cancelled:Bool;

    public function new(message:String, cancelled:Bool = false) {
        this.message = message;
        this.cancelled = cancelled;
    }

    public function toString():String {
        return message;
    }

}

typedef RequestOptions = {
    var ?token:CancellationToken;
    var ?priority:Priority;

    /** What stands for the standard input of the compiler. */
    var ?stdin:String;

    /**
     * The file the request gives the text of, with a number that changes
     * with that text. The compiler keeps what it typed of a file: it is
     * told to forget it before a request that comes with another text.
     */
    var ?file:FileRevision;

    /**
     * The compiler gives the request up when another one comes (a check of
     * the whole project with a compiler that keeps dependents): a request
     * that is not idle is sent right behind it, and it is rejected with
     * `Interrupted` when the compiler gave it up.
     */
    var ?interruptible:Bool;

    /** The line of `file` the request is about, from 1, told when the request is traced. */
    var ?line:Int;
}

typedef FileRevision = {
    var path:String;
    var revision:Int;
}

private class Request {

    public final label:String;

    public final args:Array<String>;

    public final stdin:Null<String>;

    public final priority:Priority;

    public final resolve:(data:String) -> Void;

    public final reject:(error:CompilerError) -> Void;

    public var done:Bool = false;

    public var file:Null<FileRevision> = null;

    public var interruptible:Bool = false;

    /** The line of the file the request is about, from 1, or 0. */
    public var line:Int = 0;

    /** When it was sent to the compiler, from `backend.now()`, or -1. */
    public var sentAt:Float = -1;

    public function new(label:String, args:Array<String>, stdin:Null<String>, priority:Priority, resolve:(data:String) -> Void,
            reject:(error:CompilerError) -> Void) {
        this.label = label;
        this.args = args;
        this.stdin = stdin;
        this.priority = priority;
        this.resolve = resolve;
        this.reject = reject;
    }

}

/**
 * A compiler server and the conversation with it: started, asked one
 * request at a time, restarted when it ends by itself.
 */
class CompilerSession {

    public static inline final MAX_CRASHES:Int = 3;

    final backend:Backend;

    final loop:Loop;

    final config:Config;

    public var state(default, null):SessionState = Stopped;

    /** The version the compiler tells, or 0.0.0 before it is known. */
    public var major(default, null):Int = 0;

    public var minor(default, null):Int = 0;

    public var patch(default, null):Int = 0;

    public var versionText(default, null):String = '';

    /** The methods the compiler answers, as it told. */
    var methods:Array<String> = [];

    /** Whether the cache was filled, or is not going to be. */
    public var cacheBuilt(default, null):Bool = false;

    /**
     * What kept the project from being read at all, when the build of the
     * cache failed for a reason that is not in a source file: a library that
     * is not installed, an argument the compiler does not take. Nothing the
     * compiler is asked about the project answers until it is fixed. Null
     * otherwise, errors in the code included: those are told as diagnostics.
     */
    public var cacheProblem(default, null):Null<String> = null;

    /**
     * The first line of what the compiler said about a place in a source
     * file (`File.hx:12: characters 4-9 : ...`), when the build of the cache
     * failed because of the code: the compiler holds nothing of the project
     * until it is fixed. Null otherwise.
     */
    public var cacheError(default, null):Null<String> = null;

    /** Whether the last build of the cache failed: it is tried again by `retryCache`. */
    public var cacheFailed(default, null):Bool = false;

    public var onStateChange:Array<() -> Void> = [];

    /** A piece of work of the session starts (`title`) or ends (null): for a progress shown to the user. */
    public var onProgress:(title:Null<String>) -> Void = _ -> {};

    /** Something for the log. */
    /** A line for the log of the client, with its level: 1 for an error, 2 a warning, 3 an information, 4 a plain line. */
    public var onLog:(text:String, level:Int) -> Void = (_, _) -> {};

    /**
     * Told of each request the compiler answered, when set: what was asked,
     * the file and the line it is about (or null and 0), how long it took,
     * and whether it failed. Requests that only make the compiler forget a
     * file are left out.
     */
    public var onRequestDone:Null<(label:String, path:Null<String>, line:Int, seconds:Float, failed:Bool) -> Void> = null;

    /** Something the user has to see. */
    public var onProblem:(message:String) -> Void = _ -> {};

    var connection:Null<CompilerConnection> = null;

    var open:Bool = false;

    final queue:Array<Request> = [];

    var current:Null<Request> = null;

    /** Sent while `current`, interruptible, was still running: answered after it (see `RequestOptions.interruptible`). */
    var next:Null<Request> = null;

    /** Raised at each start, so that what comes back from an older one is ignored. */
    var generation:Int = 0;

    var crashes:Int = 0;

    var readyAt:Float = -1;

    var nextId:Int = 1;

    /** The revision of each file the compiler was last asked about with its text. */
    final seen:Map<String, Int> = new Map();

    public function new(backend:Backend, loop:Loop, config:Config) {
        this.backend = backend;
        this.loop = loop;
        this.config = config;
    }

    public inline function isReady():Bool {
        return state == Ready;
    }

    /** Nothing is asked of the compiler, nor waits to be. */
    public function idle():Bool {
        return current == null && next == null && queue.length == 0;
    }

    /** Whether the compiler answers this method. */
    public function supports(method:String):Bool {
        return methods.contains(method);
    }

    function setState(next:SessionState):Void {
        state = next;
        for (listener in onStateChange.copy()) listener();
    }

    /** Starts the compiler, ending the one that runs. */
    public function start():Void {
        stop();
        final started = ++generation;
        setState(Starting);
        checkVersion(started, () -> readHxmlFiles(started, () -> connect(started)));
    }

    /** Ends the compiler. What was asked and not answered is told cancelled. */
    public function stop():Void {
        generation++;
        final running = connection;
        connection = null;
        open = false;
        if (running != null) running.kill();
        onProgress(null);
        dropRequests('The compiler was stopped');
        methods = [];
        cacheBuilt = false;
        cacheProblem = null;
        cacheError = null;
        cacheFailed = false;
        seen.clear();
        if (state != Stopped) setState(Stopped);
    }

    public function restart(reason:String):Void {
        onLog('The compiler is restarted: $reason', 4);
        crashes = 0;
        start();
    }

    function dropRequests(reason:String):Void {
        final dropped = queue.copy();
        queue.resize(0);
        final flying = current;
        final behind = next;
        current = null;
        next = null;
        if (behind != null) dropped.unshift(behind);
        if (flying != null) dropped.unshift(flying);
        for (request in dropped) {
            if (request.done) continue;
            request.done = true;
            request.reject(new CompilerError(reason, true));
        }
    }

    function fail(message:String):Void {
        final running = connection;
        connection = null;
        open = false;
        if (running != null) running.kill();
        onProgress(null);
        dropRequests(message);
        onLog(message, 1);
        setState(Failed(message));
        onProblem(message);
    }

    function checkVersion(started:Int, then:() -> Void):Void {
        final out = new StringBuf();
        final err = new StringBuf();
        var problem:Null<String> = null;
        backend.processes.start(config.haxePath, ['-version'], {
            onStdout: data -> out.add(data.toString()),
            onStderr: data -> err.add(data.toString()),
            onError: message -> problem = message,
            onExit: code -> {
                if (started != generation) return;
                if (problem != null) {
                    fail(config.haxePath == 'haxe' ? 'Haxe was not found in the PATH. Is it installed?' : 'The Haxe compiler could not be started: ${config.haxePath}');
                    return;
                }
                // Haxe 4.0 and before print their version on the standard error
                var text = StringTools.trim(out.toString());
                if (text == '') text = StringTools.trim(err.toString());
                final version = ~/(\d+)\.(\d+)\.(\d+)/;
                if (code != 0 || !version.match(text)) {
                    fail('The version of the Haxe compiler could not be read' + (text != '' ? ': $text' : ''));
                    return;
                }
                versionText = text;
                major = parse(version.matched(1));
                minor = parse(version.matched(2));
                patch = parse(version.matched(3));
                if (major < 4 || (major == 4 && minor < 3)) {
                    fail('Haxe $text is too old: this server needs Haxe 4.3 or later');
                    return;
                }
                then();
            }
        });
    }

    /**
     * Reads the hxml files the display arguments name (and the ones
     * those name), for what the server itself takes from them: the
     * packages left out of the completion of names.
     */
    function readHxmlFiles(started:Int, then:() -> Void):Void {
        config.excludedByHxml = [];
        hxmlArguments = [];
        final arguments = config.displayArguments;
        final seen:Map<String, Bool> = new Map();
        final waiting:Array<String> = [];
        final add = (names:Array<String>, folder:Null<String>) -> {
            for (name in names) {
                if (!StringTools.endsWith(name.toLowerCase(), '.hxml')) continue;
                final path = haxe.io.Path.isAbsolute(name) || folder == null ? name : haxe.io.Path.join([folder, name]);
                if (seen.exists(path)) continue;
                seen.set(path, true);
                waiting.push(path);
            }
        };
        if (arguments != null) add(arguments, config.workspacePath);
        var next:() -> Void = () -> {};
        next = () -> {
            if (started != generation) return;
            final path = waiting.shift();
            // A limit, against files that name each other without end
            if (path == null || Lambda.count(seen) > 64) {
                then();
                return;
            }
            backend.fileSystem.readText(path, text -> {
                if (started != generation) return;
                if (text != null) {
                    final found = Config.hxmlArguments(text);
                    for (argument in found) hxmlArguments.push(argument);
                    for (pack in Config.excludedIn(found)) if (!config.excludedByHxml.contains(pack)) config.excludedByHxml.push(pack);
                    // An hxml file named in another one is looked for from the folder of the project, as the compiler does
                    add(found, config.workspacePath);
                }
                next();
            });
        };
        next();
    }

    /** What the hxml files of the display arguments hold, read at the start (`readHxmlFiles`). */
    public var hxmlArguments(default, null):Array<String> = [];

    static function parse(text:String):Int {
        final value = Std.parseInt(text);
        return value != null ? value : 0;
    }

    function connect(started:Int):Void {
        final useSocket = switch config.transport {
            case Stdio: false;
            case Socket: true;
            // Haxe 5 has nothing else. Before it, a compiler asked over its standard input does all of its upkeep
            // (collecting its memory, most of all) in one go between two requests, a second on a large project:
            // over a socket it does it by slices, and answers a request that comes meanwhile
            case _: true;
        }
        onLog('Starting Haxe $versionText (${config.haxePath}) over ' + (useSocket ? 'a socket' : 'standard input and output'), 4);
        connection = new CompilerConnection(backend, config.haxePath, config.serverArguments, useSocket, {
            onOpen: () -> {
                // The connection may open before its constructor returns
                loop.post(() -> {
                    if (started != generation) return;
                    open = true;
                    initialize(started);
                    pump();
                });
            },
            onMessage: message -> if (started == generation) answered(message),
            onLog: text -> if (started == generation) onLog(text, 4),
            onExit: reason -> if (started == generation) exited(reason)
        });
    }

    function initialize(started:Int):Void {
        final then = () -> {
            if (started != generation) return;
            readyAt = backend.now();
            // Known before the state is told: without a cache to build, the session is ready at once
            cacheBuilt = !config.user.buildCompletionCache || config.displayArguments == null;
            setState(Ready);
            buildCache(started);
            pump();
        };
        call(new HaxeRequestMethod<Any, Response<Any>>('initialize'), {
            supportsResolve: true,
            exclude: config.excludedPackages(),
            maxCompletionItems: config.user.maxCompletionItems
        }, { priority: Startup }, result -> {
            if (started != generation) return;
            final told = Fields.strings(result, 'methods');
            methods = told != null ? told : [];
            call(new HaxeRequestMethod<Any, Response<Any>>('server/configure'), {
                noModuleChecks: true,
                print: { completion: config.printCompletion, reusing: config.printReusing },
                legacyCompletion: false
            }, { priority: Startup }, _ -> then(), error -> {
                if (!error.cancelled) onLog('server/configure failed: ${error.message}', 2);
                then();
            });
        }, error -> {
            if (started != generation || error.cancelled) return;
            fail('The Haxe compiler did not answer as a server: ${error.message}');
        });
    }

    /** Compiles the project once without writing anything, so that the compiler holds its types. */
    function buildCache(started:Int):Void {
        final display = config.displayArguments;
        if (cacheBuilt || display == null) return;
        onProgress('Building Cache');
        final since = backend.now();
        onLog('Reading the project', 4);
        var args = cwdArguments().concat(['--no-output', '--each', '--no-output']);
        if (major < 5) args = args.concat(['-D', 'message.no-color']);
        final done = () -> {
            if (started != generation) return;
            cacheBuilt = true;
            onProgress(null);
            for (listener in onStateChange.copy()) listener();
        };
        run('cache build', args.concat(display), { priority: Idle }, _ -> {
            if (started != generation) return;
            onLog('The project was read in ' + seconds(backend.now() - since), 3);
            if (!supports('server/readClassPaths')) {
                done();
                return;
            }
            onProgress('Parsing Classpaths');
            call(new HaxeRequestMethod<Any, Response<Any>>('server/readClassPaths'), null, { priority: Idle }, _ -> done(), _ -> done());
        }, error -> {
            if (!error.cancelled) {
                if (started == generation) {
                    cacheProblem = projectProblem(error.message);
                    final located = cacheProblem == null ? codeProblem(error.message) : null;
                    // An error of the code fails the build of the cache, not what the requests type: only one that stops
                    // the macros that read the project keeps it from being read
                    cacheError = located != null && stopsReading(error.message, located, display.concat(hxmlArguments)) ? located : null;
                    cacheFailed = true;
                }
                if (cacheProblem != null || cacheError != null || started != generation)
                    onLog('The project could not be read, it is read again when a file is saved:\n${error.message}', 2);
                else
                    onLog('The project was read in ' + seconds(backend.now() - since) + ', with errors in its code', 3);
            }
            done();
        });
    }

    /**
     * Builds the cache again after it failed: a file was saved (`saved`, its
     * path), the error may be fixed. The compiler forgets that file first,
     * since a file written twice in the same second looks unchanged to it.
     * Nothing is done while the cache is fine or being built.
     */
    public function retryCache(?saved:String):Void {
        if (!cacheFailed || !cacheBuilt || state != Ready) return;
        if (saved != null) forget(saved);
        cacheFailed = false;
        cacheBuilt = false;
        cacheProblem = null;
        cacheError = null;
        for (listener in onStateChange.copy()) listener();
        buildCache(generation);
    }

    /**
     * Whether an error stops the macros the project is read with: one of an
     * init macro (in the file of a class named by a `--macro` argument), or
     * one a build macro failed on (the compiler then adds `Build failure`).
     * Any other error of the code leaves the project readable.
     */
    public static function stopsReading(message:String, located:String, arguments:Array<String>):Bool {
        if (message.indexOf(': Build failure') != -1) return true;
        final file = ~/^(.*?\.hx):[0-9]+:/;
        if (!file.match(located)) return false;
        final module = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(file.matched(1)));
        for (i in 0...arguments.length - 1) {
            if (arguments[i] != '--macro') continue;
            // `Boom.init()` or `pack.Boom.init()`: the class is the part before the call
            final call = arguments[i + 1];
            final paren = call.indexOf('(');
            final path = (paren == -1 ? call : call.substr(0, paren)).split('.');
            if (path.length >= 2 && path[path.length - 2] == module) return true;
        }
        return false;
    }

    /** The first line of what the compiler said that is about a place in a source file, or null. */
    public static function codeProblem(message:String):Null<String> {
        final located = ~/\.hx:[0-9]+:/;
        for (line in message.split('\n')) {
            final text = StringTools.trim(line);
            if (located.match(text)) return text;
        }
        return null;
    }

    /**
     * The first line of what the compiler said, when none of it is about a
     * place in a source file (`File.hx:12: ...`): a problem with the project
     * itself, not with its code.
     */
    public static function projectProblem(message:String):Null<String> {
        final located = ~/\.hx:[0-9]+:/;
        var first:Null<String> = null;
        for (line in message.split('\n')) {
            final text = StringTools.trim(line);
            if (text == '') continue;
            if (located.match(text)) return null;
            if (first == null) first = text;
        }
        return first;
    }

    function cwdArguments():Array<String> {
        final cwd = config.workspacePath;
        return cwd != null ? ['--cwd', cwd] : [];
    }

    function exited(reason:String):Void {
        final running = connection;
        final words = running != null ? StringTools.trim(running.lastErrorOutput()) : '';
        connection = null;
        open = false;
        onProgress(null);
        dropRequests(reason);
        // A compiler that ran for a while before it ended is not one that keeps failing
        if (readyAt >= 0 && backend.now() - readyAt > 60) crashes = 0;
        readyAt = -1;
        crashes++;
        if (crashes < MAX_CRASHES) {
            onLog('$reason. It is started again.' + (words != '' ? '\n$words' : ''), 1);
            start();
            return;
        }
        final option = ~/unknown option [`'](.*?)'/;
        final message = option.match(words) ? 'The Haxe compiler does not know the argument \'${option.matched(1)}\'. Check the arguments it is started with.'
            : 'The Haxe compiler keeps ending by itself' + (words != '' ? ':\n$words' : '');
        setState(Failed(message));
        onProblem(message);
    }

    /**
     * Asks the compiler with plain arguments. `resolve` gets what it
     * answered, `reject` what it complained of, or a cancellation.
     */
    public function run(label:String, args:Array<String>, ?options:RequestOptions, resolve:(data:String) -> Void, reject:(error:CompilerError) -> Void):Void {
        final token = options != null ? options.token : null;
        final wanted = options != null ? options.priority : null;
        final priority:Priority = wanted != null ? wanted : Normal;
        if (token != null && token.canceled) {
            reject(new CompilerError('Cancelled', true));
            return;
        }
        switch state {
            case Stopped:
                reject(new CompilerError('The compiler is not running', true));
                return;
            case Failed(message):
                reject(new CompilerError(message));
                return;
            case _:
        }
        final stdin = options != null ? options.stdin : null;
        final request = new Request(label, stdin != null ? args.concat(['-D', 'display-stdin']) : args, stdin, priority, resolve, reject);
        if (options != null) {
            request.file = options.file;
            request.interruptible = options.interruptible == true;
            if (options.line != null) request.line = options.line;
        }
        if (token != null) {
            token.onCancel(() -> {
                if (request.done) return;
                // One that the compiler is working on stays the current one until it answers: nothing stops it
                request.done = true;
                queue.remove(request);
                request.reject(new CompilerError('Cancelled', true));
            });
        }
        // After the ones of the same priority, before the ones that can wait longer
        var at = queue.length;
        for (i in 0...queue.length) {
            if ((queue[i].priority : Int) > (priority : Int)) {
                at = i;
                break;
            }
        }
        queue.insert(at, request);
        pump();
    }

    function pump():Void {
        final connection = this.connection;
        if (connection == null || !open || queue.length == 0) return;
        if (current != null) {
            // A request that gives way: one that is not idle is sent behind it, the compiler sees it coming, stops,
            // and answers both in turn
            final flying = current;
            if (!flying.interruptible || next != null || state != Ready || queue[0].priority == Idle) return;
            final request = take();
            if (request == null) return;
            next = request;
            send(connection, request);
            return;
        }
        // Until the compiler is set up, only the session talks to it
        if (state != Ready && queue[0].priority != Startup) return;
        final request = take();
        if (request == null) return;
        current = request;
        send(connection, request);
    }

    /** The first request of the queue, or the one that makes the compiler forget a file it comes with another text of. */
    function take():Null<Request> {
        var request = queue.shift();
        if (request == null) return null;
        final file = request.file;
        if (file != null && seen.get(file.path) != file.revision) {
            seen.set(file.path, file.revision);
            if (supports('server/invalidate')) {
                // The request waits one more turn, behind the one that makes the compiler forget the file
                queue.unshift(request);
                request = new Request('server/invalidate', methodArguments('server/invalidate', { file: file.path }), null, Startup, _ -> {}, _ -> {});
            }
        }
        return request;
    }

    function send(connection:CompilerConnection, request:Request):Void {
        request.sentAt = backend.now();
        if (backend.env('HXLS_TRACE') != null) backend.log('-> ' + request.args.join(' ').substr(0, 500));
        connection.send(CompilerFraming.encode(request.args, request.stdin));
    }

    function answered(message:String):Void {
        final request = current;
        current = next;
        next = null;
        if (backend.env('HXLS_TRACE') != null) backend.log('<- ' + message.substr(0, 500));
        if (request != null && !request.done) {
            request.done = true;
            final data = new StringBuf();
            var failed = false;
            for (line in message.split('\n')) {
                switch StringTools.fastCodeAt(line, 0) {
                    case 1:
                        onLog('Haxe print:\n' + StringTools.replace(line.substr(1), '\x01', '\n'), 4);
                    case 2:
                        failed = true;
                    case _:
                        data.add(line);
                        data.addChar('\n'.code);
                }
            }
            final text = StringTools.trim(data.toString());
            final told = onRequestDone;
            if (told != null && request.label != 'server/invalidate' && request.sentAt >= 0) {
                final file = request.file;
                told(request.label, file != null ? file.path : null, request.line, backend.now() - request.sentAt, failed);
            }
            try {
                if (failed) request.reject(new CompilerError(text));
                else request.resolve(text);
            }
            catch (e:haxe.Exception) {
                backend.log('The answer to ${request.label} could not be handled: ${e.message}\n${e.stack}');
            }
        }
        pump();
    }

    /** The arguments every request about the code of the project starts with. */
    public function displayArguments():Array<String> {
        var args = cwdArguments().concat(['--no-output']);
        if (major < 5) args = args.concat(['-D', 'display-details']);
        final display = config.displayArguments;
        if (display != null) args = args.concat(display);
        return args;
    }

    /**
     * Calls a method of the display protocol of the compiler. `reject`
     * gets the first error the compiler told, in words.
     */
    public function call<P, R>(method:HaxeRequestMethod<P, Response<R>>, params:Null<P>, ?options:RequestOptions, resolve:(result:R) -> Void,
            reject:(error:CompilerError) -> Void):Void {
        final name:String = method;
        run(name, methodArguments(name, params), withLine(options, params), data -> {
            if (data == '') {
                // A compiler that has nothing to tell answers nothing at all
                final nothing:Any = name == 'display/diagnostics' ? ([] : Array<Any>) : null;
                resolve(nothing);
                return;
            }
            var parsed:Null<Any> = null;
            try {
                parsed = haxe.Json.parse(data);
            }
            catch (e:haxe.Exception) {
                reject(new CompilerError('The compiler answered something that is not JSON: $data'));
                return;
            }
            final error = Fields.get(parsed, 'error');
            if (error != null) {
                reject(new CompilerError(errorMessage(error)));
                return;
            }
            resolve(Fields.path(parsed, ['result', 'result']));
        }, error -> {
            if (error.cancelled) {
                reject(error);
                return;
            }
            // An error may be the JSON of a response, or plain words (HaxeFoundation/haxe#7955)
            var parsed:Null<Any> = null;
            try {
                parsed = haxe.Json.parse(error.message);
            }
            catch (e:haxe.Exception) {}
            final told = Fields.get(parsed, 'error');
            reject(told != null ? new CompilerError(errorMessage(told)) : error);
        });
    }

    /** Forgets what was asked about a file, and makes the compiler forget what it typed of it. */
    public function forget(path:String):Void {
        seen.remove(path);
        if (!isReady() || !supports('server/invalidate')) return;
        call(new HaxeRequestMethod<Any, Response<Any>>('server/invalidate'), { file: path }, _ -> {}, _ -> {});
    }

    /** A duration as the log tells it: `0.06 s`, `8.1 s`. */
    public static function seconds(value:Float):String {
        final digits = value < 1 ? 100 : 10;
        return Std.string(Math.round(value * digits) / digits) + ' s';
    }

    /**
     * The options of a request, with the line its offset is at in the text
     * of the file it comes with (in its parameters or as the standard input):
     * the trace of the requests tells it. They are left as they are when
     * there is no text or no offset.
     */
    static function withLine(options:Null<RequestOptions>, params:Null<Any>):Null<RequestOptions> {
        if (params == null) return options;
        final offset = Fields.int(params, 'offset', -1);
        if (offset < 0) return options;
        final contents = Fields.string(params, 'contents');
        final text:Null<String> = contents != null ? contents : (options != null ? options.stdin : null);
        if (text == null) return options;
        var line = 1;
        final end = offset < text.length ? offset : text.length;
        for (i in 0...end) if (StringTools.fastCodeAt(text, i) == '\n'.code) line++;
        if (options == null) return { line: line };
        return {
            token: options.token,
            priority: options.priority,
            stdin: options.stdin,
            file: options.file,
            interruptible: options.interruptible,
            line: line
        };
    }

    function methodArguments(name:String, params:Null<Any>):Array<String> {
        final message:{jsonrpc:String, id:Int, method:String, ?params:Any} = { jsonrpc: '2.0', id: nextId++, method: name };
        if (params != null) message.params = params;
        final about = StringTools.startsWith(name, 'display/') || name == 'server/readClassPaths';
        return (about ? displayArguments() : []).concat(['--display', haxe.Json.stringify(message)]);
    }

    static function errorMessage(error:Any):String {
        final data = Fields.array(error, 'data');
        if (data != null && data.length > 0) {
            final first = Fields.string(data[0], 'message');
            if (first != null) return first;
            // (a word alone: `Interrupted`, for a check that gave way)
            final word = Fields.asString(data[0]);
            if (word != null) return word;
        }
        final message = Fields.string(error, 'message');
        return message != null ? message : 'Unknown error';
    }

}
