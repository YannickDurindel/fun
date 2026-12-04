#!/usr/bin/env bash
# Publishes a built web version (tools/web/build_web.sh) to GitHub Pages: the gh-pages branch is
# replaced by a single commit, so old builds do not pile up in the repository.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SITE="${1:-$HOME/.cache/fun-racer/web-site}"
[[ -f "$SITE/index.pck" ]] || { echo "no build in $SITE" >&2; exit 1; }
REMOTE="$(git -C "$ROOT" remote get-url origin)"
TMP="$(mktemp -d "$HOME/.cache/fun-racer/pages.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/fun-racer"
cp -r "$SITE/." "$TMP/fun-racer/"
touch "$TMP/.nojekyll"
echo '<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0; url=fun-racer/"><a href="fun-racer/">Fun Racer</a>' > "$TMP/index.html"
git -C "$TMP" init -q -b gh-pages
git -C "$TMP" config user.name "$(git -C "$ROOT" config user.name)"
git -C "$TMP" config user.email "$(git -C "$ROOT" config user.email)"
git -C "$TMP" add -A
git -C "$TMP" commit -q -m "Fun Racer web build of $(git -C "$ROOT" rev-parse --short HEAD)"
git -C "$TMP" push -f "$REMOTE" gh-pages
