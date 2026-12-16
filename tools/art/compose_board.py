"""Assembles a board from the rendered sprites the way the game will, to check anchors and
the painter's order outside Flutter.

python tools/art/compose_board.py <out.png> [pixels_per_unit]
"""
import json
import math
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
EL = math.radians(55)
SQ3 = math.sqrt(3)

LAYOUT = {
    (0, 0): 'quarry_ash',
    (1, -1): 'forest_normal', (1, 0): 'fields_normal', (0, 1): 'clay_normal', (-1, 1): 'forest_normal',
    (-1, 0): 'fields_normal', (0, -1): 'quarry_normal',
    (2, -2): 'fishery_flood', (2, -1): 'forest_flood', (2, 0): 'clay_normal', (1, 1): 'fishery_normal',
    (0, 2): 'fields_normal', (-1, 2): 'forest_normal', (-2, 2): 'fishery_normal', (-2, 1): 'clay_normal',
    (-2, 0): 'desert_normal', (-1, -1): 'fields_normal', (0, -2): 'quarry_normal', (1, -2): 'fishery_normal',
}


def centre(q, r):
    return SQ3 * (q + r / 2), -1.5 * r  # Blender space: +y is north


def corner(q, r, i):
    x, y = centre(q, r)
    a = math.radians(30 + 60 * i)
    return x + math.cos(a), y + math.sin(a)


def main():
    out = sys.argv[1]
    S = float(sys.argv[2]) if len(sys.argv) > 2 else 110.0
    man = json.load(open(os.path.join(ROOT, 'assets', 'isles', 'sprites.json')))
    cache = {}

    def sprite(name):
        if name not in cache:
            e = man[name]
            im = Image.open(os.path.join(ROOT, e['file'])).convert('RGBA')
            k = S / e['ppu']
            cache[name] = (im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS),
                           e['ax'] * k, e['ay'] * k)
        return cache[name]

    sea, sax, say = sprite('sea')
    canvas = Image.new('RGBA', sea.size, (0, 0, 0, 255))
    cx, cy = sax, say
    canvas.alpha_composite(sea, (0, 0))

    def screen(x, y, z=0.0):
        return cx + S * x, cy - S * (y * math.sin(EL) + z * math.cos(EL))

    draws = []
    for (q, r), name in LAYOUT.items():
        x, y = centre(q, r)
        draws.append((0, -y, name, screen(x, y)))
    # a few pieces to judge scale and readability
    pieces = [((0, 0, 1), 'guildhall_home_red'), ((1, -1, 4), 'inn_blue'), ((-1, 1, 0), 'inn_gold'),
              ((0, 1, 2), 'guildhall_ivory'), ((-1, 0, 3), 'inn_home_ivory')]
    for (q, r, i), name in pieces:
        x, y = corner(q, r, i)
        draws.append((2, -y, name, screen(x, y)))
    for (q, r) in LAYOUT:
        if (q, r) == (-2, 0):
            continue
        x, y = centre(q, r)
        hot = (q + r) % 4 == 0
        draws.append((1, -(y - 0.32), 'plaque_hot' if hot else 'plaque', screen(x, y - 0.32)))
    # a passage along the side between corners 0 and 1 of (0, 0): 150 degrees
    x0, y0 = corner(0, 0, 0)
    x1, y1 = corner(0, 0, 1)
    draws.append((2, -(y0 + y1) / 2, 'passage150_red', screen((x0 + x1) / 2, (y0 + y1) / 2)))
    tx, ty = centre(1, 0)
    draws.append((2, -ty, 'totem', screen(tx + 0.3, ty + 0.1)))
    # tiles first in north-to-south order, then everything standing on them, north to south
    draws.sort(key=lambda d: (d[0] > 0, d[1] if d[0] == 0 else d[1] - 0.0001 * d[0]))
    for _, _, name, (px, py) in draws:
        im, ax, ay = sprite(name)
        canvas.alpha_composite(im, (round(px - ax), round(py - ay)))
    canvas.convert('RGB').save(out)
    print('wrote', out, canvas.size)


main()
