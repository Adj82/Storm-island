#!/usr/bin/env bash
# Refreshes vendor/: the exact versions of three.js and its helpers that the board uses, served
# from the site itself (viewer.html's importmap points here). Needs Node. Run from anywhere:
#   bash tools/art/board3d/vendor.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
( cd "$TMP" && npm init -y >/dev/null && npm install --silent --no-audit --no-fund \
    three@0.170.0 three-mesh-bvh@0.8.3 postprocessing@6.39.6 n8ao@2.1.1 )
rm -rf "$HERE/vendor"
node "$HERE/vendor.mjs" "$TMP/node_modules" "$HERE/vendor"
