"""Cuts tile art out of a reference picture of the board and fits it to the game's hexes.

    python3 tools/art/ref_tiles.py tools/art/reference/board.jpg [--preview DIR]

The reference shows a pointy-top hex board (rows of 3-4-5-4-3) from a perspective camera.
A homography from board units to picture pixels, fitted to hand-picked hex corners, maps
every pixel of a tile sprite (the game's 33 degree ortho camera, PPU 256) back to the
picture. The picture's number badges are painted over with a nearby patch of the same tile,
and the colours are taken down by the board's daylight lift (board.dart _daylight) so the
tile reads on screen as it does in the picture. Flooded and ash-covered versions are made
from the same art.
"""

import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
S3 = math.sqrt(3)
SQUASH = math.sin(math.radians(33))
W, H_, AX, AY, PPU = 512, 655, 256.0, 358.22, 256

# hex corners in board units (x east, y south) -> picture pixels, read off the reference
CORNERS = [
    ((1.732, -2), (1720, 532)), ((1.732, -1), (1720, 652)), ((2.598, -2.5), (1897, 484)),
    ((3.464, -2), (2075, 532)), ((3.464, -1), (2075, 655)), ((2.598, -0.5), (1897, 710)),
    ((-0.866, 2.5), (1182, 1082)), ((0, 2), (1360, 1025)), ((0.866, 2.5), (1542, 1082)),
]


def hex_centre(q, r):
    return S3 * (q + r / 2), 1.5 * r


# sprite name -> (axial hex in the reference, badge box in picture px, patch shift for the
# badge, patches in sprite px: (x0, y0, x1, y1, dx, dy) fills that box from the art shifted
# by dx, dy (or mirrored, given None), to cover pieces standing on the tile). The art is cut exactly to the hex: nothing
# spills over the tiles behind.
TILES = {
    'fields': ((2, -1), (1846, 592, 1955, 662), (-112, 0), [(400, 400, 490, 520, -150, -20)]),  # 10
    'clay': ((-1, 2), (1306, 1150, 1416, 1225), (0, -72), []),  # 4
    'quarry': ((-1, -1), (768, 592, 876, 661), (0, -75), [(370, 395, 500, 510, None, None)]),  # 12
    'fishery': ((-2, 2), (943, 1150, 1054, 1226), (0, -75), []),  # 5
    'forest': (
        (-1, 0),
        (946, 770, 1056, 842),
        (0, -80),
        [
            (20, 285, 80, 350, 90, -10),  # a flag
            (20, 355, 85, 445, 95, -20),  # a Bunker
            (30, 415, 230, 520, 175, -25),  # a Tunnel
            (400, 195, 490, 295, -120, 30),  # a Bunker
            (425, 280, 490, 415, -105, 0),  # a Tunnel
        ],
    ),  # 2
    'desert': ((1, 0), None, (0, 0), [(25, 240, 125, 335, 300, 15), (25, 380, 215, 505, None, None)]),  # no number
}


def patch(img, box, shift, feather=6):
    x0, y0, x1, y1 = box
    dx, dy = shift
    mask = np.zeros(img.shape[:2], np.float32)
    mask[y0:y1, x0:x1] = 1
    soft = cv2.GaussianBlur(mask, (0, 0), feather)[..., None]
    soft = np.maximum(soft, mask[..., None] * 0.0)
    # no shift: the tile mirrored east to west (a hex is symmetric, so it stays on the tile)
    src = img[:, ::-1] if dx is None else np.roll(img, (-dy, -dx), axis=(0, 1))
    return (img * (1 - soft) + src * soft).astype(np.uint8)


def homography():
    a = []
    for (x, y), (u, v) in CORNERS:
        a += [[x, y, 1, 0, 0, 0, -u * x, -u * y, -u], [0, 0, 0, x, y, 1, -v * x, -v * y, -v]]
    h = np.linalg.svd(np.array(a, float))[2][-1].reshape(3, 3)
    return h / h[2, 2]


