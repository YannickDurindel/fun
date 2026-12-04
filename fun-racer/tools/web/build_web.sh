#!/usr/bin/env bash
# Builds the browser version into OUT (default ~/.cache/fun-racer/web-site) from the committed
# files only (a throwaway git worktree of HEAD), so a file that was never committed shows up
# as an error here rather than as a broken page.
# Needs Godot's web_nothreads_release.zip (from the export templates archive) in
# ~/.cache/fun-racer/web-templates/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="$HOME/.cache/fun-racer"
OUT="${1:-$CACHE/web-site}"
TEMPLATE="$CACHE/web-templates/web_nothreads_release.zip"
GODOT="$ROOT/tools/bin/godot"
[[ -f "$TEMPLATE" ]] || { echo "missing $TEMPLATE" >&2; exit 1; }
WORK="$CACHE/web-build"
REPO="$(git -C "$ROOT" rev-parse --show-toplevel)"
PREFIX="$(git -C "$ROOT" rev-parse --show-prefix)"
SRC="$WORK/repo/$PREFIX"
git -C "$REPO" worktree remove --force "$WORK/repo" 2>/dev/null || true
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK/full" "$OUT"
git -C "$REPO" worktree add --quiet --detach "$WORK/repo" HEAD
# Seed the import cache to save time; anything stale or absent is imported again.
[[ -d "$ROOT/.godot" ]] && cp -r "$ROOT/.godot" "$SRC/.godot"
sed -i "s|^custom_template/release=\"web_template.zip\"|custom_template/release=\"$TEMPLATE\"|" "$SRC/export_presets.cfg"
echo "Importing..."
"$GODOT" --headless --path "$SRC" --import >"$WORK/import.log" 2>&1
echo "Exporting..."
"$GODOT" --headless --path "$SRC" --export-release Web "$WORK/full/index.html" >"$WORK/export.log" 2>&1
python3 "$ROOT/tools/web/split_pack.py" "$WORK/full/index.pck" "$SRC" "$WORK"
"$GODOT" --headless --path "$SRC" -s "$ROOT/tools/web/make_packs.gd" -- "$WORK/plan.json" "$OUT"
find "$WORK/full" -maxdepth 1 -type f ! -name index.pck -exec cp {} "$OUT/" \;
# The page shows download progress from the size of the pack it expects.
sed -i "s/\"index.pck\":[0-9]*/\"index.pck\":$(stat -c %s "$OUT/index.pck")/" "$OUT/index.html"
git -C "$REPO" worktree remove --force "$WORK/repo"
rm -rf "$WORK/files" "$WORK/thin"
du -sh "$OUT"; ls -l "$OUT"
