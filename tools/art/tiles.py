"""The six land tiles and their disaster states, built in Blender from code.

build_tile(kind, state, variant, origin) builds one tile with its props at [origin].
kind: fields | forest | quarry | fishery | clay | desert
state: normal | flood (under muddy water) | ash (buried in volcanic ash)
Rule for every tile: keep the rim (hexdist > 0.85) flat at z = 0 so buildings and tunnels
sit level on corners and sides, keep tall things away from the rim, and leave the centre
slightly south of the middle readable: the number plaque goes there.
"""
import math
import random

import bpy
from mathutils import Vector

import isle_art as A

_M = {}


_seed = [0]  # the tile being built, so each kind's ash cracks differently


def M():
    if _M:
        return _M
    _M['cliff'] = A.terrain_material('cliff', [
        dict(tid='quarry_wall_02', scale=2.4, brightness=0.32, sat=0.25),
        dict(tid='dark_rock', scale=3.0, brightness=0.5, sat=0.3, mask=('noise', 3.0, 0.45, 0.6)),
        dict(tid='forest_ground_04', scale=3.0, brightness=0.45, mask=('height', -0.075, -0.045)),
    ])
    _M['fields'] = A.terrain_material('g_fields', [
        dict(tid='aerial_grass_rock', scale=0.9, brightness=0.62, bump=0.3),
        dict(tid='farm_soil', scale=2.0, brightness=0.55, mask=('noise', 3.0, 0.48, 0.58)),
    ])
    _M['forest'] = A.terrain_material('g_forest', [
        dict(tid='forest_ground_04', scale=1.6, brightness=0.55, bump=0.3),
        dict(tid='leaves_forest_ground', scale=2.0, brightness=0.5, mask=('noise', 4.0, 0.45, 0.6)),
    ])
    _M['quarry'] = A.terrain_material('g_quarry', [
        dict(tid='aerial_grass_rock', scale=0.9, brightness=0.5, bump=0.45),
        dict(tid='cliff_side', scale=1.3, brightness=0.62, sat=0.15, mask=('height', 0.035, 0.1)),
        dict(tid='dark_rock', scale=1.8, brightness=0.55, sat=0.15, mask=('slope', 0.5, 0.78)),
        dict(tid='aerial_grass_rock', scale=1.3, brightness=0.45, mask=('noise', 3.5, 0.58, 0.66)),
    ])
    _M['fishery'] = A.terrain_material('g_fishery', [
        dict(tid='coast_sand_rocks_02', scale=1.2, brightness=0.55, bump=0.35),
        dict(tid='damp_beach_sand', scale=1.6, brightness=0.5, mask=('lowheight', -0.07, -0.02)),
        dict(tid='aerial_grass_rock', scale=0.9, brightness=0.5, mask=('noise', 2.0, 0.55, 0.65)),
    ])
    _M['clay'] = A.terrain_material('g_clay', [
        dict(tid='cracked_red_ground', scale=1.5, brightness=0.95, sat=1.4, bump=0.4),
        dict(tid='red_mud_stones', scale=1.4, brightness=0.6, sat=1.2, mask=('noise', 3.0, 0.45, 0.6)),
        dict(tid='brown_mud_02', scale=1.6, brightness=0.5, mask=('lowheight', -0.06, -0.02)),
    ])
    _M['desert'] = A.terrain_material('g_desert', [
        dict(tid='forest_ground_04', scale=1.8, brightness=0.42, sat=0.55, bump=0.4),
        dict(tid='burned_ground_01', scale=2.0, brightness=0.5, sat=0.7, mask=('noise', 2.6, 0.46, 0.6)),
        dict(tid='mud_cracked_dry_03', scale=3.6, brightness=0.17, sat=0.5, mask=('noise', 3.2, 0.55, 0.64)),
    ])
    _M['ash'] = A.terrain_material('g_ash', [
        dict(tid='moon_dusted_01', scale=1.4, brightness=0.13, tint=(0.5, 0.49, 0.5), sat=0.2, bump=0.45),
        dict(tid='burned_ground_01', scale=1.6, brightness=0.22, sat=0.4, mask=('noise', 3.0, 0.48, 0.6)),
        dict(tid='dark_rock', scale=2.2, brightness=0.3, sat=0.2, mask=('slope', 0.6, 0.85)),
    ], fissures=dict(scale=5.0, width=0.012, strength=5.0, colour=(1.0, 0.2, 0.02), patch=(2.0, 0.53, 0.62),
                    offset=(_seed[0] * 0.37, _seed[0] * 0.61, _seed[0] * 0.13)))
    _M['stone'] = A.tex_material('stone_blocks', 'medieval_blocks_02', 6.0, bump=0.5, brightness=0.6)
    _M['slate'] = A.tex_material('slates', 'castle_wall_slates', 6.0, bump=0.4, brightness=0.55)
    _M['wood'] = A.tex_material('wood', 'medieval_wood', 8.0, bump=0.3, brightness=0.45)
    _M['planks'] = A.tex_material('planks', 'old_planks_02', 8.0, bump=0.3, brightness=0.5)
    _M['bark'] = A.tex_material('bark', 'bark_brown_02', 10.0, bump=0.3, brightness=0.45)
    _M['thatch'] = A.tex_material('thatch', 'thatch_roof_angled', 7.0, bump=0.5, brightness=0.5)
    _M['roof'] = A.tex_material('roof', 'roof_slates_02', 7.0, bump=0.4, brightness=0.45)
    _M['rock'] = A.tex_material('rock', 'rock_face', 3.0, bump=0.6, brightness=0.55, sat=0.3)
    _M['pale_rock'] = A.tex_material('pale_rock', 'quarry_wall_02', 4.0, bump=0.6, brightness=1.15, sat=0.3)
    _M['clay_brick'] = A.tex_material('clay_brick', 'cracked_red_ground', 10.0, bump=0.3, brightness=0.7)
    _M['needles'] = _foliage('needles', (0.025, 0.05, 0.03), (0.06, 0.09, 0.045))
    _M['leaves'] = _foliage('leaves', (0.05, 0.065, 0.02), (0.12, 0.11, 0.04))
    _M['wheat'] = _wheat()
    _M['stubble'] = A.flat_material('stubble', (0.05, 0.04, 0.03), 0.9)
    _M['charred'] = A.flat_material('charred', (0.02, 0.018, 0.016), 0.95)
    _M['water'] = A.water_material('lagoon', rough=0.03, wave_scale=18, bump=0.12, clear=True,
                                   absorb=(0.22, 0.62, 0.58), density=7.0, scatter=(0.25, 0.5, 0.45))
    _M['flood'] = A.water_material('floodwater', rough=0.02, wave_scale=9, bump=0.1, clear=True,
                                  absorb=(0.5, 0.44, 0.3), density=4.5, scatter=(0.3, 0.26, 0.17))
    _M['scum'] = _scum()
    _M['fire'] = A.emissive('fire', (1.0, 0.42, 0.08), 14.0)
    _M['window'] = A.emissive('window', (1.0, 0.55, 0.18), 5.0)
    _M['ember'] = A.emissive('ember', (1.0, 0.3, 0.04), 9.0)
    _M['net'] = A.flat_material('net', (0.06, 0.05, 0.04), 0.9)
    _M['fish'] = A.flat_material('fish', (0.55, 0.6, 0.62), 0.2, metallic=0.6)
    _M['rope'] = A.flat_material('rope', (0.16, 0.12, 0.08), 0.9)
    _M['bone'] = A.flat_material('bone', (0.45, 0.42, 0.36), 0.7)
    return _M