def erase_badge(img, box, shift):
    """Covers a number badge with a feathered patch of the tile shifted by [shift], or
    inpaints it where no shift is given."""
    x0, y0, x1, y1 = box
    mask = np.zeros(img.shape[:2], np.uint8)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    cv2.ellipse(mask, (int(cx), int(cy)), (int((x1 - x0) / 2 * 1.08), int((y1 - y0) / 2 * 1.12)), 0, 0, 360, 255, -1)
    if shift == (0, 0):
        return cv2.inpaint(img, mask, 9, cv2.INPAINT_TELEA)
    dx, dy = shift
    patch = np.roll(img, (-dy, -dx), axis=(0, 1))
    soft = cv2.GaussianBlur(cv2.dilate(mask, np.ones((9, 9), np.uint8)), (0, 0), 5).astype(np.float32)[..., None] / 255
    return (img * (1 - soft) + patch * soft).astype(np.uint8)


# colour grades, per palette and tile: (hue band lo, hi on 0-180, hue to pull it towards, how far,
# saturation and brightness in the band), then the whole tile's saturation, brightness, gamma
PALETTES = {
    'reference': {},
    # warm and bright: ripe gold wheat, fresh spring forest, the rest clean and lifted
    'harvest': {
        'fields': ((8, 34), 25, 0.7, 1.35, 1.28, 1.05, 1.08, 0.92),
        'forest': ((30, 95), 52, 0.45, 1.12, 1.45, 1.0, 1.12, 0.85),
        'clay': ((0, 22), 11, 0.3, 1.12, 1.1, 1.0, 1.05, 0.95),
        'quarry': ((0, 180), 0, 0.0, 0.85, 1.12, 1.0, 1.05, 0.92),
        'fishery': ((80, 110), 92, 0.5, 1.2, 1.18, 1.0, 1.05, 0.92),
        'desert': ((0, 180), 0, 0.0, 0.9, 1.08, 1.0, 1.05, 0.95),
    },
    # a painted storybook: saturated, high key, every resource its own strong colour
    'storybook': {
        'fields': ((8, 34), 27, 0.85, 1.6, 1.38, 1.1, 1.1, 0.88),
        'forest': ((30, 95), 55, 0.6, 1.3, 1.6, 1.05, 1.12, 0.82),
        'clay': ((0, 22), 9, 0.5, 1.4, 1.15, 1.1, 1.06, 0.92),
        'quarry': ((0, 180), 0, 0.0, 0.7, 1.18, 1.0, 1.08, 0.88),
        'fishery': ((80, 110), 88, 0.7, 1.45, 1.25, 1.1, 1.06, 0.9),
        'desert': ((0, 180), 0, 0.0, 0.8, 1.12, 1.0, 1.05, 0.92),
    },
    # moonlit: soft and natural, colours kept but calmer, so the dusk scene leads
    'moonlit': {
        'fields': ((8, 34), 23, 0.5, 1.15, 1.18, 0.95, 1.04, 0.95),
        'forest': ((30, 95), 48, 0.35, 0.95, 1.3, 0.95, 1.06, 0.9),
        'clay': ((0, 22), 12, 0.2, 0.95, 1.02, 0.92, 1.0, 1.0),
        'quarry': ((0, 180), 0, 0.0, 0.8, 1.05, 0.95, 1.02, 0.97),
        'fishery': ((80, 110), 96, 0.4, 1.05, 1.1, 0.95, 1.02, 0.96),
        'desert': ((0, 180), 0, 0.0, 0.85, 1.02, 0.95, 1.0, 1.0),
    },
}


def grade(rgb, g):
    if not g:
        return rgb
    (lo, hi), target, pull, bsat, bval, sat, val, gamma = g
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV).astype(np.float32)
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    # a soft band: full inside, fading over 6 hue steps at its ends, and only where there is colour
    edge = np.minimum(np.clip((h - lo) / 6 + 1, 0, 1), np.clip((hi - h) / 6 + 1, 0, 1))
    w = edge * np.clip(s / 60, 0, 1)
    h = h + (target - h) * pull * w
    s = s * (1 + (bsat - 1) * w) * sat
    v = v * (1 + (bval - 1) * w) * val
    v = 255 * (np.clip(v, 0, 255) / 255) ** gamma
    out = cv2.cvtColor(np.dstack([h, np.clip(s, 0, 255), v]).astype(np.uint8), cv2.COLOR_HSV2RGB)
    return out


