#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
node Native/export.mjs --check
clang -std=c11 -Wall -Wextra -Werror -c Native/Core/Motion.c -o "$build/motion.o"
clang -std=c11 -Wall -Wextra -Werror Native/Tests/motion.c "$build/motion.o" -o "$build/motion"
"$build/motion"
swiftc -module-cache-path "$build/cache" Native/App/Board.swift Native/Tests/Boards.swift -o "$build/boards"
"$build/boards"
swiftc -module-cache-path "$build/cache" -import-objc-header Native/Core/Motion.h Native/App/Board.swift Native/App/Interaction.swift Native/Tests/Input.swift "$build/motion.o" -o "$build/input"
"$build/input"
swiftc -module-cache-path "$build/cache" Native/App/DigitAtlas.swift Native/Tests/Digits.swift -o "$build/digits"
"$build/digits"