def _foliage(name, dark, light):
    m, nd = A.new_material(name)
    tc = nd.new('ShaderNodeTexCoord')
    n = nd.new('ShaderNodeTexNoise', Scale=40.0, Detail=6.0)
    nd.link(tc.outputs['Object'], n.inputs['Vector'])
    oi = nd.new('ShaderNodeObjectInfo')
    var = nd.math('MULTIPLY', oi.outputs['Random'], 0.5)
    mixf = nd.math('ADD', n.outputs['Fac'], var)
    c = nd.ramp([(0.35, dark), (0.95, light)], mixf)
    A.finish(nd, c.outputs['Color'], 0.75, n.outputs['Fac'], 0.6, 0.01,
             extra={'Subsurface Weight': 0.1, 'Subsurface Radius': (0.02, 0.03, 0.01)})
    return m


def _scum():
    """Foam and silt drifting in streaks on floodwater (transparent between the streaks)."""
    m, nd = A.new_material('scum')
    tc = nd.new('ShaderNodeTexCoord')
    mp = nd.new('ShaderNodeMapping')
    mp.inputs['Scale'].default_value = (1.0, 3.5, 1.0)
    mp.inputs['Rotation'].default_value[2] = math.radians(25)
    nd.link(tc.outputs['Object'], mp.inputs['Vector'])
    n = nd.new('ShaderNodeTexNoise', Scale=5.0, Detail=9.0, Roughness=0.62, Distortion=2.5)
    nd.link(mp.outputs['Vector'], n.inputs['Vector'])
    fine = nd.new('ShaderNodeTexNoise', Scale=60.0, Detail=4.0)
    nd.link(tc.outputs['Object'], fine.inputs['Vector'])
    streak = nd.ramp([(0.6, (0, 0, 0)), (0.72, (1, 1, 1))], n.outputs['Fac'])
    alpha = nd.math('MULTIPLY', streak.outputs['Color'], fine.outputs['Fac'], clamp=True)
    col = nd.ramp([(0.3, (0.16, 0.13, 0.09)), (0.8, (0.42, 0.38, 0.3))], fine.outputs['Fac'])
    bsdf = A.finish(nd, col.outputs['Color'], 0.6)
    nd.link(nd.math('MULTIPLY', alpha, 1.1, clamp=True), bsdf.inputs['Alpha'])
    return m


def _wheat():
    m, nd = A.new_material('wheat')
    oi = nd.new('ShaderNodeObjectInfo')
    tc = nd.new('ShaderNodeTexCoord')
    n = nd.new('ShaderNodeTexNoise', Scale=6.0, Detail=3.0)
    nd.link(tc.outputs['Generated'], n.inputs['Vector'])
    mixf = nd.math('ADD', nd.math('MULTIPLY', oi.outputs['Random'], 0.6), nd.math('MULTIPLY', n.outputs['Fac'], 0.4))
    c = nd.ramp([(0.2, (0.18, 0.11, 0.03)), (0.6, (0.42, 0.28, 0.07)), (0.95, (0.62, 0.45, 0.14))], mixf)
    A.finish(nd, c.outputs['Color'], 0.55, extra={'Sheen Weight': 0.3})
    return m


