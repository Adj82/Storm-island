"""Player pieces and board tokens, built in Blender from code and rendered as sprites.

Each piece is modelled at its board anchor (a corner for buildings, a side's midpoint for
tunnels, a tile's centre for the totem and plaque) standing on z = 0, and rendered over an
invisible shadow catcher so its contact shadow comes with the sprite.
Ownership must read at a glance on a small screen, so every player piece carries a large
area of its owner's colour facing the camera (painted roof tiles, a hanging banner) and a
warm light: in this dark palette, firelight marks where people live.
"""
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

import isle_art as A
import tiles as T

COLOURS = A.PLAYER_COLOURS


# ---- Materials ------------------------------------------------------------------------------------

_P = {}


def P():
    """Piece materials (on top of the tile materials in tiles.M())."""
    if _P:
        return _P
    m = T.M()
    _P['stone'] = A.tex_material('keep_stone', 'castle_wall_slates', 9.0, bump=0.5, brightness=0.7, sat=0.5)
    _P['blocks'] = A.tex_material('keep_blocks', 'medieval_blocks_02', 9.0, bump=0.6, brightness=0.75, sat=0.5)
    _P['mossy'] = A.tex_material('mossy', 'mossy_stone_wall', 8.0, bump=0.6, brightness=0.6)
    _P['earth'] = A.tex_material('berm', 'forest_ground_04', 4.0, bump=0.4, brightness=0.55)
    _P['iron'] = A.flat_material('iron', (0.035, 0.032, 0.03), 0.45, metallic=1.0)
    _P['bronze'] = A.flat_material('bronze', (0.32, 0.18, 0.07), 0.35, metallic=1.0)
    _P['basalt'] = A.tex_material('basalt', 'dark_rock', 6.0, bump=0.7, brightness=0.45, sat=0.2)
    _P['wood'] = m['wood']
    _P['planks'] = m['planks']
    _P['fire'] = A.emissive('flame', (1.0, 0.36, 0.05), 6.0)
    _P['window'] = m['window']
    _P['ember'] = m['ember']
    _P['bone'] = m['bone']
    _P['rock'] = m['rock']
    _P['dark'] = A.flat_material('doorway', (0.005, 0.004, 0.004), 0.9)
    _P['eyes'] = A.emissive('spirit', (0.25, 1.0, 0.75), 18.0)
    _P['runes'] = A.emissive('runes', (0.2, 0.9, 0.7), 4.0)
    return _P


def painted(name, colour, tid='roof_slates_02', scale=9.0, gain=2.3):
    """A texture's detail in a player's colour: greyscale texture times the colour."""
    key = ('painted', name)
    if key in A._mat_cache:
        return A._mat_cache[key]
    m, nd = A.new_material(name)
    s = A.pbr_set(nd, tid, scale, sat=0.0)
    mm = nd.n.new('ShaderNodeMixRGB')
    mm.blend_type = 'MULTIPLY'
    mm.inputs['Fac'].default_value = 1.0
    nd.link(s['color'], mm.inputs['Color1'])
    k = min(gain, 1.0 / max(colour))  # brighten evenly so the hue stays true
    mm.inputs['Color2'].default_value = (*[c * k for c in colour], 1)
    A.finish(nd, mm.outputs['Color'], s.get('rough', 0.6), s.get('height'), 0.4)
    A._mat_cache[key] = m
    return m


def cloth(name, colour):
    key = ('cloth', name)
    if key not in A._mat_cache:
        A._mat_cache[key] = A.cloth_material(name, colour)
    return A._mat_cache[key]


# ---- Shapes -------------------------------------------------------------------------------------

def mesh(name, bm, mats, smooth=False):
    return A.mesh_object(name, bm, mats, smooth=smooth)


def pyramid_roof(name, w, d, h, mat, overhang=0.015):
    bm = bmesh.new()
    w2, d2 = w / 2 + overhang, d / 2 + overhang
    base = [bm.verts.new(p) for p in [(-w2, -d2, 0), (w2, -d2, 0), (w2, d2, 0), (-w2, d2, 0)]]
    top = bm.verts.new((0, 0, h))
    for i in range(4):
        bm.faces.new((base[i], base[(i + 1) % 4], top))
    bm.faces.new(list(reversed(base)))
    return mesh(name, bm, [mat])


def gable_roof(name, w, d, h, mat, overhang=0.014):
    return T._gable_roof(name, w, d, h, mat, overhang)


