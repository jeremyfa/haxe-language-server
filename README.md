# Haxe Language Server

A language server for Haxe, written in Haxe.

This branch (`next`) is a rewrite. The `master` branch is the server of
[vshaxe/haxe-language-server](https://github.com/vshaxe/haxe-language-server), kept as a reference.

What the rewrite is after:

- no dependency on node inside the server. Everything that touches the system goes through
  `hxls.backend`, with one implementation for `sys` targets and one for node;
- usable as a library inside a Haxe program, on a thread of its own or sliced on the caller's loop,
  and as a command over standard input and output;
- targets: C++ (hxcpp), JavaScript and C#;
- compilers: Haxe 4.3 and later. A feature that needs something the compiler does not announce is
  turned off;
- a reproducible build: every dependency is a git submodule, no package manager.

## Layout

```
src/jsonrpc          JSON-RPC, whatever carries the messages
src/hxls/core        the server: plain Haxe, one thread, driven by its loop
src/hxls/backend     what the server asks of the system, and its implementations
src/hxls/host        ways to run the server: a command, a thread, slices
test                 tests, the same sources run on node and on C++
git                  dependencies, as submodules
```

## Inside a program

The server is a library: add `src` and the class paths of `common.hxml` to a Haxe program, then pick a host.

- `hxls.host.ThreadHost` (targets with threads): the server on a thread of its own. `send` a message, and
  call `flush` on your thread when `onWake` tells that answers wait.
- `hxls.host.SlicedHost` (JavaScript): the server on your loop. Call `tick` when `onWake` tells there is
  work, and again after the delay it answers.
- `hxls.host.StdioHost`: the server as a process, over standard input and output.

Messages are plain structures of the Language Server Protocol, not JSON text.

The node backend needs no library of externs. It takes the `require` function of node, so a program
that also runs in a browser can hold it and make it only where node is there.

## Packages left out of completion

A project can keep packages out of the completion of names typed on their own (in code, or after
`import` and `using` before any dot), with a define in its arguments or in an hxml file they name:

```
-D toplevel-completion-exclude=clay,backend
```

A type of such a package is still completed once its package is typed (`import clay.`), and hover,
fields after a dot and definition work on it as on any other. The setting `haxe.exclude` of the client
adds to the list. The compiler does the filtering (the `exclude` of its `initialize`), on Haxe 4.3 and 5.

## Semantic tokens and inlay hints

With a compiler that has the methods `display/semanticTokens` and `display/inlayHints` (the 4.3 of
`git/haxe-binary`), the server asks it once for a file what its typed code tells:

- semantic tokens (`textDocument/semanticTokens/full` and `/range`): each name colored by what it is, a
  local, an argument, a field, a method, a type and its kind;
- inlay hints: the types of the locals, what a function returns, the names of the arguments the values
  of a call are given to.

With another compiler there are no semantic tokens, and each inlay hint is one hover, as in the
original server.

## Build

```
./setup.sh
./haxe build-node.hxml     # bin/server.js
./haxe build-cpp.hxml      # build/cpp/Main
./haxe test-node.hxml
./haxe test-cpp.hxml

# C#: the compiler writes a project, .NET builds and runs it
./haxe test-cs.hxml
dotnet build build/test-cs/Project.csproj -c Release
dotnet build/test-cs/bin/Release/net8.0/Project.dll
```

The tests of the whole run a real compiler: the one of `git/haxe-binary`, or the one `HXLS_TEST_HAXE`
names. `HXLS_TEST_ONLY` takes a pattern of test names, `HXLS_TRACE=1` prints what is asked to the
compiler and what it answers.

`./haxe` and `./haxelib` run the compiler of `git/haxe-binary`.
