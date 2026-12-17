#!/usr/bin/env bash
# Puts the 3D board into the web build, after `flutter build web`:
#   bash tools/art/board3d/add_to_build.sh [build/web]
#
# On Vercel, append to the project's Build Command:  && bash tools/art/board3d/add_to_build.sh
#
# The board's files are copied into the build rather than kept in Flutter's web/ folder, so git
# holds one copy of the 55 MB of models. Layout in the build:
#   board3d/                   viewer.html, the *.js modules, vendor/ (three.js and its helpers)
#   board3d/models/v1/         the 8 .glb models (49 MB)
#   board3d/models/v1/plaques/ the 30 number plaques (6 MB)
# The models' folder is versioned so browsers can keep them for a year (vercel.json): when a model
# or plaque changes, bump MODELS_VERSION here and in lib/isles_ui/board3d/frame_web.dart.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="${1:-$ROOT/build/web}"
MODELS_VERSION=v1
SRC="$ROOT/tools/art/board3d"
B="$OUT/board3d"
M="$B/models/$MODELS_VERSION"
[ -f "$OUT/index.html" ] || { echo "No web build in $OUT: run flutter build web first" >&2; exit 1; }
rm -rf "$B"
mkdir -p "$M/plaques"
cp "$SRC/viewer.html" "$SRC"/*.js "$B/"
cp -r "$SRC/vendor" "$B/"
cp "$ROOT"/tools/art/out/board3d/web/*.glb "$M/"
cp "$ROOT"/tools/art/out/board3d/plaques/*.png "$M/plaques/"
echo "3D board added to $B ($(du -sh "$B" | cut -f1))"
