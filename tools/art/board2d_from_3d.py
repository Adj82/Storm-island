"""Makes the 2D board's pictures from the 3D board: its tiles, coast, sea and the far sea.

    node tools/art/board3d/shots_2d.mjs tools/art/out/shots_2d      # the photos (see there)
    python3 tools/art/board2d_from_3d.py tools/art/out/shots_2d [--preview DIR]

Tiles: each 3D tile was photographed from the 2D board's camera (33 degrees, orthographic, 256 px per
unit) over black and over white, at twice the size. Here the two are turned into one picture
with its transparency, cut to what the 2D board shows of a tile (its top face and all that
stands up from it; the stone column under it is left out), scaled down to 512 x 655 and saved
with flooded and ash-covered versions. The board draws these tiles as they are, without its
daylight lift (board.dart), so they show the 3D board's own colours.

Sea (assets/isles/board/sea.webp, drawn under the tiles): the island's rock sides, piers, surf
and sea stacks in the 3D board's sea, fading out round the island so the backdrop shows beyond.
Backdrop (scenery.webp, MatchBackdrop): the open sea and the far islands under the night haze;
the foam the sea draws round the (hidden) sea stacks is painted out.
"""

import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np


def flooded(rgb):
    """The land drowned: dark storm water over it, the tallest things still showing."""
    f = rgb.astype(np.float32)
    lum = (f @ np.array([0.2126, 0.7152, 0.0722], np.float32))[..., None]
    water = np.array([62, 84, 92], np.float32)  # RGB
    rip = cv2.GaussianBlur(np.random.default_rng(3).normal(0, 1, f.shape[:2]).astype(np.float32), (0, 0), 2.2)
    rip = (rip / (rip.std() + 1e-6))[..., None]
    out = f * 0.38 + water * (0.5 + 0.5 * lum / 255) * 0.62 + rip * 6
    return np.clip(out, 0, 255).astype(np.uint8)


def ashen(rgb):
    """The land under volcanic ash: grey, dark and dusted."""
    f = rgb.astype(np.float32)
    lum = (f @ np.array([0.2126, 0.7152, 0.0722], np.float32))[..., None]
    grey = lum * 0.62 + np.array([20, 17, 15], np.float32)
    dust = cv2.GaussianBlur(np.random.default_rng(5).random(f.shape[:2]).astype(np.float32), (0, 0), 1.2)
    dust = ((dust - dust.mean()) / (dust.std() + 1e-6))[..., None]
    out = grey * 0.85 + f * 0.1 + dust * 9 + 8
    return np.clip(out, 0, 255).astype(np.uint8)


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


def sea(shots):
    """The coast photo with its transparency: whole round the island, nothing far out (by the
    distance on the ground, reaching less far north, where the backdrop's horizon is)."""
    w, h, ax, ay, ppu = 2560, 1664, 1280.0, 896.0, 128
    rgb = cv2.imread(str(shots / 'sea.png'), cv2.IMREAD_COLOR)
    px, py = np.meshgrid(np.arange(w) + 0.5, np.arange(h) + 0.5)
    x = (px - ax) / ppu
    z = (py - ay) / (ppu * SQUASH)
    r = np.hypot(x, np.where(z < 0, z * 1.2, z))
    t = np.clip((r - 7.6) / 2.4, 0, 1)
    alpha = (1 - t * t * (3 - 2 * t)) * 255
    out = np.dstack([rgb, alpha.astype(np.uint8)])
    cv2.imwrite(str(ROOT / 'assets/isles/board/sea.webp'), out, [cv2.IMWRITE_WEBP_QUALITY, 90])
    return {'ax': ax, 'ay': ay, 'file': 'assets/isles/board/sea.webp', 'h': h, 'ppu': ppu, 'w': w}


def backdrop(shots):
    img = cv2.imread(str(shots / 'backdrop.png'), cv2.IMREAD_COLOR)
    b, g, r = [img[..., i].astype(np.int32) for i in range(3)]
    foam = ((b + g + r) > 150) & (b >= r)
    foam[: int(img.shape[0] * 0.3)] = False
    foam = cv2.dilate(foam.astype(np.uint8) * 255, np.ones((7, 7), np.uint8))
    img = cv2.inpaint(img, foam, 9, cv2.INPAINT_TELEA)
    cv2.imwrite(str(ROOT / 'assets/isles/board/scenery.webp'), img, [cv2.IMWRITE_WEBP_QUALITY, 90])


