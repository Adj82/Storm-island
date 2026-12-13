"""Renders the game's board sprites into assets/isles/ and records where each one anchors.

blender -b --factory-startup -P tools/art/sprites.py -- <group> [filter...] [--preview] [--samples N]
groups: tiles | pieces | icons | all  (the sea under the board: tools/art/seascape.py)
Every sprite is rendered with the same orthographic camera angle and pixels-per-unit (PPU),
so the game places it by matching its anchor pixel to the projected board point.
The manifest assets/isles/sprites.json maps name -> {file, w, h, ax, ay} (anchor in pixels).
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import isle_art as A  # noqa: E402

ROOT = os.path.normpath(os.path.join(A.HERE, '..', '..'))
ASSETS = os.path.join(ROOT, 'assets', 'isles')
MANIFEST = os.path.join(ASSETS, 'sprites.json')
PREVIEW = os.path.join(A.HERE, 'out', 'sprites')
PPU = 256  # pixels per world unit (a tile's circumradius) at full size

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
FLAGS = {a for a in argv if a.startswith('--')}
ARGS = [a for a in argv if not a.startswith('--')]
SAMPLES = 96
for i, a in enumerate(argv):
    if a == '--samples':
        SAMPLES = int(argv[i + 1])
        ARGS = [x for x in ARGS if x != argv[i + 1]]
GROUP = ARGS[0] if ARGS else 'tiles'
FILTER = set(ARGS[1:])


def frame(width_u, top_u, bottom_u):
    """Camera covering [width_u] across and from [top_u] above to [bottom_u] below the origin's
    screen position (in screen units). Returns the pixel size."""
    el = A.ELEVATION
    mid = (top_u - bottom_u) / 2
    up = Vector((0, math.sin(el), math.cos(el)))
    A.camera(target=tuple(up * mid), width_units=width_u)
    w = round(width_u * PPU)
    h = round((top_u + bottom_u) * PPU)
    return w, h


def shoot(name, rel_dir, width_u, top_u, bottom_u, entries, samples=None):
    w, h = frame(width_u, top_u, bottom_u)
    A.setup_render(w, h, samples or SAMPLES, transparent=True)
    ax, ay = A.project((0, 0, 0))
    webp = os.path.join(ASSETS, rel_dir, name + '.webp')
    png = os.path.join(PREVIEW, rel_dir, name + '.png')
    t = time.time()
    A.render(png, also_webp=webp, quality=88)
    entries[name] = {'file': f'assets/isles/{rel_dir}/{name}.webp', 'w': w, 'h': h,
                     'ax': round(ax, 2), 'ay': round(ay, 2), 'ppu': PPU}
    print('SPRITE %s %dx%d anchor %.1f,%.1f in %.1fs' % (name, w, h, ax, ay, time.time() - t))


def wanted(*names):
    return not FILTER or any(n in FILTER for n in names)


def render_tiles(entries):
    import tiles as T
    for kind in ('fields', 'forest', 'quarry', 'fishery', 'clay', 'desert'):
        for state in ('normal', 'flood', 'ash'):
            if not wanted(kind, state, f'{kind}_{state}'):
                continue
            A.reset()
            T._M.clear()
            T._libs.clear()
            A._mat_cache.clear()
            A.lighting()
            T.build_tile(kind, state, 0, (0, 0, 0))
            shoot(f'{kind}_{state}', 'tiles', 2.0, 1.4, 1.16, entries)


def main():
    os.makedirs(ASSETS, exist_ok=True)
    entries = {}
    t = time.time()
    if GROUP in ('tiles', 'all'):
        render_tiles(entries)
    if GROUP in ('pieces', 'all'):
        import pieces
        pieces.render_all(entries, shoot, wanted, PPU)
    if GROUP in ('icons', 'all'):
        import icons
        icons.render(entries, ASSETS, PREVIEW, SAMPLES, wanted)
    if GROUP == 'background':  # the old sea sprite (the table's sea is tools/art/seascape.py now)
        import background
        background.render(entries, ASSETS, PREVIEW, PPU, SAMPLES, '--preview' in FLAGS)
    A.save_manifest(MANIFEST, entries)
    print('DONE %d sprites in %.1fs' % (len(entries), time.time() - t))


main()
