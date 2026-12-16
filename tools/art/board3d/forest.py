"""The Forest tile (Wood) for the real-time board, after design_refs/board/tile_forest.jpg:
dark pines and broad oaks around a muddy clearing with a woodcutter's open shed, a lantern,
log piles, a chopping stump and rain puddles.

Live Blender:  exec(open(r'<repo>/tools/art/board3d/run.py').read()); run('forest')
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import WOOD_END, fern, log, rock, tuft

NEEDLE_DARK = (0.012, 0.034, 0.020)
NEEDLE_LIGHT = (0.060, 0.120, 0.065)
LEAF_DARK = (0.020, 0.045, 0.016)
LEAF_LIGHT = (0.105, 0.175, 0.055)


def mats():
    return {
        'ground': C.material('forest_moss', 'aerial_grass_rock', rough=0.7, normal=0.6),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'mud': C.material('wet_mud', 'brown_mud_02', rough=0.28, normal=0.6),
        'bark': C.material('bark', 'bark_brown_02', rough=0.6, normal=0.8),
        'needles': C.material('needles', rough=0.62),
        'leaves': C.material('leaves', rough=0.55),
        'wood_end': C.material('wood_end', rough=0.6),
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'roof': C.material('shingles', 'roof_slates_02', rough=0.35, normal=0.9),
        'rock': C.material('rock', 'dark_rock', rough=0.4, normal=1.0),
        'plants': C.material('plants', rough=0.6),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
    }


# ---- Prototypes (shared meshes) --------------------------------------------------------------

def pine(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    trunk = C.cone_into(bm, 0.045, 0.012, 0.55, 6)
    needles = []
    tiers = 5
    for i in range(tiers):
        f = i / (tiers - 1)
        r = 0.27 * (1 - f * 0.78) * rng.uniform(0.92, 1.08)
        depth = 0.30 * (1 - f * 0.35)
        z0 = 0.14 + f * 0.58
        faces = C.cone_into(bm, r, 0.0, depth, 11, at=(0, 0, z0))
        for v in {v for fc in faces for v in fc.verts}:
            if abs(v.co.z - z0) < 1e-4 and v.co.x ** 2 + v.co.y ** 2 > (r * 0.5) ** 2:
                a = math.atan2(v.co.y, v.co.x)
                k = 1 + 0.20 * math.sin(a * 5 + seed + i * 1.7) + rng.uniform(-0.08, 0.08)
                v.co.x *= k
                v.co.y *= k
                v.co.z -= 0.03 + 0.05 * max(0.0, k - 1) + rng.uniform(0, 0.02)
            elif abs(v.co.z - z0) < 1e-4:
                v.co.z += depth * 0.35          # hollow underside: dark, not a flat lid
        for fc in faces:
            fc.material_index = 1
        needles += faces
    C.box_uv(bm, 4.0, trunk)
    bm.normal_update()
    nset = set(needles)

    def col(co, n, f):
        if f in nset:
            t = 0.1 + 0.5 * max(0.0, n.z) + 0.35 * co.z + 0.25 * noise.noise(co * 30 + Vector((seed, 0, 0)))
            return C.lerp(NEEDLE_DARK, NEEDLE_LIGHT, max(0.0, min(1.0, t)))
        return (0.7, 0.62, 0.55)

    C.paint(bm, col)
    return C.mesh_object(name, bm, [m['bark'], m['needles']], coll)


def oak(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    wood = C.cone_into(bm, 0.05, 0.03, 0.30, 7)
    for a in (0.6 + seed, 2.7 + seed, 4.4 + seed):
        rot = Matrix.Rotation(a, 4, 'Z') @ Matrix.Rotation(0.75, 4, 'X')
        wood += C.cone_into(bm, 0.022, 0.008, 0.17, 5, at=(0, 0, 0.20), rot=rot)
    # many small leaf clumps, drawn faceted, read as foliage; a few big ones read as broccoli
    crown = C.blob_into(bm, 0.10, (0, 0, 0.42), seed, squash=0.8, rough=0.45)
    for j in range(7):
        a = j * 2 * math.pi / 7 + seed * 0.7
        d = rng.uniform(0.10, 0.14)
        crown += C.blob_into(bm, rng.uniform(0.06, 0.08), (math.cos(a) * d, math.sin(a) * d, rng.uniform(0.34, 0.43)),
                             seed + j + 1, squash=0.8, rough=0.5)
    for j in range(3):
        a = j * 2 * math.pi / 3 + seed
        crown += C.blob_into(bm, rng.uniform(0.06, 0.07), (math.cos(a) * 0.05, math.sin(a) * 0.05, 0.50),
                             seed + j + 20, squash=0.8, rough=0.5)
    for f in crown:
        f.material_index = 1
    C.box_uv(bm, 4.0, wood)
    bm.normal_update()
    cset = set(crown)

    def col(co, n, f):
        if f in cset:
            t = 0.1 + 0.5 * max(0.0, n.z) + 0.6 * (co.z - 0.3) + 0.3 * noise.noise(co * 35 + Vector((seed, 0, 0)))
            return C.lerp(LEAF_DARK, LEAF_LIGHT, max(0.0, min(1.0, t)))
        return (0.62, 0.55, 0.48)

    C.paint(bm, col)
    return C.mesh_object(name, bm, [m['bark'], m['leaves']], coll, flat=(1,))


# ---- The woodcutter's shed -------------------------------------------------------------------

def _box(bm, size, at, mi, faces_out):
    before = set(bm.faces)
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(Vector(at)) @ Matrix.Diagonal((*size, 1)))
    new = [f for f in bm.faces if f not in before]
    for f in new:
        f.material_index = mi
    faces_out += new
    return new


def shed(m, coll, at, rot, z):
    """An open-fronted lean shed (front faces local -y), with a workbench and a hanging lantern.
    Returns the lantern's world position."""
    bm = bmesh.new()
    allf = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            _box(bm, (0.022, 0.022, 0.17), (sx * 0.14, sy * 0.08, 0.085), 0, allf)
    _box(bm, (0.28, 0.014, 0.15), (0, 0.085, 0.075), 0, allf)                 # back wall
    for sx in (-1, 1):
        _box(bm, (0.014, 0.16, 0.10), (sx * 0.14, 0, 0.05), 0, allf)          # side walls
    _box(bm, (0.30, 0.02, 0.02), (0, -0.08, 0.165), 0, allf)                   # front beam
    _box(bm, (0.30, 0.02, 0.02), (0, 0.08, 0.165), 0, allf)
    _box(bm, (0.16, 0.05, 0.012), (0.03, 0.05, 0.055), 0, allf)                # workbench
    for sx in (-1, 1):
        _box(bm, (0.012, 0.012, 0.055), (0.03 + sx * 0.07, 0.05, 0.027), 0, allf)
    pitch = math.radians(38)
    for s in (-1, 1):
        before = set(bm.faces)
        mat = (Matrix.Translation((0, s * 0.056, 0.213)) @ Matrix.Rotation(-s * pitch, 4, 'X')
               @ Matrix.Diagonal((0.37, 0.145, 0.014, 1)))
        bmesh.ops.create_cube(bm, size=1.0, matrix=mat)
        for f in bm.faces:
            if f not in before:
                f.material_index = 1
                allf.append(f)
    # a few logs stacked inside against the back wall
    lantern_local = Vector((-0.07, -0.075, 0.13))
    place = Matrix.Translation(Vector((*at, z))) @ Matrix.Rotation(rot, 4, 'Z')
    bmesh.ops.transform(bm, matrix=place, verts=bm.verts[:])
    C.box_uv(bm, 5.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: (0.62, 0.50, 0.40) if f.material_index == 1 else
            C.lerp((0.45, 0.40, 0.36), (0.85, 0.78, 0.70), C.smoothstep(z, z + 0.17, co.z)))
    C.mesh_object('shed', bm, [m['planks'], m['roof']], coll, smooth=False)

    # the lantern: a small glowing box under the front beam, with its light
    lw = place @ lantern_local
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(lw) @ Matrix.Diagonal((0.022, 0.022, 0.03, 1)))
    C.mesh_object('lantern', bm, [m['lantern']], coll, smooth=False)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(lw + Vector((0, 0, 0.022))) @ Matrix.Diagonal((0.026, 0.026, 0.008, 1)))
    C.mesh_object('lantern_cap', bm, [m['iron']], coll, smooth=False)
    return lw