def banner(name, colour, w, h, at, facing=0.0, sway=0.012, tails=True):
    """A cloth banner hanging from a crossbar, facing south (the camera) unless turned."""
    bm = bmesh.new()
    nx, nz = 6, 10
    verts = {}
    for i in range(nx + 1):
        for j in range(nz + 1):
            u, v = i / nx, j / nz
            x = (u - 0.5) * w
            z = -v * h
            if tails and j == nz:
                # a swallow-tail cut along the bottom edge
                z += h * 0.22 * (1 - abs(u - 0.5) * 2)
            y = sway * math.sin(u * math.pi * 1.6 + v * 2.0) * v
            verts[i, j] = bm.verts.new((x, y, z))
    for i in range(nx):
        for j in range(nz):
            bm.faces.new((verts[i, j], verts[i + 1, j], verts[i + 1, j + 1], verts[i, j + 1]))
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.002)
    o = mesh(name, bm, [cloth(f'cloth_{name}', colour)], smooth=True)
    bar = A.cylinder(name + '_bar', 0.0035, w * 1.2, (0, 0, 0), P()['wood'], 6)
    bar.rotation_euler = (0, math.pi / 2, 0)
    A.apply_transforms(bar)
    o = A.join([o, bar], name)
    o.location = Vector(at)
    o.rotation_euler.z = facing
    return o


def crenellate(objs, cx, cy, z, w, d, size, mat):
    """Merlons round the top of a w x d wall at height z."""
    n_w = max(2, int(w / (size * 2)))
    n_d = max(2, int(d / (size * 2)))
    for i in range(n_w + 1):
        x = cx - w / 2 + i * w / n_w
        for y in (cy - d / 2, cy + d / 2):
            objs.append(A.box('merlon', (size, size, size * 1.2), (x, y, z + size * 0.6), mat, bevel=0.001))
    for j in range(1, n_d):
        y = cy - d / 2 + j * d / n_d
        for x in (cx - w / 2, cx + w / 2):
            objs.append(A.box('merlon', (size, size, size * 1.2), (x, y, z + size * 0.6), mat, bevel=0.001))


def brazier(objs, x, y, z, scale=1.0, light=0.35):
    p = P()
    s = scale
    objs.append(A.cylinder('brazier_leg', 0.006 * s, 0.06 * s, (x, y, z + 0.03 * s), p['iron'], 6))
    objs.append(A.cylinder('brazier_bowl', 0.026 * s, 0.018 * s, (x, y, z + 0.066 * s), p['iron'], 12, radius2=0.034 * s))
    flame = A.rock('flame', 0.016 * s, 3, p['fire'], (x, y, z + 0.08 * s), squash=1.6, rough=0.45)
    objs.append(flame)
    A.point_light((x, y, z + 0.11 * s), light, (1.0, 0.5, 0.16), 0.01)


# ---- Buildings ------------------------------------------------------------------------------------

def bunker(colour_name, home=False):
    """A squat stone blockhouse dug half into an earth bank, roofed in its owner's colour."""
    p = P()
    col = COLOURS[colour_name]
    objs = []
    rng = random.Random(7)
    # the earth bank it is dug into
    berm = A.rock('berm', 0.17, 21, p['earth'], (0.0, 0.02, -0.01), squash=0.32, rough=0.18)
    berm.scale = (1.15, 1.0, 1.0)
    objs.append(berm)
    # the blockhouse
    w, d, h = 0.2, 0.15, 0.085
    objs.append(A.box('bunker_body', (w, d, h), (0, 0, h / 2), p['blocks'], bevel=0.004))
    # a heavy lintel band of darker stone
    objs.append(A.box('bunker_band', (w + 0.01, d + 0.01, 0.018), (0, 0, h - 0.004), p['stone'], bevel=0.002))
    roof = pyramid_roof('bunker_roof', w, d, 0.075, painted(f'roof_{colour_name}', col))
    roof.location = (0, 0, h + 0.005)
    objs.append(roof)
    # firing slits and an iron-studded door on the south face (towards the camera)
    for x in (-0.065, 0.065):
        objs.append(A.box('slit', (0.026, 0.004, 0.009), (x, -d / 2 - 0.001, h * 0.62), p['window']))
    objs.append(A.box('door', (0.04, 0.006, 0.055), (0, -d / 2 - 0.002, 0.028), p['planks']))
    objs.append(A.box('door_frame', (0.052, 0.004, 0.062), (0, -d / 2 - 0.0005, 0.031), p['stone']))
    # a pennant on a pole at the north-east corner
    pole_h = 0.25 if not home else 0.3
    objs.append(A.cylinder('pole', 0.004, pole_h, (w / 2 - 0.01, d / 2 - 0.01, pole_h / 2), p['wood'], 6))
    objs.append(banner('pennant', col, 0.07, 0.1 if not home else 0.12,
                       (w / 2 - 0.01, d / 2 - 0.016, pole_h - 0.008)))
    # sandbags of stone round the front
    for i in range(5):
        a = math.radians(200 + i * 35)
        r = A.rock('bank_stone', 0.018, 40 + i, p['rock'], squash=0.6)
        r.location = (0.15 * math.cos(a) * 1.1, 0.12 * math.sin(a), 0.006)
        objs.append(r)
    if home:
        # the Home: a burning brazier by the door and a gilded finial on the pole
        brazier(objs, -0.072, -0.115, 0.0, 1.0, 0.45)
        objs.append(A.rock('finial', 0.01, 2, p['bronze'], (w / 2 - 0.01, d / 2 - 0.01, pole_h + 0.006), squash=1.0, rough=0.05))
    return objs


