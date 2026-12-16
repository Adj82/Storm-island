"""Build every piece and export them together to ../out/board3d/pieces.glb (headless):

    blender -b --factory-startup -P export_pieces.py

One file, shared materials and textures; each piece is a root node named as in pieces.BUILDERS
(passage, junction, inn, home_inn, guildhall, totem), its moving parts as named children
(guildhall_banners, guildhall_vane, totem_cloth).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402

import common as C  # noqa: E402
import pieces  # noqa: E402

C.clear()
coll = C.collection('pieces')
pieces.build(coll)
# Pieces are small on screen (an Inn is ~150 px across even close up): 512 px textures are plenty.
for img in bpy.data.images:
    if img.size[0] > 512:
        img.scale(512, 512 * img.size[1] // img.size[0])
vl = bpy.context.view_layer
vl.active_layer_collection = next(c for c in vl.layer_collection.children if c.name == 'pieces')
out = os.path.join(C.OUT, 'pieces.glb')
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_active_collection=True, export_lights=False,
                          export_apply=True, export_yup=True, export_image_format='JPEG')
tris = {}
for o in coll.objects:
    if o.type == 'MESH':
        o.data.calc_loop_triangles()
        tris[o.name] = len(o.data.loop_triangles)
print('EXPORTED pieces.glb', round(os.path.getsize(out) / 1e6, 2), 'MB', tris)