# ---- The tile --------------------------------------------------------------------------------

def build(coll, seed=7):
    import bpy
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('forest')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_forest', hidden=True)

    clearing = Vector((0.08, 0.02))

    def d_clear(x, y):
        return math.hypot(x - clearing.x, (y - clearing.y) / 0.85)

    path = ((0.0, -0.05), (-0.33, -0.70))

    def is_mud(x, y):
        wob = 0.03 * C.fbm(x, y, 5.0, 3, seed + 3)
        return d_clear(x, y) < 0.24 + wob or C.seg_dist((x, y), *path) < 0.055 + wob * 0.7

    def h(x, y):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        flat = C.smoothstep(0.10, 0.34, d_clear(x, y))
        return (0.004 + (0.012 + 0.02 * C.fbm(x, y, 2.2, 4, seed)) * (0.3 + 0.7 * flat)) * rim

    # what stands in the clearing (kept out of the tree scatter)
    shed_at, shed_rot = (0.24, 0.22), math.radians(-18)
    piles = [((0.0, 0.30), math.radians(-18 + 90), 3), ((0.47, 0.13), math.radians(-18 + 90), 2)]
    keep_out = [(clearing.x, clearing.y, 0.36), (shed_at[0], shed_at[1], 0.20)] + [(x, y, 0.09) for (x, y), _, _ in piles]

    def tree_ok(x, y, r):
        if C.hexdist(x, y) > C.RIM_CLEAR - 0.04:
            return False
        if C.seg_dist((x, y), *path) < 0.08 + r * 0.5:
            return False
        return all(math.hypot(x - kx, y - ky) > kr + r * 0.6 for kx, ky, kr in keep_out)

    pines = [pine(f'pine_{i}', seed * 10 + i, m, protos) for i in range(3)]
    oaks = [oak(f'oak_{i}', seed * 10 + i, m, protos) for i in range(2)]
    big = C.scatter_points(rng, 8, lambda g: g.uniform(0.10, 0.12), tree_ok)          # oak-sized gaps first
    small = C.scatter_points(rng, 18, lambda g: g.uniform(0.07, 0.09), tree_ok, taken=big)
    trees = []
    for i, (x, y, r) in enumerate(big):
        if i % 3 == 2:
            trees.append((pines[i % 3], x, y, r / 0.26 * 1.15))   # a few tall pines among the oaks
        else:
            trees.append((oaks[i % 2], x, y, r / 0.20 * 1.25))
    for i, (x, y, r) in enumerate(small):
        trees.append((pines[i % 3], x, y, r / 0.26 * 1.25))

    def ground_col(co, n):
        x, y = co.x, co.y
        base = C.lerp((0.40, 0.50, 0.34), (0.66, 0.60, 0.46), 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 1))
        shade = 1.0
        for _, tx, ty, s in trees:
            d = math.hypot(x - tx, y - ty)
            shade = min(shade, 0.5 + 0.5 * C.smoothstep(0.03, 0.16 * s / 0.4, d))
        if is_mud(x, y):
            base = (0.78, 0.66, 0.55)
        return tuple(c * shade for c in base)

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        moss = C.smoothstep(-0.08, -0.01, co.z) * 0.6
        rock_c = (0.40 + 0.25 * wet, 0.44 + 0.27 * wet, 0.52 + 0.30 * wet)
        return C.lerp(rock_c, (0.40, 0.52, 0.30), moss)

    ground = C.plinth('forest_ground', h, [m['ground'], m['cliff'], m['mud']], coll,
                      classify=lambda x, y: 2 if is_mud(x, y) else None,
                      colour_top=ground_col, colour_side=cliff_col, seed=seed)

    for proto, x, y, s in trees:
        C.place(proto, coll, (x, y, h(x, y) - 0.01), rng.uniform(0, 6.28), s)

    lantern_at = shed(m, coll, shed_at, shed_rot, h(*shed_at))
    light = bpy.data.lights.new('lantern_light', 'POINT')
    light.energy = 0.7
    light.color = (1.0, 0.58, 0.25)
    light.shadow_soft_size = 0.03
    lo = bpy.data.objects.new('lantern_light', light)
    lo.location = lantern_at - Vector((0, 0, 0.02))
    coll.objects.link(lo)

    # log piles beside the shed: pyramids of logs lying along the pile's axis
    log_p = log('log', m, protos)
    for (x, y), rot, rows in piles:
        z0 = h(x, y)
        rmat = Matrix.Rotation(rot, 4, 'Z')
        for row in range(rows):
            n = rows - row + 1
            for k in range(n):
                off = rmat @ Vector((0, (k - (n - 1) / 2) * 0.037, 0))
                C.place(log_p, coll, (x + off.x, y + off.y, z0 + row * 0.031), rot + rng.uniform(-0.05, 0.05))

    # chopping stump with an axe, a fallen mossy trunk or two
    bm = bmesh.new()
    st = C.cone_into(bm, 0.042, 0.038, 0.045, 10, at=(0.13, -0.11, h(0.13, -0.11) - 0.005))
    bm.normal_update()
    for f in st:
        f.material_index = 1 if f.normal.z > 0.9 else 0
    C.box_uv(bm, 6.0)
    C.paint(bm, lambda co, n, f: WOOD_END if f.material_index == 1 else (0.7, 0.62, 0.55))
    C.mesh_object('stump', bm, [m['bark'], m['wood_end']], coll)
    bm = bmesh.new()
    sz = h(0.13, -0.11) + 0.04
    C.cone_into(bm, 0.004, 0.004, 0.09, 5, at=(0.13, -0.11, sz),
                rot=Matrix.Rotation(0.6, 4, 'Z') @ Matrix.Rotation(1.0, 4, 'Y'))
    C.paint(bm, lambda co, n, f: (0.5, 0.33, 0.2))
    handle = C.mesh_object('axe_handle', bm, [m['wood_end']], coll)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0.128, -0.112, sz + 0.004))
                          @ Matrix.Rotation(0.6, 4, 'Z') @ Matrix.Diagonal((0.006, 0.03, 0.02, 1)))
    C.mesh_object('axe_head', bm, [m['iron']], coll, smooth=False)

    mossy = log('fallen_log', m, protos, r=0.022, length=0.26, mossy=True)
    for x, y, a in ((-0.45, 0.05, 0.4), (0.38, -0.36, -0.9)):
        C.place(mossy, coll, (x, y, h(x, y) - 0.012), a)

    # puddles in the mud, catching the lantern
    for x, y, r in ((-0.06, -0.16, 0.05), (-0.17, -0.36, 0.035), (0.10, -0.02, 0.03), (0.22, 0.02, 0.025),
                    (-0.27, -0.55, 0.03)):
        bm = bmesh.new()
        ring = []
        for k in range(14):
            a = k / 14 * 2 * math.pi
            rr = r * (1 + 0.3 * C.fbm(math.cos(a), math.sin(a), 1.3, 2, x * 10 + y))
            ring.append(bm.verts.new((x + math.cos(a) * rr, y + math.sin(a) * rr * 0.8, h(x, y) + 0.003)))
        bm.faces.new(ring)
        C.mesh_object('puddle', bm, [m['puddle']], coll, smooth=False)

    # rocks, grass and ferns: low things that may reach into the rim strip
    rocks = [rock(f'rock_{i}', seed + i, m, protos) for i in range(3)]

    def low_ok(x, y, r):
        return C.hexdist(x, y) < 0.93 and not is_mud(x, y) and \
            all(math.hypot(x - kx, y - ky) > kr * 0.8 for kx, ky, kr in keep_out[1:])

    for i, (x, y, r) in enumerate(C.scatter_points(rng, 7, lambda g: g.uniform(0.03, 0.05), low_ok)):
        C.place(rocks[i % 3], coll, (x, y, h(x, y) - 0.01), rng.uniform(0, 6.28), r * 0.9)
    tufts = [tuft(f'tuft_{i}', seed + i, m, protos) for i in range(2)]
    ferns = [fern(f'fern_{i}', seed + i, m, protos) for i in range(2)]
    for i, (x, y, r) in enumerate(C.scatter_points(rng, 55, lambda g: 0.03, low_ok)):
        C.place(tufts[i % 2], coll, (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.8, 1.3))
    for i, (x, y, r) in enumerate(C.scatter_points(rng, 22, lambda g: 0.05, low_ok)):
        C.place(ferns[i % 2], coll, (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.8, 1.2))
    lived_tiles.add('forest', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
    return ground