def stronghold(colour_name, home=False):
    """A stone keep with a corner turret and a hall, its roofs and banner in its owner's colour."""
    p = P()
    col = COLOURS[colour_name]
    roof_mat = painted(f'roof_{colour_name}', col)
    objs = []
    # the plinth: a low stone platform so the keep sits proud of the ground
    objs.append(A.box('plinth', (0.29, 0.22, 0.03), (0, 0.01, 0.015), p['mossy'], bevel=0.005))
    # the hall to the west, with a gabled roof
    hw, hd, hh = 0.15, 0.1, 0.085
    objs.append(A.box('hall', (hw, hd, hh), (-0.07, 0.04, 0.03 + hh / 2), p['blocks'], bevel=0.003))
    gr = gable_roof('hall_roof', hw, hd, 0.06, roof_mat)
    gr.location = (-0.07, 0.04, 0.03 + hh)
    objs.append(gr)
    # the keep tower
    kw, kh = 0.13, 0.24
    kx, ky = 0.06, -0.01
    objs.append(A.box('keep', (kw, kw, kh), (kx, ky, 0.03 + kh / 2), p['blocks'], bevel=0.003))
    objs.append(A.box('keep_band', (kw + 0.012, kw + 0.012, 0.016), (kx, ky, 0.03 + kh - 0.004), p['stone'], bevel=0.002))
    crenellate(objs, kx, ky, 0.03 + kh + 0.004, kw + 0.01, kw + 0.01, 0.018, p['stone'])
    # the corner turret with a tall conical roof
    tx, ty, th = kx + 0.075, ky + 0.07, 0.27
    objs.append(A.cylinder('turret', 0.035, th, (tx, ty, 0.03 + th / 2), p['blocks'], 14))
    cone = A.cone('turret_roof', 0.046, 0.0, 0.13, (tx, ty, 0.03 + th + 0.065), roof_mat, 14)
    objs.append(cone)
    # lit windows and a great door
    for z in (0.12, 0.2):
        objs.append(A.box('win', (0.014, 0.004, 0.024), (kx, ky - kw / 2 - 0.001, z), p['window']))
    objs.append(A.box('win', (0.012, 0.004, 0.02), (tx, ty - 0.036, 0.22), p['window']))
    for x in (-0.11, -0.04):
        objs.append(A.box('hall_win', (0.012, 0.004, 0.022), (x, 0.04 - hd / 2 - 0.001, 0.075), p['window']))
    objs.append(A.box('gate', (0.045, 0.006, 0.06), (kx, ky - kw / 2 - 0.002, 0.06), p['planks']))
    # the owner's banner hung down the keep's south face
    objs.append(banner('keep_banner', col, 0.07, 0.12, (kx, ky - kw / 2 - 0.006, 0.03 + kh - 0.02), sway=0.004))
    # an iron spike on the turret's spire
    objs.append(A.cone('spike', 0.004, 0.0, 0.05, (tx, ty, 0.03 + th + 0.15), p['iron'], 6))
    if home:
        # the Home keeps a beacon burning on its battlements
        brazier(objs, kx, ky, 0.03 + kh + 0.006, 1.2, 0.6)
    else:
        objs.append(A.box('keep_floor', (kw - 0.01, kw - 0.01, 0.006), (kx, ky, 0.03 + kh + 0.003), p['stone']))
    return objs


