"""Makes the 2D board's tile pictures from the 3D board's tiles.

    node tools/art/board3d/tile_shots.mjs tools/art/out/tile_shots     # the photos (see there)
    python3 tools/art/tile_sprites.py tools/art/out/tile_shots [--preview DIR]

Each 3D tile was photographed from the 2D board's camera (33 degrees, orthographic, 256 px per
unit) over black and over white, at twice the size. Here the two are turned into one picture
with its transparency, cut to what the 2D board shows of a tile (its top face and all that
stands up from it; the stone column under it is left out), scaled down to 512 x 655 and saved
with flooded and ash-covered versions. The board draws these tiles as they are, without its
daylight lift (board.dart), so they show the 3D board's own colours.
"""

import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ref_tiles import ashen, flooded  # noqa: E402  the same flood and ash looks as before

ROOT = Path(__file__).resolve().parents[2]
W, H, AX, AY, PPU, S = 512, 655, 256.0, 358.22, 256, 2
SQUASH = math.sin(math.radians(33))
# 3D tile -> 2D sprite name
NAMES = {'forest': 'forest', 'fields': 'fields', 'fishing': 'fishery', 'clay': 'clay', 'quarry': 'quarry', 'desert': 'desert'}


def keep_mask():
    """The tile's face (the hex) and everything above the line through its centre, at shot size."""
    m = np.zeros((H * S, W * S), np.uint8)
    pts = [(AX + math.cos(math.radians(a)) * PPU, AY + math.sin(math.radians(a)) * PPU * SQUASH)
           for a in (-90, -30, 30, 90, 150, 210)]
    cv2.fillPoly(m, [np.round(np.array(pts) * S * 4).astype(np.int32)], 255, lineType=cv2.LINE_AA, shift=2)
    m[: int(AY * S)] = 255
    return m.astype(np.float32) / 255


def main():
    args = sys.argv[1:]
    shots = Path(args[0])
    preview = Path(args[args.index('--preview') + 1]) if '--preview' in args else None
    keep = keep_mask()
    manifest_path = ROOT / 'assets/isles/sprites.json'
    manifest = json.loads(manifest_path.read_text())
    for tile, name in NAMES.items():
        black = cv2.imread(str(shots / f'{tile}_black.png'), cv2.IMREAD_COLOR)[..., ::-1].astype(np.float32)
        white = cv2.imread(str(shots / f'{tile}_white.png'), cv2.IMREAD_COLOR)[..., ::-1].astype(np.float32)
        # over black: colour x alpha; over white: that + (1 - alpha) x 255
        alpha = np.clip(1 - (white - black).mean(axis=2) / 255, 0, 1) * keep
        pre = np.dstack([black * keep[..., None], alpha * 255])        # premultiplied, for the downscale
        pre = cv2.resize(pre, (W, H), interpolation=cv2.INTER_AREA)
        a = pre[..., 3:] / 255
        rgb = np.clip(pre[..., :3] / np.maximum(a, 1e-4), 0, 255).astype(np.uint8)
        a8 = np.clip(pre[..., 3], 0, 255).astype(np.uint8)
        a8[a8 < 3] = 0
        for kind, art in {'normal': rgb, 'flood': flooded(rgb), 'ash': ashen(rgb)}.items():
            out = np.dstack([art, a8])
            path = ROOT / f'assets/isles/tiles/{name}_{kind}.webp'
            cv2.imwrite(str(path), cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA), [cv2.IMWRITE_WEBP_QUALITY, 92])
            manifest[f'{name}_{kind}'] = {
                'ax': AX, 'ay': AY, 'file': f'assets/isles/tiles/{name}_{kind}.webp', 'h': H, 'ppu': PPU, 'w': W,
            }
            if preview:
                preview.mkdir(parents=True, exist_ok=True)
                cv2.imwrite(str(preview / f'{name}_{kind}.png'), cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA))
        print(name, 'done')
    manifest_path.write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')


if __name__ == '__main__':
    main()
