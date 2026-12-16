"""The title picture: the island seen low from the south under a storm sky.

blender -b --factory-startup -P tools/art/keyart.py -- <out.png> [samples] [width] [height]
Also saved as assets/isles/board/title.webp when the output name is 'title.png'.
"""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import background as BG  # noqa: E402
import isle_art as A  # noqa: E402
import pieces as P  # noqa: E402
import tiles as T  # noqa: E402

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else os.path.join(A.HERE, 'out', 'title.png')
SAMPLES = int(argv[1]) if len(argv) > 1 else 128
W = int(argv[2]) if len(argv) > 2 else 1920
H = int(argv[3]) if len(argv) > 3 else 1080

LAYOUT = {
    (0, 0): 'quarry',
    (1, -1): 'forest', (1, 0): 'fields', (0, 1): 'clay', (-1, 1): 'forest', (-1, 0): 'fields', (0, -1): 'quarry',
    (2, -2): 'fishery', (2, -1): 'forest', (2, 0): 'clay', (1, 1): 'fishery', (0, 2): 'fields', (-1, 2): 'forest',
    (-2, 2): 'fishery', (-2, 1): 'clay', (-2, 0): 'desert', (-1, -1): 'fields', (0, -2): 'quarry', (1, -2): 'fishery',
}


def corner(q, r, i):
    c = A.hex_center(q, r)
    a = math.radians(30 + 60 * i)
    return c + Vector((math.cos(a), math.sin(a), 0))


def side_mid(q, r, i):
    return (corner(q, r, i) + corner(q, r, (i + 1) % 6)) / 2


def place(build, at, turn=0.0):
    """Builds a piece at the origin with [build], then moves it (and its lights) to [at]."""
    before = set(bpy.data.objects)
    build()
    new = [o for o in bpy.data.objects if o not in before and o.parent is None]
    for o in new:
        if o.type == 'LIGHT':
            o.location = at + o.location * P.PIECE_SCALE
            continue
        o.location = at + o.location * P.PIECE_SCALE
        o.scale = o.scale * P.PIECE_SCALE
        o.rotation_euler.z += turn


def storm_world(strength=0.55, cam_strength=0.62):
    """The HDRI sky, seen by the camera too, darkened and cooled for a storm."""
    sc = bpy.context.scene
    world = bpy.data.worlds.new('storm')
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    env = nt.nodes.new('ShaderNodeTexEnvironment')
    env.image = bpy.data.images.load(os.path.join(A.CACHE, 'hdri', 'kloppenheim_06_puresky.hdr'), check_existing=True)
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Rotation'].default_value[2] = math.radians(150)
    nt.links.new(tc.outputs['Generated'], mp.inputs['Vector'])
    nt.links.new(mp.outputs['Vector'], env.inputs['Vector'])
    # moody grade: desaturate, cool, crush the lows
    hsv = nt.nodes.new('ShaderNodeHueSaturation')
    hsv.inputs['Saturation'].default_value = 0.45
    hsv.inputs['Value'].default_value = 0.8
    nt.links.new(env.outputs['Color'], hsv.inputs['Color'])
    tint = nt.nodes.new('ShaderNodeMixRGB')
    tint.blend_type = 'MULTIPLY'
    tint.inputs['Fac'].default_value = 1.0
    tint.inputs['Color2'].default_value = (0.62, 0.72, 0.9, 1)
    nt.links.new(hsv.outputs['Color'], tint.inputs['Color1'])
    gamma = nt.nodes.new('ShaderNodeGamma')
    gamma.inputs['Gamma'].default_value = 1.6
    nt.links.new(tint.outputs['Color'], gamma.inputs['Color'])
    light = nt.nodes.new('ShaderNodeBackground')
    light.inputs['Strength'].default_value = strength
    nt.links.new(gamma.outputs['Color'], light.inputs['Color'])
    seen = nt.nodes.new('ShaderNodeBackground')
    seen.inputs['Strength'].default_value = cam_strength
    nt.links.new(gamma.outputs['Color'], seen.inputs['Color'])
    lp = nt.nodes.new('ShaderNodeLightPath')
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(lp.outputs['Is Camera Ray'], mix.inputs['Fac'])
    nt.links.new(light.outputs['Background'], mix.inputs[1])
    nt.links.new(seen.outputs['Background'], mix.inputs[2])
    nt.links.new(mix.outputs['Shader'], out.inputs['Surface'])


def main():
    t0 = time.time()
    A.reset()
    A.setup_render(W, H, SAMPLES, transparent=False, exposure=0.15)
    # keep the suns from the board's rig, swap the sky for one the camera can see
    A.lighting(key=4.4, key_dir=(14, 235), rim=2.2, rim_dir=(18, 20))
    storm_world()
    for (q, r), kind in LAYOUT.items():
        T.build_tile(kind, 'normal', 0, A.hex_center(q, r))
    m = T.M()
    rng = random.Random(3)
    sea = A.box('sea', (200, 200, 0.02), (0, 0, BG.SEA - 0.01), BG.sea_material())
    sides = BG.coast_sides()
    harbours = BG.harbour_sides()
    BG.surf(sides, BG.foam_material())
    for side in harbours:
        BG.jetty(side, m, rng)
    BG.rocks(sides, set(harbours), m, rng)
    # the four lords' holdings
    place(lambda: P.guildhall('red', True), corner(0, 1, 2))
    place(lambda: P.inn('red'), corner(-1, 2, 0))
    place(lambda: P.guildhall('blue'), corner(1, 0, 4))
    place(lambda: P.inn('blue', True), corner(1, 1, 0))
    place(lambda: P.guildhall('gold', True), corner(-1, 0, 3))
    place(lambda: P.inn('gold'), corner(-1, 1, 4))
    place(lambda: P.inn('ivory', True), corner(0, -1, 1))
    place(lambda: P.guildhall('ivory'), corner(1, -1, 2))
    place(lambda: P.passage('red', 150), side_mid(0, 1, 2))
    place(lambda: P.passage('blue', 30), side_mid(1, 0, 3))
    place(lambda: P.passage('gold', 90), side_mid(-1, 0, 2))
    place(lambda: P.totem(), A.hex_center(1, 0) + Vector((-0.42, 0.28, 0)))
    # a low, wide camera from the south
    cam_data = bpy.data.cameras.new('cam')
    cam_data.lens = 30
    cam_data.sensor_fit = 'HORIZONTAL'
    cam_data.clip_end = 400
    cam = bpy.data.objects.new('cam', cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = Vector((1.0, -10.8, 2.3))
    target = Vector((0.0, 1.0, 0.75))
    cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
    bpy.context.scene.camera = cam
    print('built in %.1fs' % (time.time() - t0))
    webp = None
    if os.path.basename(OUT) == 'title.png':
        root = os.path.normpath(os.path.join(A.HERE, '..', '..'))
        webp = os.path.join(root, 'assets', 'isles', 'board', 'title.webp')
    A.render(OUT, also_webp=webp, quality=84)
    print('RENDERED %s in %.1fs' % (OUT, time.time() - t0))


main()