def ruin():
    """What an Apocalypse leaves of a Bunker: broken walls and scorched rubble."""
    p = P()
    objs = []
    rng = random.Random(4)
    objs.append(A.rock('rubble', 0.15, 31, p['earth'], (0, 0.01, -0.02), squash=0.3, rough=0.25))
    for i, (x, y, w, h) in enumerate([(-0.07, 0.04, 0.06, 0.07), (0.05, 0.05, 0.08, 0.045), (0.08, -0.03, 0.03, 0.03)]):
        b = A.box('wall_stub', (w, 0.03, h), (x, y, h / 2), p['blocks'], bevel=0.003)
        b.rotation_euler = (rng.uniform(-0.15, 0.15), rng.uniform(-0.2, 0.2), rng.uniform(-0.3, 0.3))
        objs.append(b)
    for i in range(14):
        r = A.rock('rubble_stone', rng.uniform(0.01, 0.024), 60 + i, p['blocks'], squash=0.6)
        a = rng.uniform(0, math.tau)
        d = rng.uniform(0.02, 0.15)
        r.location = (d * math.cos(a), d * math.sin(a) * 0.8, 0.008)
        objs.append(r)
    for i in range(6):
        e = A.rock('ember', 0.006, 80 + i, p['ember'], squash=0.5)
        a = rng.uniform(0, math.tau)
        e.location = (0.09 * math.cos(a), 0.07 * math.sin(a), 0.01)
        objs.append(e)
    return objs


# ---- Tunnels -------------------------------------------------------------------------------------

TUNNEL_LENGTH = 0.5
VAULT_SQUASH = 0.62


def tunnel(colour_name, angle_deg):
    """A covered passage dug along a tile side: a low vault of tiles in the owner's colour
    between stone ribs, with dark arched mouths at both ends. Modelled along X, then turned."""
    p = P()
    col = COLOURS[colour_name]
    objs = []
    L = TUNNEL_LENGTH
    r = 0.072

    def along_x(o, squash=True):
        # cylinders are built along Z: lay them along X, flattened top to bottom
        o.rotation_euler = (0, math.pi / 2, 0)
        if squash:
            o.scale = (VAULT_SQUASH, 1.0, 1.0)
        return o

    objs.append(A.box('track', (L + 0.04, 0.18, 0.006), (0, 0, 0.0), p['earth'], bevel=0.002))
    objs.append(along_x(A.cylinder('vault', r, L - 0.04, (0, 0, 0), painted(f'vault_{colour_name}', col, 'roof_slates_02', 14.0), 20)))
    n = 4
    for i in range(n + 1):
        x = -L / 2 + 0.02 + i * (L - 0.04) / n
        big = i in (0, n)
        objs.append(along_x(A.cylinder('rib', r + (0.014 if big else 0.006), 0.03 if big else 0.014, (x, 0, 0), p['blocks'], 20)))
    for sx in (-1, 1):
        objs.append(along_x(A.cylinder('mouth', r * 0.74, 0.004, (sx * (L / 2 - 0.004), 0, 0), p['dark'], 16)))
        lx = sx * (L / 2 - 0.014)
        objs.append(A.box('lantern', (0.012, 0.012, 0.016), (lx, -0.03, r * VAULT_SQUASH + 0.03), p['window']))
        objs.append(A.cylinder('lantern_post', 0.0025, 0.05, (lx, -0.03, r * VAULT_SQUASH + 0.0), p['iron'], 5))
    pivot = bpy.data.objects.new('tunnel_pivot', None)
    A.link(pivot)
    for o in objs:
        o.parent = pivot
    pivot.rotation_euler.z = math.radians(angle_deg)
    return objs


# ---- Tokens --------------------------------------------------------------------------------------

