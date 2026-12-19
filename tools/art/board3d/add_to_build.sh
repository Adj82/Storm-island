#!/usr/bin/env bash
# Puts the 3D board into the web build, after `flutter build web`:
#   bash tools/art/board3d/add_to_build.sh [build/web]
#
# On Vercel, append to the project's Build Command:  && bash tools/art/board3d/add_to_build.sh
#
# The board's files are copied into the build rather than kept in Flutter's web/ folder, so git
# holds one copy of the 34 MB of models. Layout in the build:
#   board3d/                   viewer.html, the *.js modules, vendor/ (three.js and its helpers)
#   board3d/models/v2/         the 8 .glb models (23 MB; the server sends them brotli'd, about 8)
#   board3d/models/v2/tex/     the pictures the models share, each once (11 MB: share_textures.py)
#   board3d/models/v2/files.txt  the two above, for the app to prefetch (frame_web.dart)
# The number plaques are the app's own WebP copies (assets/isles/plaques), not copied here.
# The models' folder is versioned so browsers can keep them for a year (vercel.json): when a model
# changes, bump MODELS_VERSION here and in lib/isles_ui/board3d/frame_web.dart.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="${1:-$ROOT/build/web}"
MODELS_VERSION=v2
SRC="$ROOT/tools/art/board3d"
B="$OUT/board3d"
M="$B/models/$MODELS_VERSION"
[ -f "$OUT/index.html" ] || { echo "No web build in $OUT: run flutter build web first" >&2; exit 1; }
rm -rf "$B"
mkdir -p "$M/tex"
cp "$SRC/viewer.html" "$SRC"/*.js "$B/"
cp -r "$SRC/vendor" "$B/"
cp "$ROOT"/tools/art/out/board3d/web/*.glb "$M/"
cp "$ROOT"/tools/art/out/board3d/web/tex/* "$M/tex/"
(cd "$M" && ls *.glb tex/*) > "$M/files.txt"
echo "3D board added to $B ($(du -sh "$B" | cut -f1))"
