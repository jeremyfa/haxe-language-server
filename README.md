# Haxe Language Server

A language server for Haxe, written in Haxe.

This branch (`next`) is a rewrite. The `master` branch is the server of
[vshaxe/haxe-language-server](https://github.com/vshaxe/haxe-language-server), kept as a reference.

What the rewrite is after:

- no dependency on node inside the server. Everything that touches the system goes through
  `hxls.backend`, with one implementation for `sys` targets and one for node;
- usable as a library inside a Haxe program, on a thread of its own or sliced on the caller's loop,
  and as a command over standard input and output;
- targets: C++ (hxcpp) and JavaScript first, C# after;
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

## Build

```
./setup.sh
./haxe build-node.hxml     # bin/server.js
./haxe build-cpp.hxml      # build/cpp/Main
./haxe test-node.hxml
./haxe test-cpp.hxml
```

`./haxe` and `./haxelib` run the compiler of `git/haxe-binary`.