def totem():
    """The totem: a carved storm-pole on a stone plinth. Three stacked heads of painted wood with
    burning spirit eyes, a thunderbird with spread wings on top, rune bands, and a brazier on
    each side of the plinth."""
    p = P()
    objs = []
    wood = A.tex_material('totem wood', 'medieval_wood', 9.0, rough=0.6, bump=0.4, brightness=0.9)
    red = A.flat_material('totem red', (0.42, 0.05, 0.03), rough=0.6)
    teal = A.flat_material('totem teal', (0.03, 0.28, 0.26), rough=0.6)
    cream = A.flat_material('totem cream', (0.6, 0.52, 0.38), rough=0.7)
    stone = A.tex_material('totem stone', 'castle_wall_slates', 6.0, bump=0.4, brightness=0.55, sat=0.3)
    fire = A.emissive('brazier fire', (1.0, 0.32, 0.04), 5.0)
    eyes = A.emissive('totem eyes', (0.2, 1.0, 0.8), 6.0)
    # the plinth: cairn stones round a squat octagonal step
    for i in range(9):
        a = i / 9 * math.tau
        objs.append(A.rock('cairn', 0.03, 90 + i, p['rock'], (0.12 * math.cos(a), 0.1 * math.sin(a), 0.01), squash=0.6))
    objs.append(A.cylinder('plinth', 0.1, 0.05, (0, 0, 0.025), stone, 8))
    objs.append(A.cylinder('plinth top', 0.085, 0.025, (0, 0, 0.062), stone, 8))
    # three carved heads, each a little narrower than the one below
    z = 0.075
    heads = [(0.068, 0.15, red), (0.062, 0.14, teal), (0.058, 0.13, red)]
    for k, (r, h, paint) in enumerate(heads):
        objs.append(A.cylinder('head', r, h, (0, 0, z + h / 2), wood, 20, radius2=r * 0.92))
        objs.append(A.cylinder('band', r + 0.004, 0.016, (0, 0, z + 0.012), paint, 20))
        objs.append(A.box('rune', (r * 1.4, 0.004, 0.006), (0, -r - 0.002, z + 0.03), p['runes']))
        # the face: a heavy brow, two burning eyes, a beaked nose, a wide mouth
        fz = z + h * 0.62
        objs.append(A.box('brow', (r * 1.7, 0.028, 0.02), (0, -r * 0.86, fz + 0.022), paint, bevel=0.004))
        for x in (-r * 0.42, r * 0.42):
            objs.append(A.box('eye socket', (0.026, 0.01, 0.018), (x, -r * 0.93, fz), cream, bevel=0.003))
            objs.append(A.box('eye', (0.014, 0.006, 0.01), (x, -r * 0.98, fz), eyes))
        nose = A.cone('beak', 0.016, 0.0, 0.05, (0, -r - 0.012, fz - 0.028), paint, 8)
        nose.rotation_euler = (math.radians(100), 0, 0)
        objs.append(nose)
        objs.append(A.box('mouth', (r * 1.1, 0.012, 0.014), (0, -r * 0.95, fz - 0.06), cream, bevel=0.003))
        z += h
    # the thunderbird: a head with a hooked beak and wings spread wide
    objs.append(A.cylinder('bird', 0.05, 0.07, (0, 0, z + 0.035), wood, 16, radius2=0.035))
    for x in (-0.022, 0.022):
        objs.append(A.box('bird eye', (0.012, 0.006, 0.01), (x, -0.045, z + 0.05), eyes))
    beak = A.cone('hooked beak', 0.02, 0.0, 0.07, (0, -0.075, z + 0.03), red, 8)
    beak.rotation_euler = (math.radians(115), 0, 0)
    objs.append(beak)
    for sx in (-1, 1):
        for i, (w, paint) in enumerate(((0.17, teal), (0.13, red), (0.09, cream))):
            wing = A.box('wing', (w, 0.012, 0.045 - i * 0.008), (sx * (0.05 + w / 2), 0.0, z + 0.01 - i * 0.035), paint,
                         bevel=0.003)
            wing.rotation_euler = (0, sx * -0.35, 0)
            objs.append(wing)
    # braziers either side: iron bowls of fire on short legs
    for sx in (-1, 1):
        at = (sx * 0.17, -0.02, 0.0)
        objs.append(A.cylinder('brazier leg', 0.008, 0.09, (at[0], at[1], 0.045), p['rock'], 6))
        objs.append(A.cone('brazier', 0.025, 0.04, 0.03, (at[0], at[1], 0.1), p['rock'], 12))
        flame = A.cone('flame', 0.03, 0.0, 0.07, (at[0], at[1], 0.145), fire, 10)
        objs.append(flame)
        A.point_light((at[0], at[1] - 0.03, 0.17), 0.05, (1.0, 0.5, 0.15), 0.01)
    A.point_light((0, -0.15, z - 0.1), 0.05, (0.25, 1.0, 0.75), 0.02)
    return objs


