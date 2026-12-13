"""Cuts tile art out of a reference picture of the board and fits it to the game's hexes.

    python3 tools/art/ref_tiles.py tools/art/reference/board.jpg [--preview DIR]

The reference shows a pointy-top hex board (rows of 3-4-5-4-3) from a perspective camera.
A homography from board units to picture pixels, fitted to hand-picked hex corners, maps
every pixel of a tile sprite (the game's 38 degree ortho camera, PPU 256) back to the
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
SQUASH = math.sin(math.radians(38))
W, H_, AX, AY, PPU = 512, 655, 256.0, 358.22, 256

# hex corners in board units (x east, y south) -> picture pixels, read off the reference
CORNERS = [
    ((1.732, -2), (1720, 532)), ((1.732, -1), (1720, 652)), ((2.598, -2.5), (1897, 484)),
    ((3.464, -2), (2075, 532)), ((3.464, -1), (2075, 655)), ((2.598, -0.5), (1897, 710)),
    ((-0.866, 2.5), (1182, 1082)), ((0, 2), (1360, 1025)), ((0.866, 2.5), (1542, 1082)),
]


def hex_centre(q, r):
    return S3 * (q + r / 2), 1.5 * r


def _hsv(rgb):
    return cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV).astype(np.int16)


# what may stand up past a tile's northern edges (it is kept there; the ground of the tiles
# behind is not): HSV hue 0-180, saturation and value 0-255
def _trees(rgb):
    h, s, v = np.moveaxis(_hsv(rgb), 2, 0)
    return (h > 35) & (h < 95) & (s > 60) & (v < 150)


def _rock(rgb):
    h, s, v = np.moveaxis(_hsv(rgb), 2, 0)
    return (s < 55) & (v > 60)


def _wheat(rgb):
    h, s, v = np.moveaxis(_hsv(rgb), 2, 0)
    return (h > 10) & (h < 30) & (s > 90) & (v > 110)


# sprite name -> (axial hex in the reference, badge box in picture px, patch shift for the
# badge, what may rise past the northern edges, patches in sprite px: (x0, y0, x1, y1, dx, dy)
# fills that box from the art shifted by dx, dy, to cover pieces standing on the tile)
TILES = {
    'fields': ((2, -1), (1846, 592, 1955, 662), (-112, 0), _wheat, [(400, 400, 490, 520, -150, -20)]),  # 10
    'clay': ((-1, 2), (1306, 1150, 1416, 1225), (0, 0), None, []),  # 4
    'quarry': ((-1, -1), (768, 592, 876, 661), (0, 0), _rock, [(140, 340, 200, 450, 125, 15)]),  # 12
    'fishery': ((-2, 2), (943, 1150, 1054, 1226), (0, 0), None, []),  # 5
    'forest': (
        (-1, 0),
        (946, 770, 1056, 842),
        (0, 0),
        _trees,
        [
            (20, 285, 80, 350, 90, -10),  # a flag
            (20, 355, 85, 445, 95, -20),  # a Bunker
            (30, 415, 230, 520, 175, -25),  # a Tunnel
            (400, 195, 490, 295, -120, 30),  # a Bunker
            (425, 280, 490, 415, -105, 0),  # a Tunnel
        ],
    ),  # 2
}


def patch(img, box, shift, feather=6):
    x0, y0, x1, y1 = box
    dx, dy = shift
    mask = np.zeros(img.shape[:2], np.float32)
    mask[y0:y1, x0:x1] = 1
    soft = cv2.GaussianBlur(mask, (0, 0), feather)[..., None]
    soft = np.maximum(soft, mask[..., None] * 0.0)
    src = np.roll(img, (-dy, -dx), axis=(0, 1))
    return (img * (1 - soft) + src * soft).astype(np.uint8)


def rising(rgb, key, band=48):
    """Alpha for what stands up past the northern edges: [key] pixels within [band] px above
    them, joined to the tile."""
    px, py = np.meshgrid(np.arange(W) + 0.5, np.arange(H_) + 0.5)
    top = AY - PPU * SQUASH  # north corner
    side = AY - PPU * SQUASH / 2  # NE / NW corners
    edge = top + (side - top) * np.abs(px - AX) / (PPU * math.sqrt(3) / 2)
    inside = (np.abs(px - AX) <= PPU * math.sqrt(3) / 2) & (py < edge + 2) & (py > edge - band)
    m = (key(rgb) & inside).astype(np.uint8)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    # keep only what touches the edge
    seed = (inside & (py > edge - 3)).astype(np.uint8) * m
    n, lab = cv2.connectedComponents(m)
    keep = np.isin(lab, np.unique(lab[seed > 0])) & (lab > 0)
    fade = np.clip((py - (edge - band)) / 12, 0, 1)
    return (cv2.GaussianBlur(keep.astype(np.float32), (0, 0), 1.0) * fade * 255).astype(np.uint8)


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


def warp(img, h, centre):
    px, py = np.meshgrid(np.arange(W) + 0.5, np.arange(H_) + 0.5)
    wx = centre[0] + (px - AX) / PPU
    wy = centre[1] + (py - AY) / (PPU * SQUASH)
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
    h = homography()
    face = hex_mask()
    manifest_path = ROOT / 'assets/isles/sprites.json'
    manifest = json.loads(manifest_path.read_text())
    for name, (axial, badge, shift, key, patches) in TILES.items():
        img = erase_badge(ref.copy(), badge, shift)
        tile = warp(img, h, hex_centre(*axial))
        rgb = cv2.cvtColor(tile, cv2.COLOR_BGR2RGB)
        for x0, y0, x1, y1, dx, dy in patches:
            rgb = patch(rgb, (x0, y0, x1, y1), (dx, dy))
        alpha = np.maximum(face, rising(rgb, key)) if key else face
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