# the pieces' shots (shots_2d.mjs): 1600 px square, 512 px per unit, aimed at (0.2, 0.05, -0.6)
PIECE_AIM, PIECE_PPU, PIECE_SIZE = (0.2, -0.6), 512, 1600
TOP = (0.0, -1.0)                                   # the middle tile's top corner
PIECE_AT = {'passage30': (-0.433, -0.75), 'passage90': (0.866, 0.0), 'passage150': (0.433, -0.75), 'totem': (0.312, -0.18)}


def pieces(shots, manifest, preview=None):
    """Each piece cut out round its board point, at 256 px per unit."""
    names = sorted(p.name[len('piece_'):-len('_black.png')] for p in shots.glob('piece_*_black.png'))
    for name in names:
        black = cv2.imread(str(shots / f'piece_{name}_black.png'), cv2.IMREAD_COLOR)[..., ::-1].astype(np.float32)
        white = cv2.imread(str(shots / f'piece_{name}_white.png'), cv2.IMREAD_COLOR)[..., ::-1].astype(np.float32)
        alpha = np.clip(1 - (white - black).mean(axis=2) / 255, 0, 1)
        alpha[alpha < 0.01] = 0
        x, z = PIECE_AT.get(name.split('_')[0], TOP)
        px = PIECE_SIZE / 2 + (x - PIECE_AIM[0]) * PIECE_PPU
        py = PIECE_SIZE / 2 + ((z - PIECE_AIM[1]) * SQUASH + 0.05 * math.cos(math.radians(33))) * PIECE_PPU
        ys, xs = np.nonzero(alpha)
        x0, x1 = (min(xs.min(), int(px)) - 8) // 2 * 2, (max(xs.max(), int(px)) + 10) // 2 * 2
        y0, y1 = (min(ys.min(), int(py)) - 8) // 2 * 2, (max(ys.max(), int(py)) + 10) // 2 * 2
        pre = np.dstack([black * alpha[..., None], alpha * 255])[y0:y1, x0:x1]   # premultiplied
        pre = cv2.resize(pre, ((x1 - x0) // 2, (y1 - y0) // 2), interpolation=cv2.INTER_AREA)
        a = pre[..., 3:] / 255
        rgb = np.clip(pre[..., :3] / np.maximum(a, 1e-4), 0, 255).astype(np.uint8)
        out = np.dstack([rgb, np.clip(pre[..., 3], 0, 255).astype(np.uint8)])
        path = ROOT / f'assets/isles/pieces/{name}.webp'
        cv2.imwrite(str(path), cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA), [cv2.IMWRITE_WEBP_QUALITY, 92])
        manifest[name] = {'ax': round((px - x0) / 2, 2), 'ay': round((py - y0) / 2, 2), 'file': f'assets/isles/pieces/{name}.webp',
                          'h': out.shape[0], 'ppu': 256, 'w': out.shape[1]}
        if preview:
            cv2.imwrite(str(preview / f'{name}.png'), cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA))
    print(len(names), 'pieces done')


# The number plaques (plaque.py renders, the 3D board's numbers.js): 384 px pictures 0.46 units
# across, drawn 1.9 times that on the whole island (its camera's distance), facing the camera.
PLAQUE_UNITS = 0.46 * 1.9


def plaques(manifest):
    src = ROOT / 'tools/art/out/board3d/plaques'
    dst = ROOT / 'assets/isles/plaques'
    dst.mkdir(exist_ok=True)
    for f in sorted(src.glob('p_*.png')):
        img = cv2.imread(str(f), cv2.IMREAD_UNCHANGED)
        cv2.imwrite(str(dst / f'{f.stem}.webp'), img, [cv2.IMWRITE_WEBP_QUALITY, 92])
        manifest[f.stem] = {'ax': img.shape[1] / 2, 'ay': img.shape[0] / 2, 'file': f'assets/isles/plaques/{f.stem}.webp',
                            'h': img.shape[0], 'ppu': round(img.shape[1] / PLAQUE_UNITS, 3), 'w': img.shape[1]}
    manifest.pop('plaque', None)
    manifest.pop('plaque_hot', None)
    print('plaques done')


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
    manifest['sea'] = sea(shots)
    manifest.pop('ramparts', None)                                  # the 3D island has no walls
    backdrop(shots)
    print('sea and backdrop done')
    pieces(shots, manifest, preview)
    plaques(manifest)
    manifest_path.write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')


if __name__ == '__main__':
    main()
