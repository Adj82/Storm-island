"""The Fishing grounds tile (Fish) for the real-time board, after design_refs/board/tile_fishing.png:
a big rain-stippled pond cut into the island (no channel to the sea: fishing tiles can lie
anywhere), fish under the surface and leaping, a plank jetty with a lantern post, a moored
rowboat with oars, a net strung on poles, a basket of the catch, reeds and cattails, lily
pads, a layered slate outcrop and boulders on the mossy rim.

The water is see-through (glTF alpha BLEND) so the fish just under it read as in the water.
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import MOSS, ROCK_DARK, ROCK_LIGHT, barrel, boulder, crate, lantern, lantern_post, log, puddle, ring_into, shard_into

POND = Vector((-0.02, 0.03))
POND_R = (0.58, 0.50)
LEVEL = -0.025                    # the water surface
JETTY = (Vector((0.40, -0.44)), Vector((0.19, -0.17)))   # from the bank out over the water


def mats():
    water = C.material('pond_water', colour=(0.035, 0.055, 0.065), rough=0.05, vcol=False)
    bsdf = next(n for n in water.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    bsdf.inputs['Alpha'].default_value = 0.6
    water.blend_method = 'BLEND'
    water.shadow_method = 'NONE'
    water.use_backface_culling = True
    return {
        'earth': C.material('wet_earth', 'brown_mud_02', rough=0.82, normal=0.3, gain=0.45, grey=True),
        'grass': C.material('grass_moss', 'aerial_grass_rock', rough=0.75, normal=0.6),
        'bark': C.material('bark_logs', 'bark_brown_02', rough=0.6, normal=1.0),
        'wood_end': C.material('wood_end', rough=0.6),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'mud': C.material('bank_mud', 'brown_mud_02', rough=0.62, normal=0.2),
        'bed': C.material('pond_bed', 'brown_mud_02', rough=0.6, normal=0.3),
        'water': water,
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'plants': C.material('plants', rough=0.6),
        'crag': C.material('crag', 'rock_face', rough=0.45, normal=0.7, gain=0.55, grey=True),
        'fish': C.material('fish', rough=0.25, metallic=0.35),
        'straw': C.material('straw', 'thatch_roof_angled', rough=0.8, normal=0.8, gain=0.72),
        'rope': C.material('rope', rough=0.8),
        'ripple': C.material('ripple', colour=(0.15, 0.18, 0.22), rough=0.12, vcol=False),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
    }


def wood(lo=(0.32, 0.25, 0.19), hi=(0.58, 0.47, 0.36)):
    return lambda co, n, f: C.lerp(lo, hi, max(0.0, n.z)) if f.material_index == 0 else (1, 1, 1)


# ---- Life in and around the pond -------------------------------------------------------------

def fish(name, seed, m, coll):
    """A silver fish along +x: a tapered body and a forked tail fin."""
    bm = bmesh.new()
    ret = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    for v in ret['verts']:
        x = v.co.x
        taper = 1 + min(0.0, x) * 0.65
        v.co = Vector((x * 0.018, v.co.y * 0.0048 * taper, v.co.z * 0.0058 * taper))
    tail = [bm.verts.new(p) for p in ((-0.016, 0, 0), (-0.027, 0, 0.0075), (-0.023, 0, 0), (-0.027, 0, -0.0075))]
    bm.faces.new(tail)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.16, 0.20, 0.24), (0.82, 0.85, 0.88), C.smoothstep(0.003, -0.002, co.z)))
    return C.mesh_object(name, bm, [m['fish']], coll)


def reeds(name, seed, m, coll, blades=22, cattails=5):
    """A clump of reeds: tall thin blades and a few cattails on stiff stems."""
    rng = C.rng_for(seed)
    bm = bmesh.new()
    heads = set()
    for _ in range(blades):
        a, rr = rng.uniform(0, 2 * math.pi), 0.03 * math.sqrt(rng.random())
        base = Vector((math.cos(a) * rr, math.sin(a) * rr, 0))
        hgt = rng.uniform(0.06, 0.12)
        lean = Vector((rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25), 1)).normalized()
        side = lean.cross(Vector((0, 0, 1))).normalized() * 0.0022 if abs(lean.z) < 0.999 else Vector((0.0022, 0, 0))
        mid = base + lean * hgt * 0.55
        tip = base + lean * hgt + Vector((lean.x, lean.y, 0)) * hgt * 0.25
        bm.faces.new((bm.verts.new(base - side), bm.verts.new(base + side), bm.verts.new(mid + side * 0.6),
                      bm.verts.new(tip), bm.verts.new(mid - side * 0.6)))
    for _ in range(cattails):
        a, rr = rng.uniform(0, 2 * math.pi), 0.022 * math.sqrt(rng.random())
        base = Vector((math.cos(a) * rr, math.sin(a) * rr, 0))
        hgt = rng.uniform(0.09, 0.13)
        C.box_into(bm, (0.0018, 0.0018, hgt), base + Vector((0, 0, hgt / 2)))
        heads.update(C.cone_into(bm, 0.0038, 0.0038, 0.02, 6, at=base + Vector((0, 0, hgt - 0.028))))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: (0.26, 0.15, 0.08) if f in heads else
            C.lerp((0.05, 0.08, 0.03), (0.30, 0.34, 0.13), min(1.0, co.z / 0.1)))
    return C.mesh_object(name, bm, [m['plants']], coll)


def lily_into(bm, at, r, rot):
    """A lily pad: a flat disc with its notch."""
    centre = bm.verts.new(at)
    ring = []
    for k in range(11):
        a = rot + 0.35 + k * (2 * math.pi - 0.7) / 10
        ring.append(bm.verts.new((at[0] + math.cos(a) * r, at[1] + math.sin(a) * r, at[2])))
    for a, b in zip(ring, ring[1:]):
        bm.faces.new((centre, a, b))


# ---- The jetty, boat, net and basket ---------------------------------------------------------

def jetty(m, coll, a, b, deck_z, rng):
    """Weathered planks across two stringers on posts driven into the pond bed."""
    bm = bmesh.new()
    run = b - a
    L = run.length
    d = run.normalized()
    side = Vector((-d.y, d.x))
    ang = math.atan2(d.y, d.x)
    R = Matrix.Rotation(ang, 4, 'Z')
    W = 0.075
    n = int(L / 0.0155)
    for k in range(n):                                                      # deck planks
        if k == n - 3 and rng.random() < 0.7:
            continue                                                        # one missing
        p = a + d * (k + 0.5) * (L / n)
        C.box_into(bm, (0.0125, W * rng.uniform(0.92, 1.0), 0.005),
                   (p.x + side.x * rng.uniform(-0.003, 0.003), p.y + side.y * rng.uniform(-0.003, 0.003),
                    deck_z + rng.uniform(-0.0012, 0.0012)), 0, R @ Matrix.Rotation(rng.uniform(-0.05, 0.05), 4, 'Z'))
    for s in (-1, 1):                                                       # stringers
        p = (a + b) / 2 + side * s * W * 0.36
        C.box_into(bm, (L, 0.008, 0.01), (p.x, p.y, deck_z - 0.0075), 0, R)
    for k in range(5):                                                      # posts
        p0 = a + d * (0.03 + k * (L - 0.04) / 4)
        for s in (-1, 1):
            p = p0 + side * s * (W / 2 + 0.002)
            top = deck_z + (0.03 if k == 4 else 0.012)
            C.box_into(bm, (0.011, 0.011, top + 0.09), (p.x, p.y, top - (top + 0.09) / 2), 0, R)
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, wood())
    return C.mesh_object('jetty', bm, [m['planks']], coll, smooth=False)


def rowboat(m, coll, at, rot, z):
    """A clinker rowboat: lofted hull (square stern, pointed bow), two thwarts, oars."""
    L, B, Dp = 0.17, 0.066, 0.028
    st, ring = 12, 9
    bm = bmesh.new()
    rows = []
    for i in range(st + 1):
        u = i / st
        x = (u - 0.5) * L
        w = B / 2 * (0.72 + 0.28 * min(1.0, u / 0.4)) if u < 0.4 else B / 2 * max(0.0, 1 - ((u - 0.4) / 0.6) ** 2)
        top = Dp + 0.012 * u ** 3
        d = Dp * (1 - 0.35 * max(0.0, (u - 0.6) / 0.4))
        row = []
        for k in range(ring):
            a = math.pi * k / (ring - 1)
            row.append(bm.verts.new((x, -w * math.cos(a), top - d * math.sin(a) ** 0.7)))
        rows.append(row)
    for r0, r1 in zip(rows, rows[1:]):
        for k in range(ring - 1):
            bm.faces.new((r0[k], r0[k + 1], r1[k + 1], r1[k]))
    bm.faces.new(rows[0])                                                   # transom
    bmesh.ops.remove_doubles(bm, verts=rows[-1], dist=1e-5)                 # the bow comes to a point
    bm.normal_update()
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.0035)              # planking with a visible rim
    hull = set(bm.faces)
    C.box_into(bm, (L * 0.62, B * 0.42, 0.002), (-0.012, 0, 0.006))          # floorboards
    for u in (0.18, 0.32, 0.46, 0.60, 0.74):                                # ribs
        w = B / 2 * (0.72 + 0.28 * min(1.0, u / 0.4)) if u < 0.4 else B / 2 * max(0.0, 1 - ((u - 0.4) / 0.6) ** 2)
        for sy in (-1, 1):
            C.box_into(bm, (0.003, 0.003, Dp * 0.8), ((u - 0.5) * L, sy * (w - 0.006), Dp * 0.5), 0,
                       Matrix.Rotation(sy * 0.35, 4, 'X'))
    for u in (0.3, 0.62):                                                   # thwarts
        w = B / 2 * (0.72 + 0.28 * min(1.0, u / 0.4)) if u < 0.4 else B / 2 * max(0.0, 1 - ((u - 0.4) / 0.6) ** 2)
        C.box_into(bm, (0.014, 2 * w - 0.004, 0.004), ((u - 0.5) * L, 0, Dp - 0.008))
    # oars: one shipped in the boat, one trailing in the water
    for (x, y, zz), yaw, pitch in (((0.0, 0.008, Dp - 0.004), 0.12, 0.0), ((-0.01, -0.06, Dp - 0.02), -0.9, -0.22)):
        Rm = Matrix.Rotation(yaw, 4, 'Z') @ Matrix.Rotation(pitch, 4, 'Y')
        C.box_into(bm, (0.12, 0.0035, 0.0035), Vector((x, y, zz)), 0, Rm)
        C.box_into(bm, (0.035, 0.011, 0.002), Vector((x, y, zz)) + (Rm.to_3x3() @ Vector((0.075, 0, 0))), 0, Rm)
    C.box_uv(bm, 9.0)
    bm.normal_update()

    def col(co, n, f):
        if f in hull:
            lp = Matrix.Rotation(-rot, 3, 'Z') @ (co - Vector((at[0], at[1], z)))
            inside = n.z > 0.5 or (Matrix.Rotation(-rot, 3, 'Z') @ n).y * lp.y < 0
            strake = 0.8 + 0.2 * math.sin(lp.z * 700)                       # clinker plank lines
            base = (0.58, 0.45, 0.32) if inside else (0.30, 0.22, 0.15)
            return tuple(c * strake for c in base)
        return C.lerp((0.36, 0.28, 0.21), (0.60, 0.50, 0.38), max(0.0, n.z))

    C.finish('rowboat', bm, [m['planks']], coll, at, rot, z, col, uv=9.0)


def net_on_poles(m, coll, a, b, z_fn):
    """A fishing net hung to dry between two crossed-pole trestles."""
    bm = bmesh.new()
    a, b = Vector(a), Vector(b)
    run = b - a
    d = run.normalized()
    ang = math.atan2(d.y, d.x)
    R = Matrix.Rotation(ang, 4, 'Z')
    hgt = 0.075
    for p in (a, b):                                                        # crossed poles
        z0 = z_fn(p.x, p.y)
        for s in (-1, 1):
            C.box_into(bm, (0.005, 0.005, hgt * 1.08), (p.x, p.y, z0 + hgt / 2), 0,
                       R @ Matrix.Rotation(s * 0.28, 4, 'X'))
    za, zb = z_fn(a.x, a.y) + hgt, z_fn(b.x, b.y) + hgt
    top = (a + b) / 2
    C.box_into(bm, (run.length + 0.01, 0.0025, 0.0025), (top.x, top.y, (za + zb) / 2), 1, R)   # top rope
    # the net: hanging strands, sagging between the poles
    cols = 13
    for k in range(cols + 1):
        t = k / cols
        p = a + run * t
        zt = za + (zb - za) * t - 0.006 * math.sin(math.pi * t)
        length = 0.05 + 0.01 * math.sin(math.pi * t * 3)
        C.box_into(bm, (0.0012, 0.0012, length), (p.x, p.y, zt - length / 2), 1, R)
    for r in range(1, 5):
        zz = r * 0.011
        C.box_into(bm, (run.length, 0.0012, 0.0012), (top.x, top.y, (za + zb) / 2 - zz - 0.006), 1,
                   R @ Matrix.Rotation(0.0, 4, 'Z'))
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.36, 0.28, 0.21), (0.58, 0.48, 0.37), max(0.0, n.z)) if f.material_index == 0
            else (0.085, 0.075, 0.055))
    return C.mesh_object('net', bm, [m['planks'], m['rope']], coll, smooth=False)


def basket(name, m, coll):
    bm = bmesh.new()
    body = C.cone_into(bm, 0.019, 0.024, 0.024, 14)
    bmesh.ops.delete(bm, geom=[f for f in body if f.normal.z > 0.9 and f.calc_center_median().z > 0.02],
                     context='FACES_ONLY')
    C.cone_into(bm, 0.025, 0.025, 0.004, 14, at=(0, 0, 0.022), cap=False)
    C.box_uv(bm, 14.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.40, 0.30, 0.18), (0.70, 0.56, 0.36), 0.5 + 0.5 * math.sin(co.z * 700)))
    return C.mesh_object(name, bm, [m['straw']], coll)


def grass_clump(name, seed, m, coll, blades=18):
    """A clump of wet grass: thin bent blades, darker at the root, some yellowed."""
    rng = C.rng_for(seed)
    bm = bmesh.new()
    for j in range(blades):
        a = rng.uniform(0, 2 * math.pi)
        hgt = rng.uniform(0.03, 0.065)
        lean = rng.uniform(0.1, 0.55)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-d.y, d.x, 0)) * 0.0022
        base = d * rng.uniform(0.0, 0.008)
        mid = base + d * hgt * math.sin(lean) * 0.35 + Vector((0, 0, hgt * 0.55))
        tip = base + d * hgt * math.sin(lean) * 1.1 + Vector((0, 0, hgt * math.cos(lean)))
        v = [bm.verts.new(base - side), bm.verts.new(base + side), bm.verts.new(mid + side * 0.7),
             bm.verts.new(mid - side * 0.7), bm.verts.new(tip)]
        bm.faces.new((v[0], v[1], v[2], v[3]))
        bm.faces.new((v[3], v[2], v[4]))
    bm.normal_update()
    bm.faces.index_update()
    yellow = {f.index for f in bm.faces if rng.random() < 0.2}
    C.paint(bm, lambda co, n, f: C.lerp((0.02, 0.03, 0.012), (0.20, 0.18, 0.07) if f.index in yellow else (0.12, 0.17, 0.05),
                                        min(1.0, co.z / 0.05)))
    return C.mesh_object(name, bm, [m['plants']], coll)


# ---- The tile --------------------------------------------------------------------------------

def build(coll, seed=9):
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('fishing')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_fishing', hidden=True)

    def pond_t(x, y):
        return math.hypot((x - POND.x) / POND_R[0], (y - POND.y) / POND_R[1]) * (1 + 0.12 * C.fbm(x, y, 2.6, 3, seed + 5))

    def h(x, y):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        t = pond_t(x, y)
        land = (0.012 + 0.012 * C.fbm(x, y, 2.5, 3, seed) + 0.016 * C.smoothstep(1.45, 1.12, t)) * rim
        bank = C.smoothstep(1.09, 0.99, t)                                  # an earth bank cut down to the water
        bed = LEVEL - 0.006 - 0.05 * C.smoothstep(0.98, 0.35, t)
        return land * (1 - bank) + bed * bank

    def classify(x, y):
        t = pond_t(x, y)
        if t < 0.985:
            return 3
        if t < 1.13:
            return 2
        if C.fbm(x, y, 2.8, 3, seed + 3) > 0.08:
            return 4                                                        # moss
        return None

    def ground_col(co, n):
        x, y = co.x, co.y
        k = classify(x, y)
        if k == 3:
            return (0.30, 0.30, 0.27)
        if k == 2:
            return C.lerp((0.46, 0.40, 0.34), (0.62, 0.54, 0.44), 0.5 + 0.5 * C.fbm(x, y, 5, 2, seed + 2))
        if k == 4:
            return C.lerp((0.38, 0.48, 0.30), (0.60, 0.60, 0.42), 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 1))
        return C.lerp((0.44, 0.34, 0.24), (0.60, 0.48, 0.34), 0.5 + 0.5 * C.fbm(x, y, 3.5, 3, seed + 6))

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        moss = C.smoothstep(-0.08, -0.01, co.z) * 0.6
        rock_c = (0.40 + 0.25 * wet, 0.44 + 0.27 * wet, 0.52 + 0.30 * wet)
        return C.lerp(rock_c, (0.40, 0.52, 0.30), moss)

    C.plinth('fishing_ground', h, [m['earth'], m['cliff'], m['mud'], m['bed'], m['grass']], coll,
             classify=classify, colour_top=ground_col, colour_side=cliff_col, seed=seed, cuts=56)

    # the water: a sheet over the pond, kept where the bed lies below it
    n = 44
    rx, ry = POND_R[0] * 1.25, POND_R[1] * 1.25
    bm = bmesh.new()
    grid = {}
    for i in range(n + 1):
        for j in range(n + 1):
            grid[i, j] = bm.verts.new((POND.x + (i / n - 0.5) * 2 * rx, POND.y + (j / n - 0.5) * 2 * ry, LEVEL))
    for i in range(n):
        for j in range(n):
            q = (grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1])
            if min(h(v.co.x, v.co.y) for v in q) < LEVEL - 0.0005:
                bm.faces.new(q)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    C.mesh_object('pond_water', bm, [m['water']], coll, smooth=False)

    def in_water(x, y, margin=0.0):
        return pond_t(x, y) < 0.95 - margin

    # fish: a shoal just under the surface, three leaping
    fishes = [fish(f'fish_{i}', seed + i, m, protos) for i in range(2)]
    items = []
    for x, y, r in C.scatter_points(rng, 16, lambda g: 0.03, lambda x, y, r: in_water(x, y, 0.1)
                                    and (Vector((x, y)) - JETTY[1]).length > 0.12):
        items.append((fishes[len(items) % 2], (x, y, LEVEL - rng.uniform(0.002, 0.006)), rng.uniform(0, 6.28),
                      rng.uniform(1.2, 1.6)))
    C.merge('shoal', items, coll)
    bm = bmesh.new()
    leapers = [(-0.18, 0.10, 0.4), (0.22, 0.22, 2.2), (-0.36, -0.12, 4.0)]
    for x, y, yaw in leapers:
        # a fish arcing out of the water, its splash ring and a few drops
        pose = (Matrix.Translation((x, y, LEVEL + 0.035)) @ Matrix.Rotation(yaw, 4, 'Z') @ Matrix.Rotation(-0.6, 4, 'Y')
                @ Matrix.Scale(1.5, 4))
        f_obj = fishes[0].data
        for poly in f_obj.polygons:
            bm.faces.new([bm.verts.new(pose @ f_obj.vertices[i].co) for i in poly.vertices])
    leap_faces = set(bm.faces)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.16, 0.20, 0.24), (0.82, 0.85, 0.88), max(0.0, -n.z)))
    C.mesh_object('leaping_fish', bm, [m['fish']], coll)

    # rain rings and splash rings on the water
    bm = bmesh.new()
    for x, y, r in C.scatter_points(rng, 24, lambda g: g.uniform(0.01, 0.026), lambda x, y, r: in_water(x, y, 0.06)):
        ring_into(bm, (x, y, LEVEL + 0.0012), r)
        if rng.random() < 0.4:
            ring_into(bm, (x, y, LEVEL + 0.0012), r * 0.55)
    for x, y, yaw in leapers:
        for r in (0.03, 0.045):
            ring_into(bm, (x - math.cos(yaw) * 0.02, y - math.sin(yaw) * 0.02, LEVEL + 0.0014), r, 0.0025)
        for k in range(6):
            a = rng.uniform(0, 2 * math.pi)
            C.blob_into(bm, 0.0022, (x + math.cos(a) * 0.025, y + math.sin(a) * 0.025, LEVEL + rng.uniform(0.006, 0.02)),
                        k, rough=0.1, subdiv=1)
    C.mesh_object('ripples', bm, [m['ripple']], coll, smooth=False)

    # lily pads in the still water on the left
    bm = bmesh.new()
    for x, y, r in C.scatter_points(rng, 14, lambda g: g.uniform(0.012, 0.02),
                                    lambda x, y, r: in_water(x, y) and not in_water(x, y, 0.22) and x < -0.15):
        lily_into(bm, (x, y, LEVEL + 0.001), r, rng.uniform(0, 6.28))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.06, 0.14, 0.05), (0.18, 0.30, 0.10), 0.5 + 0.5 * noise.noise(co * 80)))
    C.mesh_object('lily_pads', bm, [m['plants']], coll, smooth=False)

    # the jetty with its lantern, the boat moored alongside
    a, b = JETTY
    deck = 0.02
    jetty(m, coll, a, b, deck, rng)
    d = (b - a).normalized()
    side = Vector((-d.y, d.x))
    post_at = b - d * 0.012 - side * 0.03                                # lantern hangs out on the right
    lantern(m, coll, lantern_post(m, coll, (post_at.x, post_at.y), math.atan2(-side.y, -side.x), deck), energy=0.9)
    boat_at = b - d * 0.07 + side * 0.085                                # the boat on the pond side
    rowboat(m, coll, (boat_at.x, boat_at.y), math.atan2(d.y, d.x) + 0.1, LEVEL - 0.001)

    # the net drying on the front-left bank, the basket of the catch by the jetty
    net_on_poles(m, coll, (-0.34, -0.48), (-0.17, -0.57), h)
    basket_p = basket('basket', m, protos)
    bx, by = 0.22, -0.56
    C.place(basket_p, coll, (bx, by, h(bx, by)), 0.0)
    catch = []
    for k in range(9):
        a_ = rng.uniform(0, 2 * math.pi)
        rr = 0.013 * math.sqrt(rng.random())
        catch.append((fishes[k % 2], (bx + math.cos(a_) * rr, by + math.sin(a_) * rr, h(bx, by) + 0.022 + (k // 4) * 0.004),
                      rng.uniform(0, 6.28), 0.85))
    for x, y in ((0.27, -0.58), (0.255, -0.605)):
        catch.append((fishes[0], (x, y, h(x, y) + 0.004), rng.uniform(0, 6.28), 0.9))
    C.merge('catch', catch, coll)

    # reeds and cattails standing in the shallows
    clumps = [reeds(f'reeds_{i}', seed + i, m, protos) for i in range(3)]
    spots = [(-0.56, 0.02), (-0.52, 0.10), (-0.50, 0.16), (0.06, 0.50), (0.12, 0.50), (0.18, 0.47), (0.55, 0.04),
             (0.52, -0.06), (0.50, -0.12), (-0.40, -0.36), (-0.35, -0.39), (0.36, 0.38)]
    items = []
    for i, (x, y) in enumerate(spots):
        t = pond_t(x, y)
        k = 1.0 / max(t, 1e-3)                                       # pull each spot onto the waterline
        px, py = POND.x + (x - POND.x) * k * 0.97, POND.y + (y - POND.y) * k * 0.97
        items.append((clumps[i % 3], (px, py, h(px, py) - 0.004), rng.uniform(0, 6.28), rng.uniform(1.2, 1.6)))
    C.merge('reeds', items, coll)

    # the layered rock shelf (back left) stepping down into the pond, flat stones along the bank
    bm = bmesh.new()
    for (cx, cy), r0, layers in (((-0.46, 0.40), 0.15, 5), ((-0.34, 0.36), 0.09, 2), ((-0.58, 0.26), 0.08, 3),
                                 ((-0.27, 0.49), 0.07, 3), ((-0.40, 0.50), 0.07, 2)):
        zz = h(cx, cy) - 0.012 if pond_t(cx, cy) > 1.0 else LEVEL - 0.02
        for L in range(layers):
            r = r0 * (1 - 0.2 * L) * rng.uniform(0.9, 1.05)
            hh = rng.uniform(0.028, 0.04)
            ox, oy = rng.uniform(-0.25, 0.25) * r0 * L * 0.5, rng.uniform(-0.25, 0.25) * r0 * L * 0.5 + 0.01 * L
            shard_into(bm, rng, (cx + ox, cy + oy, zz), r, hh, taper=0.12, points=18, chip=0.004)
            zz += hh * 0.92
    for k in range(30):
        a = k / 30 * 2 * math.pi + rng.uniform(-0.08, 0.08)
        x, y = POND.x + math.cos(a) * POND_R[0], POND.y + math.sin(a) * POND_R[1]
        t = pond_t(x, y)
        kk = rng.uniform(0.98, 1.1) / max(t, 1e-3)
        x, y = POND.x + (x - POND.x) * kk, POND.y + (y - POND.y) * kk
        if (Vector((x, y)) - JETTY[0]).length < 0.08 or rng.random() < 0.25:
            continue
        shard_into(bm, rng, (x, y, max(h(x, y), LEVEL) - 0.004), rng.uniform(0.028, 0.05), rng.uniform(0.016, 0.03),
                   taper=0.2, points=12, chip=0.003)
    C.box_uv(bm, 3.0)
    off = Vector((2.1, 0.7, 0))

    def rock_col(co, n, f):
        k = noise.noise(co * 6 + off) * 0.5 + noise.noise(co * 19) * 0.25
        base = C.lerp(ROCK_DARK, ROCK_LIGHT, min(1.0, max(0.0, 0.35 + 0.6 * k + 1.5 * co.z)))
        strata = 0.82 + 0.18 * math.sin(co.z * 320)                         # layered slate
        base = tuple(c * strata for c in base)
        wet = 1 - C.smoothstep(LEVEL, LEVEL + 0.02, co.z)                    # darker at the waterline
        base = tuple(c * (1 - 0.45 * wet) for c in base)
        return C.lerp(base, (0.26, 0.32, 0.18), C.smoothstep(0.7, 0.95, n.z) * 0.45 * C.smoothstep(LEVEL + 0.01, LEVEL + 0.03, co.z))

    C.paint(bm, rock_col)
    C.mesh_object('rocks', bm, [m['crag']], coll, smooth=False)
    bould = [boulder(f'boulder_{i}', seed + 20 + i, m, protos) for i in range(3)]
    items = [(bould[i % 3], (x, y, h(x, y) - 0.01), rng.uniform(0, 6.28), s) for i, (x, y, s) in enumerate(
        ((-0.62, -0.02, 1.4), (-0.66, 0.08, 0.8), (0.60, 0.18, 1.5), (0.66, 0.10, 0.9), (-0.30, -0.62, 1.2),
         (-0.22, -0.66, 0.7), (0.44, 0.40, 1.0), (0.02, -0.62, 0.6), (-0.58, -0.30, 0.7)))]
    items += [(bould[i % 3], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.12, 0.28))
              for i, (x, y, r) in enumerate(C.scatter_points(rng, 40, lambda g: 0.012,
                                                             lambda x, y, r: pond_t(x, y) > 1.05 and C.hexdist(x, y) < 0.93))]
    C.merge('boulders', items, coll)

    # puddles on the rim, grass and tufts
    for x, y, r in ((0.52, -0.40, 0.03), (0.62, -0.18, 0.022), (-0.10, -0.66, 0.025), (0.30, 0.56, 0.025),
                    (-0.66, -0.20, 0.02)):
        if pond_t(x, y) > 1.15:
            puddle(m, coll, x, y, r, h(x, y), seed)

    def grass_ok(x, y, r):
        return C.hexdist(x, y) < 0.93 and pond_t(x, y) > 1.1 and (Vector((x, y)) - Vector((-0.45, 0.41))).length > 0.14

    clumps = [grass_clump(f'fgrass_{i}', seed + i, m, protos) for i in range(3)]
    items = []
    for cx, cy, r in C.scatter_points(rng, 18, lambda g: 0.05, grass_ok):
        for k in range(rng.randint(3, 6)):
            x, y = cx + rng.uniform(-0.035, 0.035), cy + rng.uniform(-0.035, 0.035)
            if grass_ok(x, y, 0):
                items.append((clumps[rng.randrange(3)], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28),
                              rng.uniform(0.7, 1.2)))
    C.merge('grass', items, coll)

    # driftwood at the back, a barrel and a crate where the jetty meets the bank
    logs = [log(f'drift_{i}', m, protos, r=0.008, length=0.13, mossy=True) for i in range(2)]
    C.merge('driftwood', [(logs[0], (0.38, 0.52, h(0.38, 0.52) - 0.004), 0.4, 1.0),
                          (logs[1], (0.41, 0.50, h(0.41, 0.50) + 0.004), -0.5, 0.85),
                          (logs[0], (0.33, 0.55, h(0.33, 0.55) - 0.004), 1.3, 0.7)], coll)
    C.place(barrel('fbarrel', m, protos), coll, (0.48, -0.40, h(0.48, -0.40)), 0.4)
    C.place(crate('fcrate', m, protos), coll, (0.47, -0.46, h(0.47, -0.46)), 0.3)
    lived_tiles.add('fishing', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
