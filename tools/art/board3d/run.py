"""Build a real-time board tile in the open Blender, under the night-storm preview lighting.

In the live Blender (MCP):
    import sys, importlib; sys.path.insert(0, r'<repo>/tools/art/board3d')
    import run; importlib.reload(run); run.run('forest')
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import common  # noqa: E402


def run(kind, seed=7, preview=True):
    importlib.reload(common)
    mod = importlib.import_module(kind)
    importlib.reload(mod)
    common.clear()
    if preview:
        common.night_storm()
        common.cameras()
    coll = common.collection('tile_' + kind)
    mod.build(coll, seed)
    return coll