def undo_daylight(rgb):
    """Inverse of the board's daylight lift (gain 1.4, saturation 1.15, +14), so the art
    shows on screen with the reference's own colours."""
    f = rgb.astype(np.float32)
    f = (f - 14) / 1.4
    lum = f @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    f = lum[..., None] + (f - lum[..., None]) / 1.15
    return np.clip(f, 0, 255).astype(np.uint8)


def hex_mask():
    pts = []
    for a in (-90, -30, 30, 90, 150, 210):
        x, y = math.cos(math.radians(a)), math.sin(math.radians(a))
        pts.append((AX + x * PPU, AY + y * PPU * SQUASH))
    m = np.zeros((H_ * 4, W * 4), np.uint8)
    cv2.fillPoly(m, [np.round(np.array(pts) * 4).astype(np.int32)], 255, lineType=cv2.LINE_AA)
    return cv2.resize(m, (W, H_), interpolation=cv2.INTER_AREA)


# how much of the picture's hex is used: its inside only, so the grooves of the picture's board
# and the edges of the tiles round it (trees leaning over, a neighbour's dirt) stay out
INNER = 0.9


def warp(img, h, centre):
    px, py = np.meshgrid(np.arange(W) + 0.5, np.arange(H_) + 0.5)
    wx = centre[0] + (px - AX) / PPU * INNER
    wy = centre[1] + (py - AY) / (PPU * SQUASH) * INNER
    d = h[2, 0] * wx + h[2, 1] * wy + h[2, 2]
    u = ((h[0, 0] * wx + h[0, 1] * wy + h[0, 2]) / d - 0.5).astype(np.float32)
    v = ((h[1, 0] * wx + h[1, 1] * wy + h[1, 2]) / d - 0.5).astype(np.float32)
    return cv2.remap(img, u, v, cv2.INTER_LANCZOS4, borderMode=cv2.BORDER_REPLICATE)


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


def main():
    args = sys.argv[1:]
    ref = cv2.imread(args[0], cv2.IMREAD_COLOR)  # BGR
    preview = Path(args[args.index('--preview') + 1]) if '--preview' in args else None
    palette = args[args.index('--palette') + 1] if '--palette' in args else 'reference'
    h = homography()
    face = hex_mask()
    manifest_path = ROOT / 'assets/isles/sprites.json'
    manifest = json.loads(manifest_path.read_text())
    for name, (axial, badge, shift, patches) in TILES.items():
        img = erase_badge(ref.copy(), badge, shift) if badge else ref
        tile = warp(img, h, hex_centre(*axial))
        rgb = cv2.cvtColor(tile, cv2.COLOR_BGR2RGB)
        for x0, y0, x1, y1, dx, dy in patches:
            rgb = patch(rgb, (x0, y0, x1, y1), (dx, dy))
        alpha = face
        rgb = grade(rgb, PALETTES[palette].get(name))
        variants = {'normal': rgb, 'flood': flooded(rgb), 'ash': ashen(rgb)}
        for kind, art in variants.items():
            out = np.dstack([undo_daylight(art), alpha])
            path = ROOT / f'assets/isles/tiles/{name}_{kind}.webp'
            cv2.imwrite(str(path), cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA), [cv2.IMWRITE_WEBP_QUALITY, 92])
            manifest[f'{name}_{kind}'] = {
                'ax': AX, 'ay': AY, 'file': f'assets/isles/tiles/{name}_{kind}.webp', 'h': H_, 'ppu': PPU, 'w': W,
            }
            if preview:
                preview.mkdir(parents=True, exist_ok=True)
                cv2.imwrite(str(preview / f'{name}_{kind}.png'), cv2.cvtColor(np.dstack([art, alpha]), cv2.COLOR_RGBA2BGRA))
        print(name, 'done')
    manifest_path.write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')


if __name__ == '__main__':
    main()