# ---- Shared prop builders ------------------------------------------------------------------------

class Tile:
    def __init__(self, origin, seed, coll):
        self.o = Vector(origin)
        self.rng = random.Random(seed)
        self.seed = seed
        self.coll = coll
        self.objs = []

    def put(self, obj, x, y, z=0.0, rot=None):
        obj.location = self.o + Vector((x, y, z))
        if rot is not None:
            obj.rotation_euler.z = rot
        if obj.users_collection and obj.users_collection[0] != self.coll:
            for c in list(obj.users_collection):
                c.objects.unlink(obj)
            self.coll.objects.link(obj)
        self.objs.append(obj)
        return obj


def _gable_roof(name, w, d, h, mat, overhang=0.012):
    import bmesh
    bm = bmesh.new()
    w2, d2 = w / 2 + overhang, d / 2 + overhang
    v = [bm.verts.new(p) for p in [(-w2, -d2, 0), (w2, -d2, 0), (w2, d2, 0), (-w2, d2, 0), (-w2, 0, h), (w2, 0, h)]]
    bm.faces.new((v[0], v[1], v[5], v[4]))
    bm.faces.new((v[3], v[4], v[5], v[2]))
    bm.faces.new((v[0], v[4], v[3]))
    bm.faces.new((v[1], v[2], v[5]))
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.006)
    return A.mesh_object(name, bm, [mat], smooth=False)


def house(t, x, y, w=0.1, d=0.07, h=0.05, rot=0.0, roof='thatch', walls='planks', window=True, k=1.45):
    m = M()
    w, d, h = w * k, d * k, h * k
    body = A.box('house', (w, d, h), mat=m[walls])
    t.put(body, x, y, h / 2, rot)
    r = _gable_roof('roof', w, d, h * 0.75, m[roof])
    t.put(r, x, y, h, rot)
    if window:
        win = A.box('win', (w * 0.22, 0.004, h * 0.3), mat=m['window'])
        # window on the south-facing long side
        off = Vector((0, -d / 2 - 0.001, 0))
        off.rotate(__import__('mathutils').Euler((0, 0, rot)))
        t.put(win, x + off.x, y + off.y, h * 0.5, rot)
    return body


def pine(name, height=1.0, seed=0, burnt=False):
    """A dark conifer about [height] tall (scaled later by the scatter)."""
    import bmesh
    m = M()
    rng = random.Random(seed)
    parts = []
    trunk = A.cylinder(name + '_trunk', 0.035, 0.45, (0, 0, 0.22), m['bark'] if not burnt else m['charred'], 8)
    parts.append(trunk)
    if not burnt:
        tiers = 4
        for i in range(tiers):
            f = i / tiers
            r = 0.30 * (1 - f * 0.72) * rng.uniform(0.9, 1.1)
            depth = 0.42 * (1 - f * 0.35)
            z = 0.18 + f * 0.62
            c = A.cone(f'{name}_t{i}', r, 0.0, depth, (0, 0, z + depth / 2), m['needles'], 14)
            # jag the cone's rim so it reads as boughs, not a party hat
            me = c.data
            for v in me.vertices:
                if v.co.z < 0:
                    a = math.atan2(v.co.y, v.co.x)
                    k = 1 + 0.18 * math.sin(a * 7 + seed) + rng.uniform(-0.08, 0.08)
                    v.co.x *= k
                    v.co.y *= k
                    v.co.z += rng.uniform(-0.04, 0.03)
            parts.append(c)
    else:
        for i in range(4):
            b = A.cylinder(f'{name}_b{i}', 0.012, 0.18, (0, 0, 0), m['charred'], 6)
            b.location = (0, 0, 0.25 + i * 0.1)
            b.rotation_euler = (rng.uniform(0.9, 1.3), 0, rng.uniform(0, 6.28))
            parts.append(b)
        top = A.cylinder(name + '_top', 0.02, 0.35, (0, 0, 0.6), m['charred'], 6, radius2=0.004)
        parts.append(top)
    obj = A.join(parts, name)
    return obj


def round_tree(name, seed=0):
    m = M()
    trunk = A.cylinder(name + '_trunk', 0.04, 0.35, (0, 0, 0.17), m['bark'], 8)
    crown = A.rock(name + '_crown', 0.28, seed + 11, m['leaves'], (0, 0, 0.5), squash=0.85, rough=0.25)
    return A.join([trunk, crown], name)


def dead_tree(name, seed=0, bleached=True, mat=None):
    m = M()
    rng = random.Random(seed)
    mat = mat or (m['bone'] if bleached else m['charred'])
    parts = [A.cylinder(name + '_t', 0.03, 0.5, (0, 0, 0.25), mat, 7, radius2=0.012)]
    for i in range(5):
        b = A.cylinder(f'{name}_b{i}', 0.012, rng.uniform(0.15, 0.28), (0, 0, 0), mat, 6, radius2=0.003)
        b.location = (0, 0, rng.uniform(0.22, 0.48))
        b.rotation_euler = (rng.uniform(0.6, 1.2), 0, rng.uniform(0, 6.28))
        parts.append(b)
    return A.join(parts, name)


