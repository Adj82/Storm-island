# Build one tile in headless Blender and export it for the three.js viewer.
#   "<blender.exe>" -b --factory-startup --python tools/art/board3d/export_tile.py -- <tile>
# tile: forest | fields | quarry | clay | fishing | desert  ->  tools/art/out/board3d/<tile>.glb
import os, sys, importlib
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy, common
kind = sys.argv[sys.argv.index('--') + 1]
common.clear(); common.night_storm(); common.cameras()
mod = importlib.import_module(kind)
coll = common.collection('tile_' + kind)
mod.build(coll)
vl = bpy.context.view_layer
vl.active_layer_collection = next(c for c in vl.layer_collection.children if c.name == 'tile_' + kind)
out_dir = os.path.join(HERE, '..', 'out', 'board3d')
os.makedirs(out_dir, exist_ok=True)
out = os.path.normpath(os.path.join(out_dir, kind + '.glb'))
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_active_collection=True, export_lights=True,
                          export_apply=True, export_yup=True, export_image_format='JPEG')
print('EXPORTED', kind, round(os.path.getsize(out) / 1e6, 1), 'MB')
