"""The Fields tile (Wheat) for the real-time board, after design_refs/board/tile_fields.jpg:
golden wheat flattened into swirls by the storm, a wooden windmill on a stone base with a lit
window and a lantern, muddy cart tracks with fences and puddles, stacked hay bales, sheaves,
a hay cart, barrels, crates and flour sacks.

The windmill's sails are their own object, 'windmill_sails', with its origin on the axle so the
game can turn them (Blender's local Y axis = the axle; in glTF/three.js that is local Z).
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import WOOD_END, barrel, crate, fence, lantern, puddle, rock, sack, tuft

STRAW = (0.66, 0.48, 0.16)
STALK_LOW = (0.12, 0.08, 0.02)
STALK_HIGH = (0.76, 0.47, 0.11)
EAR_LOW = (0.68, 0.38, 0.06)
EAR_HIGH = (1.0, 0.64, 0.13)
MILL_SCALE = 1.3          # the windmill is the tile's landmark: bigger than life next to the wheat


def mats():
    return {
        'grass': C.material('grass_moss', 'aerial_grass_rock', rough=0.7, normal=0.6),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'mud': C.material('track_mud', 'brown_mud_02', rough=0.38, normal=0.15),
        'soil': C.material('field_soil', 'farm_soil', rough=0.65, normal=0.3),
        'wheat': C.material('wheat', rough=0.85),
        'straw': C.material('straw', 'thatch_roof_angled', rough=0.8, normal=0.8, gain=0.72),
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'roof': C.material('shingles', 'roof_slates_02', rough=0.35, normal=0.9),
        'stone': C.material('fieldstone', 'castle_wall_slates', rough=0.45, normal=1.0),
        'cloth': C.material('sailcloth', rough=0.75),
        'bark': C.material('bark', 'bark_brown_02', rough=0.6, normal=0.8),
        'wood_end': C.material('wood_end', rough=0.6),
        'rock': C.material('rock', 'dark_rock', rough=0.4, normal=1.0),
        'plants': C.material('plants', rough=0.6),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'window': C.material('window_glow', colour=(1.0, 0.6, 0.28), rough=0.3, vcol=False,
                             emission=(1.0, 0.5, 0.18), strength=6.0),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
    }


# ---- Wheat -----------------------------------------------------------------------------------

def wheat_clump(name, seed, m, coll, lean=(0.3, 0.7), stalks=18):
    """A tuft of wheat leaning towards +x (the scatter turns each clump with the wind)."""
    rng = C.rng_for(seed)
    bm = bmesh.new()
    ears = set()
    for _ in range(stalks):
        a, rr = rng.uniform(0, 2 * math.pi), 0.04 * math.sqrt(rng.random())
        base = Vector((math.cos(a) * rr, math.sin(a) * rr, 0))
        h = rng.uniform(0.12, 0.175)
        bend = rng.uniform(*lean)
        az = rng.uniform(-0.35, 0.35)
        d = Vector((math.cos(az), math.sin(az), 0))
        side = Vector((-d.y, d.x, 0))

        def at(t):           # a constant-curvature arc bending towards d
            th = bend * t
            return base + d * (h / bend) * (1 - math.cos(th)) + Vector((0, 0, (h / bend) * math.sin(th)))

        p0, p1, p2 = at(0.0), at(0.66), at(1.0)
        w0, w1 = 0.003, 0.0016
        v = [bm.verts.new(p0 - side * w0), bm.verts.new(p0 + side * w0),
             bm.verts.new(p1 + side * w1), bm.verts.new(p1 - side * w1)]
        bm.faces.new(v)
        axis = (p2 - p1).normalized()
        across = axis.cross(side).normalized()
        for s in (side, across):                       # two crossed cards: the ear reads from any side
            mid = (p1 + p2) / 2
            q = [bm.verts.new(p1), bm.verts.new(mid + s * 0.0058), bm.verts.new(p2), bm.verts.new(mid - s * 0.0058)]
            ears.add(bm.faces.new(q))
    bm.normal_update()

    def col(co, n, f):
        k = noise.noise(co * 60 + Vector((seed, 0, 0)))
        if f in ears:
            return C.lerp(EAR_LOW, EAR_HIGH, max(0.0, min(1.0, 0.55 + 0.5 * k)))
        return C.lerp(STALK_LOW, STALK_HIGH, min(1.0, co.z / 0.11))

    C.paint(bm, col)
    return C.mesh_object(name, bm, [m['wheat']], coll)


def sheaf(name, seed, m, coll):
    """A bound sheaf of wheat standing on its cut ends, ears flaring at the top."""
    bm = bmesh.new()
    body = C.cone_into(bm, 0.016, 0.009, 0.032, 9)
    top = C.cone_into(bm, 0.009, 0.022, 0.03, 9, at=(0, 0, 0.032))
    band = C.cone_into(bm, 0.0105, 0.0105, 0.004, 9, at=(0, 0, 0.029))
    for f in band:
        f.material_index = 1
    C.box_uv(bm, 14.0)
    bm.normal_update()
    tops = set(top)
    C.paint(bm, lambda co, n, f: (0.45, 0.33, 0.14) if f.material_index == 1 else
            (C.lerp(EAR_LOW, EAR_HIGH, 0.6) if f in tops else STRAW))
    return C.mesh_object(name, bm, [m['straw'], m['wood_end']], coll)


def bale(name, m, coll):
    bm = bmesh.new()
    C.box_into(bm, (0.052, 0.034, 0.03), (0, 0, 0.015))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.003, segments=1, affect='EDGES')
    for f in bm.faces:
        f.material_index = 0
    for x in (-0.014, 0.014):                                            # two twine bands
        C.box_into(bm, (0.003, 0.036, 0.032), (x, 0, 0.015), 1)
    C.box_uv(bm, 10.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: (0.35, 0.26, 0.15) if f.material_index == 1 else
            C.lerp(tuple(c * 0.6 for c in STRAW), STRAW, 0.5 + 0.5 * max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['straw'], m['wood_end']], coll, smooth=False)


# ---- Buildings and furniture -----------------------------------------------------------------

def windmill(m, coll, at, rot, z):
    """A post-and-tower windmill facing local -y. Returns (lantern spot, sails object)."""
    # stone base
    bm = bmesh.new()
    C.cone_into(bm, 0.118, 0.112, 0.07, 12)
    C.box_into(bm, (0.05, 0.03, 0.014), (0, -0.124, 0.007))
    C.box_into(bm, (0.05, 0.02, 0.014), (0, -0.118, 0.021))
    C.finish('windmill_base', bm, [m['stone']], coll, at, rot, z,
            lambda co, n, f: C.lerp((0.55, 0.55, 0.58), (0.80, 0.78, 0.74), C.smoothstep(z, z + 0.09, co.z)), uv=7.0,
            scale=MILL_SCALE)

    # wooden tower, cap and trim
    bm = bmesh.new()
    C.cone_into(bm, 0.096, 0.072, 0.29, 8, at=(0, 0, 0.07))
    for zz in (0.07, 0.215):                                            # horizontal beams
        C.cone_into(bm, 0.099 - (zz - 0.07) * 0.08, 0.098 - (zz - 0.07) * 0.08, 0.012, 8, at=(0, 0, zz))
    for k in range(8):                                                  # corner posts
        a = (k + 0.5) * math.pi / 4
        r0, r1 = 0.097, 0.073
        p0 = Vector((math.cos(a) * r0, math.sin(a) * r0, 0.07))
        p1 = Vector((math.cos(a) * r1, math.sin(a) * r1, 0.36))
        axis = p1 - p0
        rotm = axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
        C.box_into(bm, (0.012, 0.012, axis.length), (p0 + p1) / 2, 0, rotm)
    roof = C.cone_into(bm, 0.104, 0.0, 0.11, 8, at=(0, 0, 0.355))
    for f in roof:
        f.material_index = 1
    door = C.box_into(bm, (0.042, 0.012, 0.07), (0, -0.094, 0.105), 2)
    C.box_into(bm, (0.05, 0.008, 0.006), (0, -0.098, 0.143), 0)                 # lintel
    win = C.box_into(bm, (0.022, 0.012, 0.028), (0, -0.086, 0.235), 3)
    win += C.box_into(bm, (0.012, 0.022, 0.024), (0.082, 0.01, 0.19), 3)
    C.box_into(bm, (0.03, 0.014, 0.006), (0, -0.088, 0.218), 0)                 # sill
    # axle housing
    C.cone_into(bm, 0.016, 0.014, 0.06, 8, at=(0, -0.06, 0.315), rot=Matrix.Rotation(math.pi / 2, 4, 'X'))
    doorset, winset, roofset = set(door), set(win), set(roof)

    def tower_col(co, n, f):
        if f in roofset:
            return (0.55, 0.44, 0.34)
        if f in doorset:
            return (0.35, 0.26, 0.20)
        h = C.smoothstep(z + 0.09, z + 0.47, co.z)
        return C.lerp((0.42, 0.36, 0.30), (0.75, 0.66, 0.56), 0.4 + 0.6 * h)

    C.finish('windmill', bm, [m['planks'], m['roof'], m['planks'], m['window']], coll, at, rot, z, tower_col,
            scale=MILL_SCALE)

    # the sails: their own object, turning about the axle
    hub_local = Vector((0, -0.10, 0.315))
    place = Matrix.Translation(Vector((*at, z))) @ Matrix.Rotation(rot, 4, 'Z') @ Matrix.Scale(MILL_SCALE, 4)
    bm = bmesh.new()
    C.cone_into(bm, 0.018, 0.012, 0.02, 10, at=(0, 0.004, 0), rot=Matrix.Rotation(math.pi / 2, 4, 'X'))
    cloth = set()
    srng = C.rng_for(77)
    for k in range(4):
        spin = Matrix.Rotation(k * math.pi / 2 + math.radians(18), 4, 'Y')
        # the stock (arm) and a lattice of laths on both sides of it, the sailcloth spread over the front
        C.box_into(bm, (0.01, 0.01, 0.275), (0, 0, 0.1375), 0)
        for j in range(8):
            C.box_into(bm, (0.08, 0.005, 0.005), (0.022, -0.004, 0.06 + j * 0.029), 0)
        for x in (-0.017, 0.062):
            C.box_into(bm, (0.005, 0.005, 0.215), (x, -0.004, 0.163), 0)
        if k == 1:          # this arm's cloth is furled: a rolled bundle lashed along the stock
            roll = C.cone_into(bm, 0.0065, 0.0055, 0.18, 7, at=(0.012, 0.0, 0.07))
            for f in roll:
                f.material_index = 1
            cloth.update(roll)
        else:               # a billowed, storm-torn sheet: a small grid, ragged at the outer edge and tip
            nx, nz = 5, 10
            x0, x1, z0, z1 = 0.007, 0.057, 0.072, 0.262
            grid = {}
            for a in range(nx + 1):
                for b in range(nz + 1):
                    u, w = a / nx, b / nz
                    billow = 0.004 * math.sin(math.pi * u) * (0.6 + 0.4 * math.sin(math.pi * w))
                    grid[a, b] = bm.verts.new((x0 + (x1 - x0) * u, -0.0085 - billow, z0 + (z1 - z0) * w))
            for a in range(nx):
                for b in range(nz):
                    edge = a == nx - 1 or b == nz - 1
                    if edge and srng.random() < (0.55 if k == 3 else 0.3):
                        continue                                  # torn away
                    if k == 3 and b >= nz - 3 and a >= 2 and srng.random() < 0.6:
                        continue                                  # this one took the worst of it
                    f = bm.faces.new([grid[a, b], grid[a + 1, b], grid[a + 1, b + 1], grid[a, b + 1]])
                    f.material_index = 1
                    cloth.add(f)
        new_verts = {v for f in bm.faces for v in f.verts if v.tag is False}
        # rotate this arm's geometry (everything not yet tagged) into place, then tag it
        bmesh.ops.transform(bm, matrix=spin, verts=[v for v in new_verts])
        for v in new_verts:
            v.tag = True
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    C.box_uv(bm, 8.0)
    bm.normal_update()

    def sail_col(co, n, f):
        if f in cloth:
            return C.lerp((0.30, 0.26, 0.20), (0.50, 0.44, 0.34), 0.5 + 0.5 * noise.noise(co * 40))
        return (0.36, 0.27, 0.20)

    C.paint(bm, sail_col)
    sails = C.mesh_object('windmill_sails', bm, [m['planks'], m['cloth']], coll, smooth=False)
    sails.matrix_world = place @ Matrix.Translation(hub_local)
    return place @ Vector((0.075, -0.15, 0.085)), sails


def cart(m, coll, at, rot, z, loaded=True):
    bm = bmesh.new()
    C.box_into(bm, (0.13, 0.075, 0.008), (0, 0, 0.05))                          # bed
    for sy in (-1, 1):
        C.box_into(bm, (0.13, 0.006, 0.022), (0, sy * 0.037, 0.064))           # side boards
    C.box_into(bm, (0.006, 0.075, 0.022), (-0.065, 0, 0.064))
    for sy in (-1, 1):                                                  # shafts, resting on the ground
        rotm = Matrix.Rotation(math.radians(24), 4, 'Y')
        C.box_into(bm, (0.12, 0.007, 0.007), (0.115, sy * 0.028, 0.026), 0, rotm)
    wheels = []
    for sy in (-1, 1):
        wheels += C.cone_into(bm, 0.038, 0.038, 0.008, 12, at=(0, sy * 0.046 - 0.004, 0.038),
                              rot=Matrix.Rotation(-math.pi / 2, 4, 'X'))
    for f in wheels:
        f.material_index = 1
    if loaded:
        load = C.box_into(bm, (0.11, 0.06, 0.03), (-0.004, 0, 0.07), 2)
        bmesh.ops.bevel(bm, geom=list({e for f in load for e in f.edges}), offset=0.008, segments=2, affect='EDGES')
    C.finish('cart', bm, [m['planks'], m['wood_end'], m['straw']], coll, at, rot, z,
            lambda co, n, f: (0.30, 0.22, 0.16) if f.material_index == 1 else
            (STRAW if f.material_index == 2 else C.lerp((0.45, 0.38, 0.32), (0.75, 0.66, 0.56), max(0.0, n.z))))


# ---- The tile --------------------------------------------------------------------------------

def build(coll, seed=11):
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('fields')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_fields', hidden=True)

    mill = Vector((-0.40, 0.30))
    yard = Vector((0.40, -0.36))
    tracks = [((-0.30, 0.14), (0.04, -0.18)), ((0.04, -0.18), (0.27, -0.66)), ((0.04, -0.18), (0.84, 0.10))]

    def track_d(x, y):
        return min(C.seg_dist((x, y), a, b) for a, b in tracks)

    def wob(x, y):
        return 0.018 * C.fbm(x, y, 5.0, 3, seed + 5)

    def is_mud(x, y):
        return track_d(x, y) < 0.046 + wob(x, y) or (Vector((x, y)) - (mill + Vector((0.06, -0.23)))).length < 0.08

    def is_wheat(x, y):
        return (C.hexdist(x, y) < 0.80 and track_d(x, y) > 0.085 + wob(x, y)
                and (Vector((x, y)) - mill).length > 0.29 and (Vector((x, y)) - yard).length > 0.21)

    def h(x, y):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        flat = C.smoothstep(0.15, 0.30, (Vector((x, y)) - mill).length)
        rut = -0.006 * (1 - C.smoothstep(0.02, 0.06, track_d(x, y)))
        return (0.006 + 0.014 * C.fbm(x, y, 2.0, 3, seed) * flat + rut) * rim

    def classify(x, y):
        if is_mud(x, y):
            return 2
        if is_wheat(x, y) or (C.hexdist(x, y) < 0.84 and track_d(x, y) > 0.06 and
                              (Vector((x, y)) - mill).length > 0.2 and (Vector((x, y)) - yard).length > 0.17):
            return 3
        return None

    def ground_col(co, n):
        x, y = co.x, co.y
        k = classify(x, y)
        if k == 2:
            return (0.58, 0.49, 0.41)
        if k == 3:                    # golden stubble under the wheat so gaps read as field
            return C.lerp((0.80, 0.62, 0.36), (1.0, 0.82, 0.50), 0.5 + 0.5 * C.fbm(x, y, 4, 2, seed + 2))
        return C.lerp((0.42, 0.52, 0.34), (0.62, 0.60, 0.44), 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 1))

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        moss = C.smoothstep(-0.08, -0.01, co.z) * 0.6
        rock_c = (0.40 + 0.25 * wet, 0.44 + 0.27 * wet, 0.52 + 0.30 * wet)
        return C.lerp(rock_c, (0.40, 0.52, 0.30), moss)

    C.plinth('fields_ground', h, [m['grass'], m['cliff'], m['mud'], m['soil']], coll,
             classify=classify, colour_top=ground_col, colour_side=cliff_col, seed=seed)

    # wheat: thousands of stalks in clumps, each clump turned by a swirling storm wind, all one mesh
    clumps = [wheat_clump(f'wheat_{i}', seed * 10 + i, m, protos, lean) for i, lean in
              enumerate(((0.15, 0.45), (0.35, 0.75), (0.6, 1.1)))]
    items = []
    for x, y in C.jitter_grid(rng, 0.05, is_wheat):
        swirl = C.fbm(x, y, 2.3, 3, seed + 7)
        wind = 0.7 + 2.2 * swirl
        flatness = 0.5 + 0.5 * C.fbm(x, y, 3.1, 2, seed + 9)          # where the storm hit hardest
        proto = clumps[min(2, int(flatness * 3))]
        low = 0.55 + 0.45 * C.smoothstep(0.80, 0.64, C.hexdist(x, y))    # shorter at the rim: edge pieces stay clear
        items.append((proto, (x, y, h(x, y) - 0.003), wind + rng.uniform(-0.25, 0.25), low * rng.uniform(0.85, 1.15)))
    C.merge('wheat', items, coll)

    # the windmill and its yard
    mill_rot = math.radians(-25)
    lantern_spot, sails = windmill(m, coll, mill, mill_rot, h(*mill))
    lantern(m, coll, lantern_spot)
    barrel_p = barrel('barrel', m, protos)
    for dx, dy in ((0.13, -0.05), (0.15, -0.01), (-0.12, -0.10)):
        p = mill + Vector((dx, dy)) * 1.4
        C.place(barrel_p, coll, (p.x, p.y, h(p.x, p.y)), rng.uniform(0, 6.28))
    crate_p = crate('crate', m, protos)
    for dx, dy, dz, r in ((0.10, -0.12, 0, 0.2), (0.135, -0.13, 0, -0.3), (0.115, -0.125, 0.035, 0.6)):
        p = mill + Vector((dx, dy)) * 1.4
        C.place(crate_p, coll, (p.x, p.y, h(p.x, p.y) + dz), r)
    sacks = [sack(f'sack_{i}', seed + i, m, protos) for i in range(2)]
    for i, (dx, dy) in enumerate(((-0.07, -0.14), (-0.045, -0.155), (-0.06, -0.12))):
        p = mill + Vector((dx, dy)) * 1.4
        C.place(sacks[i % 2], coll, (p.x, p.y, h(p.x, p.y)), rng.uniform(0, 6.28))
    cart(m, coll, (-0.12, 0.10), math.radians(-35), h(-0.12, 0.10))

    # the hay yard: a stepped stack of bales, a loose pair, sheaves standing in the stubble
    bale_p = bale('bale', m, protos)
    z0 = h(*yard)
    for row, n in enumerate((3, 2, 1)):
        for k in range(n):
            off = Matrix.Rotation(0.5, 4, 'Z') @ Vector(((k - (n - 1) / 2) * 0.054, 0, 0))
            C.place(bale_p, coll, (yard.x + off.x, yard.y + off.y, z0 + row * 0.03), 0.5 + rng.uniform(-0.04, 0.04))
    for dx, dy, r in ((0.10, 0.06, 1.2), (0.12, 0.0, 1.6), (-0.13, 0.08, 0.2)):
        C.place(bale_p, coll, (yard.x + dx, yard.y + dy, h(yard.x + dx, yard.y + dy)), r)
    sheaves = [sheaf(f'sheaf_{i}', seed + i, m, protos) for i in range(2)]
    for i, (x, y) in enumerate(((0.16, -0.50), (0.22, -0.46), (0.52, -0.20), (0.58, -0.26), (-0.50, -0.30),
                                (-0.56, -0.24))):
        C.place(sheaves[i % 2], coll, (x, y, h(x, y)), rng.uniform(0, 6.28), rng.uniform(0.9, 1.1))
    cart(m, coll, (0.58, -0.44), math.radians(70), h(0.58, -0.44), loaded=False)

    # fences along the tracks
    fence(m, coll, [(-0.25, 0.20), (0.06, -0.10), (0.62, 0.11)], h, 'fence_north')
    fence(m, coll, [(0.13, -0.26), (0.30, -0.60)], h, 'fence_south')
    fence(m, coll, [(-0.40, 0.05), (-0.62, -0.02)], h, 'fence_mill')

    # puddles in the ruts
    for x, y, r in ((-0.10, -0.02, 0.03), (0.10, -0.32, 0.028), (0.20, -0.52, 0.025), (0.40, -0.04, 0.03),
                    (0.62, 0.04, 0.022), (-0.35, 0.13, 0.025)):
        puddle(m, coll, x, y, r, h(x, y), seed)

    # grass and rocks on the field margins and the rim
    rocks = [rock(f'frock_{i}', seed + i, m, protos) for i in range(2)]

    def low_ok(x, y, r):
        return C.hexdist(x, y) < 0.94 and not is_mud(x, y) and not is_wheat(x, y) and \
            (Vector((x, y)) - mill).length > 0.16 and (Vector((x, y)) - yard).length > 0.14

    for i, (x, y, r) in enumerate(C.scatter_points(rng, 6, lambda g: g.uniform(0.025, 0.04), low_ok)):
        C.place(rocks[i % 2], coll, (x, y, h(x, y) - 0.008), rng.uniform(0, 6.28), r * 0.9)
    tufts = [tuft(f'ftuft_{i}', seed + i, m, protos) for i in range(2)]
    pts = C.scatter_points(rng, 90, lambda g: 0.022, low_ok)
    C.merge('grass', [(tufts[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.8, 1.3))
                      for i, (x, y, r) in enumerate(pts)], coll)
    lived_tiles.add('fields', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
    return sails

