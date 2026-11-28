#!/bin/bash
# Prepares a fresh checkout: the submodules, and hxcpp known to the local haxelib repository.
set -e
cd "$(dirname "$0")"
git submodule update --init --recursive
mkdir -p .haxelib
./haxelib dev hxcpp git/hxcpp --quiet
echo "Ready. ./haxe build-node.hxml builds bin/server.js, ./haxe build-cpp.hxml builds build/cpp/Main."