def plaque(hot=False):
    """The number plaque: an eight-sided slate set in an iron bezel, lying on the ground.
    The game paints the number and odds notches on it; [hot] gives the ember-lit rim used for
    the likeliest rolls."""
    p = P()
    objs = []

    def octagon(name, rx, ry, h, mat, z):
        bm = bmesh.new()
        pts = []
        for i in range(8):
            a = math.radians(22.5 + 45 * i)
            pts.append(bm.verts.new((rx * math.cos(a), ry * math.sin(a), 0)))
        f = bm.faces.new(pts)
        ext = bmesh.ops.extrude_face_region(bm, geom=[f])
        for v in [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]:
            v.co.z = h
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bmesh.ops.bevel(bm, geom=[e for e in bm.edges], offset=0.004, segments=2, affect='EDGES')
        o = mesh(name, bm, [mat])
        o.location.z = z
        return o

    objs.append(octagon('bezel', 0.2, 0.2, 0.026, p['iron'], 0.0))
    stone = A.tex_material('plaque_stone', 'castle_wall_slates', 5.0, bump=0.25, brightness=0.17, sat=0.2)
    objs.append(octagon('face', 0.168, 0.168, 0.032, stone, 0.0))
    # rivets in the bezel's corners
    for i in range(8):
        a = math.radians(22.5 + 45 * i)
        objs.append(A.rock('rivet', 0.007, i, p['bronze'], (0.186 * math.cos(a), 0.186 * math.sin(a), 0.026), squash=0.6, rough=0.02))
    if hot:
        # embers glowing in the seam between bezel and face
        glow = octagon('seam', 0.18, 0.18, 0.029, A.emissive('seam_glow', (1.0, 0.33, 0.04), 3.5), 0.0)
        objs.append(glow)
        A.point_light((0, -0.25, 0.08), 0.08, (1.0, 0.4, 0.1), 0.05)
    return objs


# ---- Rendering ------------------------------------------------------------------------------------

PIECE_SCALE = 1.3  # pieces are drawn a little larger than life so they read on a phone
BUILDING_SCALE = 1.75  # bunkers and strongholds larger still: they are what a player looks for


def enlarge(k=PIECE_SCALE):
    """Scale the built piece about the anchor (lights move, they do not grow)."""
    for o in bpy.data.objects:
        if o.parent is not None or o.name.startswith('catcher') or o.type in ('CAMERA',):
            continue
        if o.type == 'LIGHT':
            if o.data.type != 'SUN':
                o.location = o.location * k
            continue
        o.location = o.location * k
        o.scale = o.scale * k


def fresh_scene():
    A.reset()
    _P.clear()
    T._M.clear()
    T._libs.clear()
    A._mat_cache.clear()
    A.lighting()
    catcher = A.box('catcher', (8, 8, 0.002), (0, 0, -0.001))
    catcher.is_shadow_catcher = True


def render_all(entries, shoot, wanted, ppu):
    for colour in COLOURS:
        for kind, fn in (('bunker', bunker), ('stronghold', stronghold)):
            for home in (False, True):
                name = f'{kind}{"_home" if home else ""}_{colour}'
                if not wanted(kind, colour, name):
                    continue
                fresh_scene()
                fn(colour, home)
                enlarge(BUILDING_SCALE)
                shoot(name, 'pieces', 2.16, 1.86, 0.5, entries)
        for ang in (30, 90, 150):
            name = f'tunnel{ang}_{colour}'
            if not wanted('tunnel', colour, name):
                continue
            fresh_scene()
            tunnel(colour, ang)
            enlarge()
            shoot(name, 'pieces', 1.1, 0.75, 0.45, entries)
    for name, build, frame in (('totem', totem, (1.4, 1.25, 0.35)), ('ruin', ruin, (1.0, 0.5, 0.3)),
                               ('plaque', lambda: plaque(False), (0.6, 0.3, 0.26)),
                               ('plaque_hot', lambda: plaque(True), (0.6, 0.3, 0.26))):
        if not wanted(name):
            continue
        fresh_scene()
        build()
        enlarge()
        shoot(name, 'pieces', *frame, entries)
