"""A harbour for the real-time board: a small timber pier at the foot of a coast tile's wall, with
a ladder up the wall, a lantern on a post at its end, a rowboat moored alongside and the cargo of
its trade stacked on the planks. The game has nine (lib/isles/game.dart _makeHarbours): four
general ones (any goods, 3:1) and one for each resource (2:1), so the cargo comes in six kinds,
one object each (cargo_any, cargo_wheat, cargo_wood, cargo_stone, cargo_fish, cargo_clay); the
viewer shows the one a harbour trades in.

Its own frame: the wall face is the plane x = 0, the sea out along +x, the island's ground at
z = 0 and the sea at C.SEA. The viewer stands it at the middle of a coast side, facing out.
    "<blender.exe>" -b --factory-startup --python tools/art/board3d/export_tile.py -- harbour
"""
import math

import bmesh
from mathutils import Matrix, Vector

import common as C
import lived
from fishing import basket, fish, jetty, rowboat, wood
from props import barrel, block, crate, lantern, lantern_post, log, sack

DECK = C.SEA + 0.075              # the pier's planks: a metre and a half over the water (before SCALE)
SCALE = 1.5                       # the whole harbour drawn larger than life about the sea, so it reads from afar
END = 0.30                        # how far it reaches out from the wall
M = 0.047                         # a metre


def mats():
    m = {
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'rope': C.material('rope', rough=0.8),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'fish': C.material('fish', rough=0.25, metallic=0.35),
        'straw': C.material('straw', 'thatch_roof_angled', rough=0.8, normal=0.8, gain=0.72),
        'bark': C.material('bark_logs', 'bark_brown_02', rough=0.6, normal=1.0),
        'wood_end': C.material('wood_end', rough=0.6),
        'cut': C.material('cut_stone', 'moon_dusted_01', rough=0.55, normal=0.5, gain=0.5, grey=True),
        'stone': C.material('fieldstone', 'castle_wall_slates', rough=0.45, normal=1.0),
        'cloth': C.material('sailcloth', rough=0.75),
    }
    return lived.mats(m)


def ladder(m, coll, bot):
    """Timber ladder from the pier (at [bot]) up the wall to the ground."""
    bm = bmesh.new()
    x, top = 0.018, 0.012
    for s in (-1, 1):
        C.box_into(bm, (0.008, 0.008, top - bot), (x, s * 0.025, (top + bot) / 2))
    k = 0
    z = bot + 0.016
    while z < top - 0.006:
        C.box_into(bm, (0.005, 0.05, 0.005), (x, 0, z))
        z += 0.026
        k += 1
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.26, 0.2, 0.15), (0.46, 0.37, 0.28), max(0.0, n.z)))
    return C.mesh_object('harbour_ladder', bm, [m['planks']], coll, smooth=False)


def bollards(m, coll):
    """Two stout mooring posts at the pier's end and a coil of rope on the planks."""
    bm = bmesh.new()
    for y in (-0.03, 0.03):
        C.cone_into(bm, 0.008, 0.009, 0.03, 8, at=(END - 0.03, y, DECK))
        C.cone_into(bm, 0.0105, 0.0105, 0.004, 8, at=(END - 0.03, y, DECK + 0.03))
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.22, 0.17, 0.12), (0.4, 0.32, 0.24), max(0.0, n.z)))
    C.mesh_object('harbour_bollards', bm, [m['planks']], coll)
    bm = bmesh.new()                                                 # the coil, and the line to the boat
    for k in range(3):
        bmesh.ops.create_cone(bm, cap_ends=False, segments=14, radius1=0.012 - k * 0.002, radius2=0.012 - k * 0.002,
                              depth=0.003, matrix=Matrix.Translation((END - 0.07, -0.022, DECK + 0.004 + k * 0.003)))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: (0.52, 0.45, 0.34))
    C.mesh_object('harbour_rope', bm, [m['rope']], coll)