def stalk(name):
    m = M()
    s = A.cone(name, 0.05, 0.02, 1.0, (0, 0, 0.5), m['wheat'], 5)
    ear = A.cylinder(name + '_ear', 0.07, 0.25, (0, 0, 0.95), m['wheat'], 5, radius2=0.02)
    return A.join([s, ear], name)


def hidden_collection(name, objs):
    from mathutils import Matrix
    c = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(c)
    for o in objs:
        for uc in list(o.users_collection):
            uc.objects.unlink(o)
        c.objects.link(o)
        # particle instances align their X axis with the chosen up direction: lay the
        # model's up (+Z) onto +X so instances stand upright
        o.data.transform(o.matrix_basis)
        o.matrix_basis = Matrix.Identity(4)
        o.data.transform(Matrix.Rotation(math.pi / 2, 4, 'Y'))
    # excluded from the view layer: not drawn itself, but still drawn through instances
    bpy.context.view_layer.layer_collection.children[c.name].exclude = True
    return c


_libs = {}


def lib():
    """Instance sources shared by all tiles (hidden, only rendered through scatters)."""
    if _libs:
        return _libs
    _libs['pines'] = hidden_collection('pines', [pine(f'pine{i}', seed=i) for i in range(4)])
    _libs['burnt'] = hidden_collection('burnt', [pine(f'burnt{i}', seed=i, burnt=True) for i in range(3)])
    _libs['broadleaf'] = hidden_collection('broadleaf', [round_tree(f'oak{i}', seed=i) for i in range(3)])
    st = stalk('stalk')
    _libs['stalk'] = st
    _libs['stalk_coll'] = hidden_collection('stalks', [st])
    m = M()
    pebbles = [A.rock(f'pebble{i}', 1.0, i + 3, m['rock'], squash=0.6) for i in range(4)]
    _libs['pebbles'] = hidden_collection('pebbles', pebbles)
    em = A.rock('ember', 1.0, 5, m['ember'], squash=0.5, rough=0.2)
    _libs['embers'] = hidden_collection('embers', [em])
    st2 = A.cone('stub', 0.05, 0.03, 1.0, (0, 0, 0.5), m['stubble'], 4)
    _libs['stubble'] = hidden_collection('stubble_c', [st2])
    reed_mat = _foliage('reed', (0.05, 0.05, 0.02), (0.16, 0.14, 0.05))
    reeds = []
    for i in range(3):
        r = A.cone(f'reed{i}', 0.03, 0.005, 1.0, (0, 0, 0.5), reed_mat, 4)
        r.rotation_euler = (0.15 * (i - 1), 0.1 * i, 0)
        reeds.append(r)
    _libs['reeds'] = hidden_collection('reeds', [A.join(reeds, 'reedclump')])
    bushes = []
    for b in range(3):
        blobs = [A.rock(f'bush{b}_{i}', 0.55 + 0.25 * ((i + b) % 2), 9 + i * 7 + b, m['leaves'],
                        (0.45 * math.cos(i * 2.1 + b), 0.45 * math.sin(i * 2.1 + b), 0.1), squash=0.55, rough=0.45)
                 for i in range(3)]
        bushes.append(A.join(blobs, f'bush{b}'))
    _libs['bushes'] = hidden_collection('bushes', bushes)
    grass_mat = _foliage('grass', (0.07, 0.07, 0.025), (0.2, 0.18, 0.07))
    tufts = []
    for b in range(3):
        blades = []
        for i in range(7):
            bl = A.cone(f'blade{b}_{i}', 0.04, 0.0, 1.0, (0, 0, 0.5), grass_mat, 3)
            bl.location = (0.12 * math.cos(i * 0.9 + b), 0.12 * math.sin(i * 0.9 + b), 0.4)
            bl.rotation_euler = (0.35 * math.sin(i * 1.7 + b), 0.35 * math.cos(i * 1.3 + b), 0)
            bl.scale = (1, 1, 0.6 + 0.4 * ((i * 3 + b) % 3) / 2)
            blades.append(bl)
        tufts.append(A.join(blades, f'tuft{b}'))
    _libs['grass'] = hidden_collection('grass', tufts)
    return _libs


def slab(name, radius, depth, mat, segments=48):
    """A cylinder whose TOP face sits at the object's origin, [depth] deep: a body of water
    needs real thickness for its absorption to tint what lies beneath."""
    from mathutils import Matrix
    o = A.cylinder(name, radius, depth, (0, 0, 0), mat, segments)
    o.data.transform(Matrix.Translation((0, 0, -depth / 2)))
    return o


def hex_slab(name, radius, depth, mat):
    """A hex prism matching the tile's own corners, top face at the origin."""
    import bmesh
    bm = bmesh.new()
    top = [bm.verts.new(c) for c in A.hex_corners(radius)]
    f = bm.faces.new(top)
    ext = bmesh.ops.extrude_face_region(bm, geom=[f])
    for v in [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]:
        v.co.z -= depth
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return A.mesh_object(name, bm, [mat], smooth=False)


def rim_fade(x, y, inner=0.6, outer=0.86):
    return 1.0 - A.smoothstep(inner, outer, A.hexdist(x, y))


# ---- The six tiles ---------------------------------------------------------------------------------

