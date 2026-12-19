#!/bin/bash
# The web copies of the board's models: textures down to 1024 px and WebP (about a third of the
# download), geometry and names untouched (the viewer finds parts by name, and track.js reads the
# tiles' own vertex positions). Then the pictures go to web/tex/, each once, for all the models to
# share (share_textures.py). Run after any export; the viewer loads out/board3d/web/ by default.
#   bash tools/art/board3d/compress.sh            (all)     bash tools/art/board3d/compress.sh clay harbour
# Needs Node (fetches @gltf-transform/cli on first use) and Python. Then bump MODELS_VERSION
# (add_to_build.sh, frame_web.dart) so browsers fetch the new models.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/../out/board3d"
mkdir -p web
list=${*:-"forest fields fishing clay quarry desert harbour pieces"}
for t in $list; do
  npx -y @gltf-transform/cli@4 resize "$t.glb" "web/_$t.glb" --width 1024 --height 1024 >/dev/null
  npx -y @gltf-transform/cli@4 webp "web/_$t.glb" "web/$t.glb" --quality 82 | grep -o '→.*' | sed "s/^/$t /"
  rm -f "web/_$t.glb"
done
python "$HERE/share_textures.py" web