def cargo(kind, m, coll, protos, rng):
    """What lies on the planks, by what the harbour trades: (proto, (x, y), rot, scale) on the deck."""
    items = []
    z = DECK + 0.004
    if kind == 'wheat':                                              # sacks of grain and a stook of sheaves
        sk = [sack(f'h_sack_{i}', 30 + i, m, protos) for i in range(2)]
        for i, (x, y) in enumerate(((0.06, -0.022), (0.085, -0.02), (0.072, 0.018), (0.12, -0.024))):
            items.append((sk[i % 2], (x, y, z), rng.uniform(0, 6.28), 0.9))
        bm = bmesh.new()
        for k in range(5):
            a = k * 2 * math.pi / 5
            C.cone_into(bm, 0.006, 0.004, 0.05, 6, at=(0.0, 0.0, 0.0),
                        rot=Matrix.Translation((math.cos(a) * 0.006, math.sin(a) * 0.006, 0))
                        @ Matrix.Rotation(0.18, 4, Vector((-math.sin(a), math.cos(a), 0))))
        C.box_uv(bm, 8.0)
        bm.normal_update()
        C.paint(bm, lambda co, n, f: C.lerp((0.5, 0.38, 0.16), (0.86, 0.7, 0.36), min(1.0, co.z / 0.05)))
        st = C.mesh_object('h_stook', bm, [m['straw']], protos)
        items.append((st, (0.16, 0.02, z), 0.3, 1.0))
    elif kind == 'wood':                                             # a stack of logs, lashed
        lg = log('h_log', m, protos, r=0.011, length=0.1)
        for row, n in ((0, 3), (1, 2), (2, 1)):
            for k in range(n):
                y = (k - (n - 1) / 2) * 0.022
                items.append((lg, (0.1 + rng.uniform(-0.004, 0.004), y, z + row * 0.019 - 0.002), math.pi / 2 + rng.uniform(-0.06, 0.06), 1.0))
    elif kind == 'stone':                                            # dressed blocks, ready to load
        bl = [block(f'h_block_{i}', 40 + i, m, protos, size=(0.034, 0.024, 0.02)) for i in range(2)]
        spots = [((0.07, -0.016, 0), 0.05), ((0.07, 0.016, 0), -0.04), ((0.108, -0.016, 0), 0.0), ((0.108, 0.016, 0), 0.08),
                 ((0.088, 0.0, 0.02), 0.1), ((0.15, 0.0, 0), 1.4)]
        for i, ((x, y, dz), r) in enumerate(spots):
            items.append((bl[i % 2], (x, y, z + dz), r, 1.0))
    elif kind == 'fish':                                             # baskets of the catch, a barrel of salt
        bk = basket('h_basket', m, protos)
        fs = [fish(f'h_fish_{i}', 50 + i, m, protos) for i in range(2)]
        for (x, y) in ((0.07, -0.018), (0.1, 0.02)):
            items.append((bk, (x, y, z), rng.uniform(0, 6.28), 1.0))
            for k in range(4):
                a, rr = rng.uniform(0, 6.28), 0.01 * math.sqrt(rng.random())
                items.append((fs[k % 2], (x + math.cos(a) * rr, y + math.sin(a) * rr, z + 0.022 + (k // 2) * 0.004), rng.uniform(0, 6.28), 0.85))
        items.append((barrel('h_barrel', m, protos), (0.15, -0.02, z), 0.4, 0.9))
    elif kind == 'clay':                                             # stacked bricks and a few pots
        bm = bmesh.new()
        for row in range(3):
            for k in range(4):
                for j in range(2):
                    C.box_into(bm, (0.012, 0.024, 0.008), (0.06 + k * 0.013, (j - 0.5) * 0.026 + (0.006 if row % 2 else 0),
                                                         0.004 + row * 0.0085))
        C.box_uv(bm, 10.0)
        bm.normal_update()
        C.paint(bm, lambda co, n, f: C.lerp((0.32, 0.15, 0.09), (0.55, 0.27, 0.15), 0.5 + 0.5 * math.sin(co.x * 900 + co.z * 400)))
        br = C.mesh_object('h_bricks', bm, [m['terracotta']], protos, smooth=False)
        items.append((br, (0.0, 0.0, z), 0.0, 1.0))
        bm = bmesh.new()
        prof = [(0.0, 0.0), (0.009, 0.0), (0.013, 0.01), (0.011, 0.022), (0.006, 0.026), (0.007, 0.03)]
        rings = []
        for r, hh in prof:
            rings.append([bm.verts.new((math.cos(a) * r, math.sin(a) * r, hh)) for a in (k * 2 * math.pi / 10 for k in range(10))])
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(10):
                bm.faces.new((r0[k], r0[(k + 1) % 10], r1[(k + 1) % 10], r1[k]))
        C.box_uv(bm, 10.0)
        bm.normal_update()
        C.paint(bm, lambda co, n, f: C.lerp((0.36, 0.2, 0.13), (0.55, 0.32, 0.21), max(0.0, n.z) * 0.5 + 0.4))
        pot = C.mesh_object('h_pot', bm, [m['terracotta']], protos)
        for (x, y) in ((0.14, -0.018), (0.16, 0.012), (0.137, 0.02)):
            items.append((pot, (x, y, z), rng.uniform(0, 6.28), 1.0))
    else:                                                            # 'any': mixed goods, barrels and crates
        br = barrel('h_barrel_any', m, protos)
        cr = crate('h_crate', m, protos)
        items += [(br, (0.065, -0.02, z), 0.2, 0.9), (br, (0.07, 0.019, z), 1.3, 0.9),
                  (cr, (0.11, -0.012, z), 0.15, 0.85), (cr, (0.112, -0.01, z + 0.03), 0.5, 0.7),
                  (sack('h_sack_any', 33, m, protos), (0.15, 0.02, z), 0.7, 0.85)]
    obj = C.merge('cargo_' + kind, [(p, at, r, s) for p, at, r, s in items], coll)
    return obj


def build(coll):
    m = mats()
    rng = C.rng_for(4242)
    protos = C.collection('protos_harbour', hidden=True)
    # the pier, square to the wall, a little off its middle so the ladder has room
    # (the fishing jetty is made for a deck near the ground: build it there, then lower it)
    jetty(m, coll, Vector((-0.004, 0.0)), Vector((END, 0.0)), 0.0, rng).data.transform(Matrix.Translation((0, 0, DECK)))
    bollards(m, coll)
    # the lantern on its post at the end, hanging out over the water
    post = lantern_post(m, coll, (END - 0.02, 0.034), 0.0, DECK)
    lantern(m, coll, post, energy=0.9)
    # the boat alongside, bow out to sea
    rowboat(m, coll, (END - 0.1, -0.085), 0.05, C.SEA - 0.001)
    for kind in ('any', 'wheat', 'wood', 'stone', 'fish', 'clay'):
        cargo(kind, m, coll, protos, rng)
    # larger than life, about the sea's surface at the wall (the deck stays a little over the water)
    T = Matrix.Translation((0, 0, C.SEA)) @ Matrix.Scale(SCALE, 4) @ Matrix.Translation((0, 0, -C.SEA))
    for o in coll.objects:
        if o.type == 'MESH':
            o.data.transform(T)
        else:
            o.location = T @ o.location
            if o.type == 'LIGHT':
                o.data.energy *= SCALE * SCALE
    ladder(m, coll, C.SEA + (DECK - C.SEA) * SCALE)
    return None
