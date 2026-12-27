#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
node Native/export.mjs --check
swiftc -module-cache-path "$build/cache" Native/App/Board.swift Native/Tests/Boards.swift -o "$build/boards"
"$build/boards"
swiftc -module-cache-path "$build/cache" Native/App/Board.swift Native/App/Interaction.swift Native/App/GlideDisplay.swift -D DEBUG Native/App/GlideTrace.swift Native/Tests/Input.swift -o "$build/input"
"$build/input"
swiftc -module-cache-path "$build/cache" Native/App/ClueAtlas.swift Native/Tests/Clues.swift -o "$build/clues"
"$build/clues"