def build_tile(kind, state='normal', variant=0, origin=(0, 0, 0), coll=None):
    import zlib
    coll = coll or bpy.context.scene.collection
    seed = zlib.crc32(f'{kind}/{variant}'.encode()) % 1000  # stable across runs, unlike hash()
    t = Tile(origin, seed, coll)
    _seed[0] = seed
    M()
    lib()
    globals()['_' + kind](t, state)
    if state == 'flood':
        _flood(t)
    return t


def _ground(t, name, height_fn, mat_key, state, extra_mats=(), classify=None):
    m = M()
    top = m['ash'] if state == 'ash' else m[mat_key]
    if state == 'ash':
        extra_mats = [m['ash'] for _ in extra_mats]
    obj = A.hex_tile(name, height_fn, top, m['cliff'], seed=t.seed, extra_mats=extra_mats, classify=classify)
    t.put(obj, 0, 0, 0)
    return obj


def _scatter_on(t, ground, name, inst, count, density_fn, size, size_random=0.35, collection=True, tilt=0.0):
    A.weight_group(ground, name, density_fn)
    return A.scatter(ground, name, inst, count, group=name, size=size, size_random=size_random,
                     seed=t.seed + len(name), collection=collection, tilt=tilt)


def _embers(t, ground, count=60):
    _scatter_on(t, ground, 'embers', lib()['embers'], count,
                lambda x, y, z: 0.9 * rim_fade(x, y, 0.5, 0.85), 0.006, 0.6)


def _fields(t, state):
    m = M()
    rng = t.rng
    # three crop strips running north-east, separated by tracks; a farmstead to the north
    ang = math.radians(28)
    ca, sa = math.cos(ang), math.sin(ang)

    def strip(x, y):
        u = x * ca + y * sa
        k = (u + 1.2) / 0.34
        return k - math.floor(k)

    def h(x, y):
        base = 0.012 * A.fbm(x, y, 2.2, 4, t.seed) + 0.01
        furrow = 0.006 * math.sin((x * -sa + y * ca) * 90)
        return (base + furrow) * rim_fade(x, y)

    g = _ground(t, 'fields', h, 'fields', state)

    def crop(x, y, z):
        s = strip(x, y)
        on = 1.0 if 0.12 < s < 0.88 else 0.0
        farm = 1.0 - A.smoothstep(0.16, 0.24, (Vector((x, y)) - Vector((0.05, 0.42))).length)
        return on * rim_fade(x, y, 0.55, 0.8) * (1 - farm)

    if state == 'normal':
        _scatter_on(t, g, 'wheat', lib()['stalk_coll'], 9000, crop, 0.085, 0.35, tilt=0.07)
    elif state == 'ash':
        _scatter_on(t, g, 'stubble', lib()['stubble'], 4500, crop, 0.035, 0.5, tilt=0.15)
        _embers(t, g)
    else:
        _scatter_on(t, g, 'wheat', lib()['stalk_coll'], 5000, crop, 0.065, 0.45, tilt=0.35)
    # farmstead: a long barn and a granary
    house(t, 0.0, 0.45, 0.17, 0.08, 0.055, rot=ang, roof='thatch' if state != 'ash' else 'roof')
    house(t, 0.17, 0.32, 0.07, 0.06, 0.05, rot=ang + 1.57, roof='roof')
    for i in range(5):
        a = rng.uniform(0, 6.28)
        hx, hy = -0.22 + rng.uniform(-0.1, 0.1), 0.38 + rng.uniform(-0.08, 0.08)
        hay = A.cone('hay', 0.022, 0.004, 0.04, (0, 0, 0.02), m['thatch'] if state != 'ash' else m['charred'], 10)
        t.put(hay, hx, hy, 0.0)
    if state == 'normal':
        for i in range(3):
            tree = A.round_tree if False else None
        trees = [round_tree(f'oak_f{i}', seed=t.seed + i) for i in range(2)]
        t.put(trees[0], -0.34, 0.5, 0.0)
        trees[0].scale = (0.22, 0.22, 0.22)
        t.put(trees[1], 0.4, 0.12, 0.0)
        trees[1].scale = (0.18, 0.18, 0.18)


def _forest(t, state):
    m = M()

    def h(x, y):
        return (0.04 + 0.05 * A.fbm(x, y, 1.6, 5, t.seed)) * rim_fade(x, y)

    g = _ground(t, 'forest', h, 'forest', state)

    def dens(x, y, z):
        clear = A.smoothstep(0.12, 0.3, (Vector((x, y)) - Vector((0.0, -0.12))).length)
        return rim_fade(x, y, 0.55, 0.82) * clear

    if state == 'ash':
        _scatter_on(t, g, 'trees', lib()['burnt'], 55, dens, 0.42, 0.3)
        _embers(t, g, 90)
    else:
        _scatter_on(t, g, 'trees', lib()['pines'], 70, dens, 0.42, 0.3)
    # a woodcutter's hut with a log pile in the clearing's north edge
    house(t, 0.12, 0.08, 0.08, 0.06, 0.045, rot=0.4, roof='roof', walls='wood')
    for i in range(4):
        log = A.cylinder('log', 0.01, 0.1, (0, 0, 0), m['bark'], 8)
        log.rotation_euler = (0, math.pi / 2, 0.4)
        t.put(log, -0.06 + i * 0.004, 0.0 + i * 0.012, 0.012 + (i % 2) * 0.008)


