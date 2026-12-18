"""Renders the five resource icons (icons.py) into assets/isles/icons/ and records them in
assets/isles/sprites.json. The rest of the 2D board's pictures come from the 3D board
(board2d_from_3d.py).

blender -b --factory-startup -P tools/art/render_icons.py -- [filter...] [--samples N]
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isle_art as A  # noqa: E402

ROOT = os.path.normpath(os.path.join(A.HERE, '..', '..'))
ASSETS = os.path.join(ROOT, 'assets', 'isles')
MANIFEST = os.path.join(ASSETS, 'sprites.json')
PREVIEW = os.path.join(A.HERE, 'out', 'sprites')

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
SAMPLES = 96
ARGS = []
skip = False
for i, a in enumerate(argv):
    if skip:
        skip = False
    elif a == '--samples':
        SAMPLES = int(argv[i + 1])
        skip = True
    elif not a.startswith('--'):
        ARGS.append(a)
FILTER = set(ARGS)


def wanted(*names):
    return not FILTER or any(n in FILTER for n in names)


def main():
    import icons
    os.makedirs(ASSETS, exist_ok=True)
    entries = {}
    t = time.time()
    icons.render(entries, ASSETS, PREVIEW, SAMPLES, wanted)
    A.save_manifest(MANIFEST, entries)  # merged into the manifest: the other pictures' entries stay
    print('DONE %d icons in %.1fs' % (len(entries), time.time() - t))


main()
