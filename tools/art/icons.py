"""Small rendered icons of the five resources, for the hand, harbours and harvest tokens.

Each is a little still life lit by the board's rig, seen a bit lower than the board (so its
sides show), on a transparent background.
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

import isle_art as A
import tiles as T

SIZE = 512  # pixels square
EL = math.radians(34)


def _ear(name, gold, rng):
    """One wheat ear: a thin stem, a head of plump kernels in two offset rows, and long awns."""
    parts = [A.cylinder(name + '_stem', 0.006, 0.62, (0, 0, -0.06), gold, 6)]
    for k in range(11):
        z = 0.26 + k * 0.019
        for side in (-1, 1):
            a = side * 0.5 + (k % 2) * 0.3
            g = A.rock(f'{name}_k{k}{side}', 0.016, rng.randint(0, 999), gold,
                       (0.011 * math.cos(a) * side, 0.011 * math.sin(a), z), squash=1.6, rough=0.12)
            parts.append(g)
            awn = A.cone(f'{name}_a{k}{side}', 0.0018, 0.0004, 0.16, (0.02 * side, 0, z + 0.08), gold, 3)
            awn.rotation_euler = (0, side * 0.32, 0)
            parts.append(awn)
    return A.join(parts, name)


def _wheat():
    m = T.M()
    rng = random.Random(4)
    gold = A.tex_material('ripe', 'thatch_roof_angled', 14.0, bump=0.3, brightness=1.3, tint=(1.0, 0.74, 0.32))
    parts = []
    for i in range(44):
        a = rng.uniform(0, math.tau)
        d = rng.uniform(0.02, 0.16)
        e = _ear(f'w{i}', gold, rng)
        e.location = (d * math.cos(a) * 0.4, d * math.sin(a) * 0.4, -0.05)
        # fan the heads out above the tie, the stems gathered below it
        e.rotation_euler = (math.sin(a) * d * 4.4, -math.cos(a) * d * 4.4, rng.uniform(0, 3))
        parts.append(e)
    parts.append(A.cylinder('band', 0.045, 0.05, (0, 0, -0.05), m['rope'], 20))
    obj = A.join(parts, 'sheaf')
    obj.rotation_euler = (0.25, 0, 0.3)
    return obj


def _wood():
    m = T.M()
    end = A.tex_material('endgrain', 'bark_brown_02', 30.0, bump=0.2, brightness=0.9, tint=(0.75, 0.55, 0.35))
    logs = []
    for i, (x, z) in enumerate([(-0.11, 0.0), (0.11, 0.0), (0.0, 0.19)]):
        log = A.cylinder(f'log{i}', 0.1, 0.5, (0, 0, 0), m['bark'], 20)
        # the cut faces show pale wood
        log.data.materials.append(end)
        for p in log.data.polygons:
            if abs(p.normal.z) > 0.9:
                p.material_index = 1
        log.rotation_euler = (math.pi / 2, 0, 0)
        log.location = (x, 0, z)
        logs.append(log)
    obj = A.join(logs, 'logs')
    obj.rotation_euler.z = math.radians(-35)
    obj.location.z = -0.08
    return obj


def _stone():
    m = T.M()
    grey = A.tex_material('cut_stone', 'rock_face', 4.0, bump=0.9, brightness=0.62, sat=0.08)
    block = A.box('block', (0.34, 0.26, 0.22), (0, 0, 0), grey, bevel=0.012)
    top = A.box('block2', (0.24, 0.2, 0.16), (-0.03, 0.02, 0.19), grey, bevel=0.01)
    top.rotation_euler.z = 0.35
    for v in block.data.vertices:
        v.co += Vector((random.Random(int(v.co.x * 99 + v.co.y * 57 + v.co.z * 31)).uniform(-0.01, 0.01),) * 3)
    chunk = A.rock('chunk', 0.11, 5, m['rock'], (0.2, -0.16, -0.05), squash=0.7)
    obj = A.join([block, top, chunk], 'stone')
    obj.rotation_euler.z = math.radians(28)
    return obj


def _fish_body(name, mat, fin):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=24, radius=1.0)
    for v in bm.verts:
        x = v.co.x
        # a fish body: long, deepest behind the head, pinched to the tail
        depth = 0.2 * (1 - 0.75 * max(0.0, x)) * (1 - 0.25 * max(0.0, -x))
        v.co.y *= 0.075 * (1 - 0.6 * max(0.0, x))
        v.co.z *= depth
        v.co.x *= 0.5
    parts = [A.mesh_object(name, bm, [mat], smooth=True)]

    def fin_part(pts, label):
        f = bmesh.new()
        vs = [f.verts.new(p) for p in pts]
        f.faces.new(vs)
        bmesh.ops.solidify(f, geom=f.faces[:], thickness=0.006)
        return A.mesh_object(name + label, f, [fin], smooth=False)

    parts.append(fin_part([(0.44, 0, 0), (0.68, 0, 0.15), (0.62, 0, 0.01), (0.68, 0, -0.14)], '_tail'))
    parts.append(fin_part([(-0.12, 0, 0.17), (0.0, 0, 0.27), (0.16, 0, 0.13)], '_dorsal'))
    parts.append(fin_part([(0.05, 0, -0.14), (0.12, 0, -0.2), (0.2, 0, -0.1)], '_anal'))
    pec = fin_part([(-0.24, 0.04, -0.04), (-0.1, 0.1, -0.1), (-0.12, 0.05, -0.02)], '_pec')
    parts.append(pec)
    eye_w = A.rock(name + '_eye', 0.03, 1, A.flat_material('fish_eye_w', (0.6, 0.55, 0.4), 0.1),
                   (-0.37, -0.045, 0.035), squash=1.0, rough=0.0)
    eye = A.rock(name + '_pupil', 0.017, 2, A.flat_material('fish_eye', (0.0, 0.0, 0.0), 0.02),
                 (-0.375, -0.062, 0.036), squash=1.0, rough=0.0)
    parts += [eye_w, eye]
    return A.join(parts, name)


def _fish():
    mat, nd = A.new_material('fish_skin')
    tc = nd.new('ShaderNodeTexCoord')
    sep = nd.new('ShaderNodeSeparateXYZ')
    nd.link(tc.outputs['Object'], sep.inputs['Vector'])
    # scales: a fine voronoi lattice catching the light
    vor = nd.new('ShaderNodeTexVoronoi')
    vor.inputs['Scale'].default_value = 90.0
    nd.link(tc.outputs['Object'], vor.inputs['Vector'])
    # dark mottled blue-green back, a gold line, silver flanks and a pale belly
    col = nd.ramp([(-0.1, (0.85, 0.86, 0.82)), (-0.02, (0.52, 0.56, 0.58)), (0.03, (0.36, 0.33, 0.22)),
                   (0.06, (0.05, 0.11, 0.12)), (0.2, (0.02, 0.05, 0.06))], sep.outputs['Z'])
    A.finish(nd, col.outputs['Color'], 0.22, height=vor.outputs['Distance'], bump=0.25, bump_distance=0.004,
             extra={'Metallic': 0.55})
    fin, fnd = A.new_material('fish_fin')
    A.finish(fnd, (0.16, 0.17, 0.15), 0.4, extra={'Alpha': 0.85})
    a = _fish_body('fish_a', mat, fin)
    a.rotation_euler = (math.radians(-8), math.radians(-14), math.radians(-24))
    b = _fish_body('fish_b', mat, fin)
    b.rotation_euler = (math.radians(6), math.radians(10), math.radians(200))
    b.location = (0.04, 0.12, -0.1)
    b.scale = (0.9, 0.9, 0.9)
    bpy.context.view_layer.update()
    return A.join([a, b], 'fish')


def _clay():
    m = T.M()
    bricks = []
    for i, (x, y, z, r) in enumerate([(-0.08, 0, 0, 0.05), (0.1, 0.02, 0, -0.04), (0.0, 0.0, 0.09, 1.45)]):
        b = A.box(f'brick{i}', (0.2, 0.1, 0.08), (x, y, z), m['clay_brick'], bevel=0.008)
        b.rotation_euler.z = r
        bricks.append(b)
    lump = A.rock('lump', 0.08, 9, A.tex_material('wet_clay', 'brown_mud_02', 5.0, bump=0.4, brightness=0.8, tint=(0.8, 0.45, 0.3)),
                  (0.2, -0.14, -0.01), squash=0.6, rough=0.3)
    bricks.append(lump)
    obj = A.join(bricks, 'clay')
    obj.rotation_euler.z = math.radians(-20)
    obj.location.z = -0.05
    return obj


def fit(obj, size=0.66):
    """Scale [obj] to [size] across its largest side and centre it on the origin."""
    bpy.context.view_layer.update()
    pts = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    lo = Vector([min(p[i] for p in pts) for i in range(3)])
    hi = Vector([max(p[i] for p in pts) for i in range(3)])
    k = size / max((hi - lo).x, (hi - lo).y, (hi - lo).z)
    centre = (lo + hi) / 2
    obj.scale = obj.scale * k
    obj.location = (obj.location - centre) * k


ICONS = {'wheat': _wheat, 'wood': _wood, 'stone': _stone, 'fish': _fish, 'clay': _clay}


def render(entries, assets, preview, samples, wanted):
    for name, build in ICONS.items():
        if not wanted('icons', name):
            continue
        A.reset()
        T._M.clear()
        T._libs.clear()
        A._mat_cache.clear()
        A.lighting(key=4.6, rim=2.0, sky_strength=0.6)
        fit(build())
        A.camera(target=(0, 0, 0), width_units=0.9, el=EL)
        A.setup_render(SIZE, SIZE, samples, transparent=True, exposure=0.6)
        webp = os.path.join(assets, 'icons', f'res_{name}.webp')
        png = os.path.join(preview, 'icons', f'res_{name}.png')
        A.render(png, also_webp=webp, quality=90)
        entries[f'res_{name}'] = {'file': f'assets/isles/icons/res_{name}.webp', 'w': SIZE, 'h': SIZE,
                                  'ax': SIZE / 2, 'ay': SIZE / 2, 'ppu': SIZE / 0.9}
        print('SPRITE res_%s' % name)