def _quarry(t, state):
    m = M()
    peaks = [(Vector((-0.08, 0.28)), 0.58, 1.0), (Vector((0.26, 0.24)), 0.44, 0.7), (Vector((-0.34, 0.0)), 0.34, 0.42)]
    cut = Vector((0.12, -0.02))

    def h(x, y):
        p = Vector((x, y))
        z = 0.0
        for c, r, hgt in peaks:
            d = (p - c).length / r
            z = max(z, hgt * max(0.0, 1 - d) ** 1.25)
        crag = 0.5 + 0.5 * A.fbm(x, y, 3.2, 5, t.seed + 3)
        z *= 0.65 + 0.7 * crag
        z += 0.025 * A.fbm(x, y, 9.0, 3, t.seed)
        # the quarry: an oval bite into the south face, cut in two flat steps
        e = Vector(((p.x - cut.x) / 0.3, (p.y - cut.y) / 0.2)).length
        if e < 1.0 and z > 0.05:
            z = 0.05 if e > 0.55 else 0.015
        return max(0.0, z) * rim_fade(x, y, 0.58, 0.88)

    def in_cut(x, y):
        return ((x - cut.x) / 0.31) ** 2 + ((y - cut.y) / 0.21) ** 2 < 1.0

    def classify(x, y, z, nz):
        # the freshly cut walls and floor of the quarry show pale stone
        if in_cut(x, y) and (nz < 0.75 or z > 0.008):
            return 0
        return None

    g = _ground(t, 'quarry', h, 'quarry', state, extra_mats=[M()['pale_rock']], classify=classify)
    if state != 'ash':
        _scatter_on(t, g, 'grass', lib()['grass'], 260,
                    lambda x, y, z: 0.8 * rim_fade(x, y, 0.5, 0.84) if z < 0.06 and not in_cut(x, y) else 0.0,
                    0.032, 0.5)
        _scatter_on(t, g, 'bushes', lib()['bushes'], 30,
                    lambda x, y, z: 0.6 * rim_fade(x, y, 0.5, 0.8) if 0.03 < z < 0.2 and not in_cut(x, y) else 0.0,
                    0.03, 0.5)
    _scatter_on(t, g, 'scree', lib()['pebbles'], 160,
                lambda x, y, z: 0.9 if in_cut(x, y) else 0.0, 0.012, 0.6)
    # cut blocks and a timber crane at the foot of the cut
    for i in range(6):
        b = A.box('block', (0.05, 0.035, 0.03), mat=m['pale_rock'] if state != 'ash' else m['rock'], bevel=0.003)
        t.put(b, -0.18 + (i % 3) * 0.055, -0.38 + (i // 3) * 0.04, 0.015 + (i // 3) * 0.0, rot=0.2)
    for x, y in [(0.2, -0.3), (0.26, -0.3)]:
        post = A.cylinder('post', 0.006, 0.18, (0, 0, 0.09), m['wood'], 6)
        t.put(post, x, y, 0)
    beam = A.box('beam', (0.18, 0.01, 0.01), mat=m['wood'])
    t.put(beam, 0.2, -0.3, 0.18, rot=0.9)
    for i in range(5):
        r = A.rock('boulder', 0.03, t.seed + i, m['rock'], squash=0.7)
        t.put(r, -0.45 + i * 0.16, -0.05 - (i % 2) * 0.1, 0.01)
    if state == 'ash':
        _embers(t, g, 50)


def _fishery(t, state):
    m = M()
    lc = Vector((0.0, 0.12))

    def h(x, y):
        p = Vector((x, y))
        d = (p - lc).length + 0.06 * A.fbm(x, y, 3.0, 3, t.seed)
        # a shallow lagoon: a sandy shelf, then a deeper channel in the middle
        lagoon = -0.05 * (1 - A.smoothstep(0.38, 0.56, d)) - 0.07 * (1 - A.smoothstep(0.1, 0.36, d))
        dunes = 0.02 * A.fbm(x, y, 2.4, 4, t.seed)
        return (lagoon + dunes) * rim_fade(x, y, 0.6, 0.86)

    g = _ground(t, 'fishery', h, 'fishery', state)

    def shore(x, y, z):
        d = (Vector((x, y)) - lc).length
        return (1 - abs(d - 0.53) / 0.08) * rim_fade(x, y, 0.6, 0.85) if abs(d - 0.53) < 0.08 else 0.0

    if state != 'ash':
        _scatter_on(t, g, 'reeds', lib()['reeds'], 600, shore, 0.055, 0.45)
        _scatter_on(t, g, 'grass', lib()['grass'], 220,
                    lambda x, y, z: 0.7 * rim_fade(x, y, 0.55, 0.84) if (Vector((x, y)) - lc).length > 0.6 else 0,
                    0.03, 0.5)
    if state != 'flood':
        # a thick slab of clear water, so its depth tints the sand below
        water = slab('lagoon', 0.66, 0.16, m['water'] if state != 'ash' else m['flood'], 64)
        t.put(water, lc.x, lc.y, -0.012)
    # stilt huts along the lagoon's south-west shore, boats, drying racks
    for i, (x, y, r) in enumerate([(-0.4, -0.12, 0.3), (-0.16, -0.36, -0.2), (0.4, -0.22, 0.6)]):
        for dx in (-0.025, 0.025):
            for dy in (-0.02, 0.02):
                pole = A.cylinder('stilt', 0.003, 0.08, (0, 0, 0.0), m['wood'], 5)
                t.put(pole, x + dx, y + dy, -0.01)
        house(t, x, y, 0.07, 0.05, 0.035, rot=r, roof='thatch' if state != 'ash' else 'roof', walls='planks')
        t.objs[-3].location.z += 0.03
        t.objs[-2].location.z += 0.03
        t.objs[-1].location.z += 0.03
    for i in range(3):
        hull = A.rock('boat', 1.0, 40 + i, m['planks'], squash=0.35, rough=0.02)
        hull.scale = (0.075, 0.026, 0.03)
        t.put(hull, lc.x - 0.2 + i * 0.2, lc.y + 0.08 - (i % 2) * 0.16, -0.008, rot=0.3 + i * 0.9)
    if state == 'normal':
        # big fish turning just under the surface, silver backs catching the light
        for i in range(5):
            a = i * 1.3 + 0.4
            fish = A.rock('fish', 1.0, 70 + i, m['fish'], squash=0.45, rough=0.05)
            fish.scale = (0.06, 0.02, 0.018)
            t.put(fish, lc.x + 0.32 * math.cos(a) * (0.4 + 0.15 * (i % 3)), lc.y + 0.26 * math.sin(a) * (0.5 + 0.12 * (i % 2)),
                  -0.03, rot=a + 1.4)
    for x, y in [(0.32, 0.38), (0.2, 0.46)]:
        for dx in (-0.04, 0.04):
            p = A.cylinder('rackpole', 0.003, 0.06, (0, 0, 0.03), m['wood'], 5)
            t.put(p, x + dx, y, 0)
        net = A.box('net', (0.08, 0.003, 0.035), mat=m['net'])
        t.put(net, x, y, 0.035)
    if state == 'ash':
        _embers(t, g, 40)


def _clay(t, state):
    m = M()
    pits = [(Vector((-0.24, 0.1)), 0.28), (Vector((0.26, 0.28)), 0.22), (Vector((0.24, -0.24)), 0.2)]

    def h(x, y):
        p = Vector((x, y))
        z = 0.02 * A.fbm(x, y, 2.5, 4, t.seed)
        for c, r in pits:
            d = (p - c).length
            if d < r:
                depth = -0.1 * (1 - (d / r) ** 2)
                z = min(z, 0.025 * math.floor(depth / 0.025))
            elif d < r + 0.07:
                z += 0.03 * (1 - (d - r) / 0.07)  # spoil heaped round the rim
        return z * rim_fade(x, y, 0.6, 0.86)

    g = _ground(t, 'clay', h, 'clay', state)
    if state != 'flood':
        muddy = m['flood']
        for c, r in pits:
            pool = slab('puddle', r * 0.62, 0.08, muddy, 40)
            t.put(pool, c.x, c.y, -0.052)
    # a domed kiln glowing at its mouth, and stacks of drying bricks
    kiln = A.rock('kiln', 0.1, 7, m['clay_brick'], squash=0.8, rough=0.05)
    t.put(kiln, -0.05, 0.42, 0.0)
    mouth = A.box('mouth', (0.035, 0.01, 0.03), mat=m['fire'])
    t.put(mouth, -0.05, 0.355, 0.02)
    A.point_light(t.o + Vector((-0.05, 0.31, 0.05)), 0.25, (1.0, 0.45, 0.12), 0.01)
    for row in range(3):
        for col in range(4):
            br = A.box('brick', (0.05, 0.025, 0.02), mat=m['clay_brick'], bevel=0.0015)
            t.put(br, -0.2 + col * 0.056, -0.4 + row * 0.036, 0.01 + (col % 2) * 0.02, rot=0.1)
    house(t, 0.46, 0.0, 0.07, 0.05, 0.04, rot=-0.5, roof='roof', walls='planks')
    if state == 'ash':
        _embers(t, g, 50)


def _desert(t, state):
    """The barrens: a bare heath rising to an old stone circle round a fire that never goes out."""
    m = M()
    ring = Vector((0.0, 0.1))

    def h(x, y):
        p = Vector((x, y))
        mound = 0.075 * (1 - A.smoothstep(0.05, 0.5, (p - ring).length))
        knolls = 0.03 * max(0.0, A.fbm(x, y, 2.2, 4, t.seed + 5))
        return (mound + knolls + 0.018 * A.fbm(x, y, 6.0, 4, t.seed)) * rim_fade(x, y, 0.6, 0.88)

    g = _ground(t, 'desert', h, 'desert', state)
    # the circle: nine weathered monoliths, two of them fallen
    rng = t.rng
    for i in range(9):
        a = i / 9 * math.tau + 0.2
        x, y = ring.x + 0.27 * math.cos(a), ring.y + 0.23 * math.sin(a)
        if i in (2, 6):
            st = A.rock('fallen', 0.045, t.seed + 40 + i, m['rock'], squash=0.55, rough=0.25)
            st.scale = (2.6, 1.0, 1.0)
            st.rotation_euler.z = a + 1.3
            t.put(st, x, y, h(x, y) + 0.01)
            continue
        tall = rng.uniform(2.3, 3.0)
        st = A.rock('menhir', 0.045, t.seed + 40 + i, m['rock'], squash=tall, rough=0.2)
        st.scale = (1.0, 0.65, 1.0)
        st.rotation_euler = (rng.uniform(-0.1, 0.1), rng.uniform(-0.1, 0.1), a + math.pi / 2)
        t.put(st, x, y, h(x, y) + 0.045 * tall * 0.75)
    # a low altar at the heart with a smouldering fire before it
    altar = A.box('altar', (0.12, 0.06, 0.026), mat=m['rock'], bevel=0.006)
    t.put(altar, ring.x, ring.y + 0.03, h(ring.x, ring.y + 0.03) + 0.022, rot=0.1)
    for dx in (-0.04, 0.04):
        foot = A.box('foot', (0.03, 0.05, 0.02), mat=m['rock'], bevel=0.004)
        t.put(foot, ring.x + dx, ring.y + 0.03, h(ring.x, ring.y) + 0.006, rot=0.1)
    if state != 'flood':
        fx, fy = ring.x + 0.01, ring.y - 0.08
        for i in range(6):
            a = i / 6 * math.tau
            stone = A.rock('hearth', 0.014, t.seed + 60 + i, m['rock'], squash=0.6)
            t.put(stone, fx + 0.035 * math.cos(a), fy + 0.03 * math.sin(a), h(fx, fy) + 0.004)
        ash = A.rock('ashbed', 0.024, 7, m['charred'], squash=0.3, rough=0.3)
        t.put(ash, fx, fy, h(fx, fy) + 0.002)
        for i in range(7):
            a = i * 2.4
            coal = A.rock('coal', 0.0055, 11 + i, m['ember'], squash=0.6, rough=0.3)
            t.put(coal, fx + 0.012 * math.cos(a) * (i % 3), fy + 0.01 * math.sin(a) * (i % 3), h(fx, fy) + 0.007)
        for i in range(3):
            log = A.cylinder('log', 0.006, 0.05, (0, 0, 0), m['charred'], 6)
            log.rotation_euler = (math.pi / 2, 0, i * 2.1)
            t.put(log, fx, fy, h(fx, fy) + 0.01)
        A.point_light(t.o + Vector((fx, fy, h(fx, fy) + 0.05)), 0.18, (1.0, 0.42, 0.12), 0.015)
    # dead trees leaning from the wind, dry heath and scattered stones
    for i, (x, y, lean) in enumerate([(-0.46, -0.08, 0.25), (0.42, -0.18, -0.3), (-0.12, -0.48, 0.15)]):
        tr = dead_tree(f'dead{i}', t.seed + i, mat=m['bark'])
        tr.scale = (0.6, 0.6, 0.6)
        tr.rotation_euler = (lean * 0.4, 0.05, i * 2.0)
        t.put(tr, x, y, h(x, y) - 0.005)
    if state != 'ash':
        _scatter_on(t, g, 'heath', lib()['grass'], 420,
                    lambda x, y, z: (0.75 if (Vector((x, y)) - ring).length > 0.32 else 0.12) * rim_fade(x, y, 0.5, 0.84),
                    0.042, 0.6)
    _scatter_on(t, g, 'stones', lib()['pebbles'], 90,
                lambda x, y, z: 0.6 * rim_fade(x, y, 0.5, 0.86), 0.014, 0.7)
    for i in range(5):
        x, y = -0.42 + i * 0.2, -0.3 + (i % 2) * 0.16
        r = A.rock('boulder', 0.04, t.seed + 20 + i, m['rock'], squash=0.6)
        t.put(r, x, y, h(x, y) + 0.008)
    if state == 'ash':
        _embers(t, g, 40)


def _flood(t):
    m = M()
    # a slab of muddy water filling the tile up to just above its rim
    water = hex_slab('flood', 0.99, 0.1, m['flood'])
    t.put(water, 0, 0, 0.032)
    scum = hex_slab('scum', 0.985, 0.001, m['scum'])
    t.put(scum, 0, 0, 0.0335)
    # what the water carried off: planks, a barrel, a broken fence and a drifting log
    for i in range(7):
        deb = A.box('plank', (0.07, 0.016, 0.006), mat=m['planks'])
        t.put(deb, t.rng.uniform(-0.5, 0.5), t.rng.uniform(-0.5, 0.4), 0.034, rot=t.rng.uniform(0, 3))
    barrel = A.cylinder('barrel', 0.018, 0.04, (0, 0, 0), m['wood'], 10)
    barrel.rotation_euler = (math.pi / 2, 0, 0.6)
    t.put(barrel, t.rng.uniform(-0.4, 0.4), t.rng.uniform(-0.45, -0.2), 0.034)
    log = A.cylinder('log', 0.012, 0.16, (0, 0, 0), m['bark'], 8)
    log.rotation_euler = (math.pi / 2, 0, 1.9)
    t.put(log, t.rng.uniform(-0.35, 0.35), t.rng.uniform(-0.1, 0.3), 0.034)
    for k in range(4):
        rail = A.box('rail', (0.006, 0.006, 0.04), mat=m['wood'])
        rail.rotation_euler = (0.35 * (k % 2 - 0.5), 0, 0)
        t.put(rail, 0.3 + k * 0.03, -0.35, 0.045)
