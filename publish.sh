#!/bin/sh
# Publish the tested docs tree from the remote main branch. No force pushes.
set -eu
cd "$(dirname "$0")"
git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main refs/heads/gh-pages:refs/remotes/origin/gh-pages
src=$(git rev-parse origin/main)
prev=$(git rev-parse origin/gh-pages)
tree=$(git rev-parse "$src:docs")
if [ "$tree" = "$(git rev-parse "$prev^{tree}")" ]; then
  echo "The published files already match main."
  exit 0
fi
if [ "$(git write-tree)" != "$(git rev-parse "$src^{tree}")" ] || ! git diff --quiet; then
  echo "Local files differ from origin/main. Commit and push your changes before publishing." >&2
  exit 1
fi
node test.mjs
node interaction-test.mjs
set -- -p "$prev"
if [ "$src" != "$prev" ]; then
  set -- "$@" -p "$src"
fi
release=$(git commit-tree "$tree" "$@" -m "Publish Logihedron from $src")
git push origin "$release:refs/heads/gh-pages"
