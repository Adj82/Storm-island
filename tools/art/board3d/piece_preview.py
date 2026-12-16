"""Preview pieces in headless Blender: a row of them on a patch of ground, rendered from a
three-quarter view and from straight above, under the night storm and under a plain studio light.

    blender -b --factory-startup -P piece_preview.py -- passage,junction <out_prefix> [el] [az] [lens]

writes <out_prefix>_night.png and <out_prefix>_studio.png (each: three-quarter | top).
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import common as C  # noqa: E402
import pieces  # noqa: E402

args = sys.argv[sys.argv.index('--') + 1:]
which = args[0].split(',')
prefix = args[1]
EL = float(args[2]) if len(args) > 2 else 35.0
AZ = float(args[3]) if len(args) > 3 else -30.0
LENS = float(args[4]) if len(args) > 4 else 60.0

C.clear()
C.night_storm(sea=False)
coll = C.collection('pieces')
built = pieces.build(coll, which)

# lay the pieces out in a row (x), the Passage first
x = 0.0
row = []
for name in which:
    o = built[name]
    bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
    w = max(v.x for v in bb) - min(v.x for v in bb)
    o.location.x = x + w / 2 - (max(v.x for v in bb) + min(v.x for v in bb)) / 2
    row.append(o)
    x += w + 0.08
for o in row:
    o.location.x -= (x - 0.08) / 2

# ground: mossy earth like a tile's rim
bm = bmesh.new()
bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=max(1.0, x))
C.box_uv(bm, 3.0)
C.paint(bm, lambda co, n, f: (0.55, 0.6, 0.45))
g = C.mesh_object('ground', bm, [C.material('grass_moss', 'aerial_grass_rock', rough=0.7, normal=0.6)],
                  C.collection('stage'))

sc = bpy.context.scene
sc.render.engine = 'BLENDER_EEVEE'
sc.render.resolution_x, sc.render.resolution_y = 900, 700
sc.eevee.taa_render_samples = 48

bpy.context.view_layer.update()
pts = [o.matrix_world @ Vector(c) for o in row for c in o.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
centre = (lo + hi) / 2
size = (hi - lo).length

cam_data = bpy.data.cameras.new('cam')
cam_data.lens = LENS
cam_data.clip_start = 0.01
cam = bpy.data.objects.new('cam', cam_data)
C.collection('stage').objects.link(cam)
sc.camera = cam


def aim(el, az, dist):
    e, a = math.radians(el), math.radians(az)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    cam.location = centre + d * dist
    cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()


def shots(tag):
    files = []
    for k, (el, az) in enumerate(((EL, AZ), (89.5, 0.0), (18.0, 62.0))):
        if k == 2:                                  # close on the first piece's +x end / front
            o = row[0]
            bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
            tgt = Vector((max(v.x for v in bb) - 0.03 if o.name == 'passage' else o.location.x, 0, 0.03))
            e, a_ = math.radians(el), math.radians(az)
            d = Vector((math.sin(a_) * math.cos(e), -math.cos(a_) * math.cos(e), math.sin(e)))
            cam.location = tgt + d * 0.32
            cam.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
        else:
            aim(el, az, size * 1.45 * 60 / LENS + 0.12)
        f = '%s_%s_%d.png' % (prefix, tag, k)
        sc.render.filepath = f
        bpy.ops.render.render(write_still=True)
        files.append(f)
    import numpy as np  # side by side
    imgs = [bpy.data.images.load(f) for f in files]
    w, h = imgs[0].size
    px = np.zeros((h, w * len(imgs), 4), dtype=np.float32)
    for i, im in enumerate(imgs):
        a = np.empty(w * h * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        px[:, i * w:(i + 1) * w] = a.reshape(h, w, 4)
    out = bpy.data.images.new('sheet', w * len(imgs), h)
    out.pixels.foreach_set(px.ravel())
    out.filepath_raw, out.file_format = '%s_%s.png' % (prefix, tag), 'PNG'
    out.save()
    for f in files:
        os.remove(f)


shots('night')

# studio: soft bright light to judge the shapes
for o in list(bpy.data.objects):
    if o.type == 'LIGHT':
        o.hide_render = True
key = bpy.data.lights.new('key', 'SUN')
key.energy = 3.0
key.angle = math.radians(20)
ko = bpy.data.objects.new('key', key)
ko.rotation_euler = Vector((0.5, -0.6, 0.8)).normalized().to_track_quat('Z', 'Y').to_euler()
C.collection('stage').objects.link(ko)
bg = next(x for x in sc.world.node_tree.nodes if x.type == 'BACKGROUND')
bg.inputs['Color'].default_value = (0.35, 0.38, 0.42, 1)
sc.view_settings.exposure = 0.0
shots('studio')
print('PREVIEW DONE', prefix)
