"""Props the tiles share: logs, mossy rocks, grass tufts, ferns, lanterns, puddles, barrels,
crates, sacks, fences, rock shards, boulders, dressed stone blocks and the wheelbarrow.
Each takes the tile's material dict (keys: bark, wood_end, rock, plants, planks, iron, cloth,
crag, cut, ...) and returns a mesh object to use as a prototype (place copies with
common.place, or merge them with common.merge), or builds the object in place."""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C

WOOD_END = (0.42, 0.27, 0.15)
ROCK_DARK = (0.22, 0.23, 0.26)
ROCK_LIGHT = (0.50, 0.52, 0.56)
MOSS = (0.34, 0.44, 0.22)
CUT_STONE = (0.42, 0.42, 0.42)


def log(name, m, coll, r=0.018, length=0.15, mossy=False):
    bm = bmesh.new()
    faces = C.cone_into(bm, r, r * 0.95, length, 8, at=(-length / 2, 0, r),
                        rot=Matrix.Rotation(math.pi / 2, 4, 'Y'))
    bm.normal_update()
    for f in faces:
        f.material_index = 1 if abs(f.normal.x) > 0.9 else 0
    C.box_uv(bm, 6.0)
    tint = (0.55, 0.62, 0.42) if mossy else (0.8, 0.72, 0.65)
    C.paint(bm, lambda co, n, f: WOOD_END if f.material_index == 1 else
            C.lerp(tuple(t * 0.7 for t in tint), tint, max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['bark'], m['wood_end']], coll)


def rock(name, seed, m, coll):
    bm = bmesh.new()
    C.blob_into(bm, 1.0, (0, 0, 0.25), seed, squash=0.6, rough=0.38)
    C.box_uv(bm, 1.5)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.45, 0.45, 0.47), (0.42, 0.55, 0.30), C.smoothstep(0.4, 0.9, n.z)))
    return C.mesh_object(name, bm, [m['rock']], coll)


def tuft(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    blades = 8
    for j in range(blades):
        a = j * 2 * math.pi / blades + rng.uniform(-0.3, 0.3)
        h = rng.uniform(0.035, 0.055)
        lean = rng.uniform(0.25, 0.6)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-d.y, d.x, 0)) * 0.004
        base = d * 0.006
        tip = base + d * h * math.sin(lean) + Vector((0, 0, h * math.cos(lean)))
        bm.faces.new((bm.verts.new(base - side), bm.verts.new(base + side), bm.verts.new(tip)))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.025, 0.040, 0.015), (0.14, 0.16, 0.05), min(1.0, co.z / 0.045)))
    return C.mesh_object(name, bm, [m['plants']], coll)


def fern(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    fronds = 7
    for j in range(fronds):
        a = j * 2 * math.pi / fronds + rng.uniform(-0.2, 0.2)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-d.y, d.x, 0))
        length = rng.uniform(0.07, 0.10)
        prev = None
        for s in range(5):
            t = s / 4
            p = d * (length * t) + Vector((0, 0, 0.045 * math.sin(t * math.pi * 0.85)))
            w = 0.014 * math.sin(math.pi * min(1.0, t * 1.1 + 0.08))
            pair = (bm.verts.new(p - side * w), bm.verts.new(p + side * w))
            if prev:
                bm.faces.new((prev[0], prev[1], pair[1], pair[0]))
            prev = pair
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.018, 0.045, 0.016), (0.06, 0.12, 0.035), min(1.0, co.z / 0.04)))
    return C.mesh_object(name, bm, [m['plants']], coll)


def lantern(m, coll, at, energy=0.7, name='lantern'):
    """A small glowing lantern box with an iron cap and its warm point light, centred at [at]."""
    import bpy
    at = Vector(at)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(at) @ Matrix.Diagonal((0.02, 0.02, 0.028, 1)))
    C.mesh_object(name, bm, [m['lantern']], coll, smooth=False)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation(at + Vector((0, 0, 0.02)))
                          @ Matrix.Diagonal((0.024, 0.024, 0.008, 1)))
    C.mesh_object(name + '_cap', bm, [m['iron']], coll, smooth=False)
    light = bpy.data.lights.new(name + '_light', 'POINT')
    light.energy = energy
    light.color = (1.0, 0.58, 0.25)
    light.shadow_soft_size = 0.03
    lo = bpy.data.objects.new(name + '_light', light)
    lo.location = at - Vector((0, 0, 0.02))
    coll.objects.link(lo)
    return lo


def lantern_post(m, coll, at, rot, z):
    """A gallows post: upright, arm and brace, the lantern hanging on a short chain."""
    bm = bmesh.new()
    C.box_into(bm, (0.012, 0.012, 0.20), (0, 0, 0.10))
    C.box_into(bm, (0.072, 0.01, 0.01), (0.03, 0, 0.195))
    C.box_into(bm, (0.006, 0.006, 0.048), (0.019, 0, 0.176), 0, Matrix.Rotation(math.radians(45), 4, 'Y'))
    C.box_into(bm, (0.032, 0.032, 0.012), (0, 0, 0.006))
    C.box_into(bm, (0.002, 0.002, 0.022), (0.058, 0, 0.181), 1)
    C.finish('lantern_post', bm, [m['planks'], m['iron']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.30, 0.23, 0.17), (0.50, 0.40, 0.30), max(0.0, n.z)) if f.material_index == 0
             else (1, 1, 1))
    p = Matrix.Rotation(rot, 3, 'Z') @ Vector((0.058, 0, 0))
    return (at[0] + p.x, at[1] + p.y, z + 0.158)


def puddle(m, coll, x, y, r, z, seed=0.0):
    bm = bmesh.new()
    ring = []
    for k in range(14):
        a = k / 14 * 2 * math.pi
        rr = r * (1 + 0.3 * C.fbm(math.cos(a), math.sin(a), 1.3, 2, seed + x * 10 + y))
        ring.append(bm.verts.new((x + math.cos(a) * rr, y + math.sin(a) * rr * 0.8, z + 0.003)))
    bm.faces.new(ring)
    return C.mesh_object('puddle', bm, [m['puddle']], coll, smooth=False)


def ring_into(bm, at, r, width=0.0011, segs=18):
    """A thin flat ring (a raindrop ripple) into [bm]."""
    inner, outer = [], []
    for k in range(segs):
        a = k * 2 * math.pi / segs
        inner.append(bm.verts.new((at[0] + math.cos(a) * (r - width), at[1] + math.sin(a) * (r - width), at[2])))
        outer.append(bm.verts.new((at[0] + math.cos(a) * r, at[1] + math.sin(a) * r, at[2])))
    for k in range(segs):
        j = (k + 1) % segs
        bm.faces.new((inner[k], outer[k], outer[j], inner[j]))


def barrel(name, m, coll):
    bm = bmesh.new()
    staves = C.cone_into(bm, 0.017, 0.017, 0.042, 10)
    for v in {v for f in staves for v in f.verts}:
        bulge = 1 + 0.12 * math.sin(math.pi * v.co.z / 0.042)
        v.co.x *= bulge
        v.co.y *= bulge
    for zz in (0.008, 0.032):
        for f in C.cone_into(bm, 0.0195, 0.0195, 0.003, 10, at=(0, 0, zz)):
            f.material_index = 1
    C.box_uv(bm, 12.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: (0.5, 0.42, 0.36) if f.material_index == 0 else (1, 1, 1))
    return C.mesh_object(name, bm, [m['planks'], m['iron']], coll)


def crate(name, m, coll):
    bm = bmesh.new()
    C.box_into(bm, (0.035, 0.035, 0.035), (0, 0, 0.0175))
    for k in range(4):                                                   # corner battens
        C.box_into(bm, (0.006, 0.006, 0.036), (0.016 * (1 if k % 2 else -1), 0.016 * (1 if k < 2 else -1), 0.0175))
    C.box_uv(bm, 14.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.40, 0.34, 0.28), (0.70, 0.62, 0.52), max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['planks']], coll, smooth=False)


def sack(name, seed, m, coll, tone=1.0):
    bm = bmesh.new()
    C.blob_into(bm, 0.018, (0, 0, 0.014), seed, squash=0.8, rough=0.15, subdiv=2)
    C.cone_into(bm, 0.006, 0.009, 0.01, 6, at=(0, 0, 0.026))
    C.box_uv(bm, 10.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: tuple(c * tone for c in C.lerp((0.45, 0.41, 0.34), (0.78, 0.72, 0.60), max(0.0, n.z))))
    return C.mesh_object(name, bm, [m['cloth']], coll)


def fence(m, coll, points, z_fn, name='fence', post_gap=0.07):
    """A post-and-two-rail fence along a polyline of (x, y) points."""
    bm = bmesh.new()
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        a, b = Vector((ax, ay)), Vector((bx, by))
        seg = b - a
        n = max(1, round(seg.length / post_gap))
        ang = math.atan2(seg.y, seg.x)
        for i in range(n + 1):
            p = a + seg * (i / n)
            zz = z_fn(p.x, p.y)
            C.box_into(bm, (0.008, 0.008, 0.05), (p.x, p.y, zz + 0.022), 0, Matrix.Rotation(ang, 4, 'Z'))
        mid = (a + b) / 2
        zz = z_fn(mid.x, mid.y)
        for hgt in (0.018, 0.036):
            C.box_into(bm, (seg.length, 0.005, 0.006), (mid.x, mid.y, zz + hgt), 0, Matrix.Rotation(ang, 4, 'Z'))
    C.box_uv(bm, 10.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.36, 0.32, 0.28), (0.62, 0.56, 0.48), max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['planks']], coll, smooth=False)


# ---- Stone ---------------------------------------------------------------------------------

def shard_into(bm, rng, foot, radius, height, taper=0.55, lean=(0.0, 0.0), points=14, chip=0.006,
               cut=None, cut_faces=None):
    """One convex rock shard standing at [foot] (x, y, z): the hull of random points in a
    tapering, leaning column. cut = (normal xy, offset): points beyond that plane are pressed
    onto it, leaving one flat quarried face (collected into cut_faces). Returns its faces."""
    before = set(bm.faces)
    fx, fy, fz = foot
    verts = []
    for k in range(points):
        if k < 5:
            u, spread = 0.0, rng.uniform(0.8, 1.0)                 # a broad foot
        elif k < 7 or (cut is not None and k < 11):
            u, spread = ((1.0, rng.uniform(0.6, 1.0)) if cut is not None     # a quarried block: flat top
                         else (rng.uniform(0.9, 1.0), rng.uniform(0.0, 0.5)))  # the tip
        else:
            u, spread = rng.random(), math.sqrt(rng.uniform(0.3, 1.0))
        a = rng.uniform(0, 2 * math.pi)
        r = radius * (1 - taper * u) * spread
        p = Vector((math.cos(a) * r, math.sin(a) * r))
        if cut is not None:
            n, off = cut
            d = p.dot(n)
            if d > off:
                p -= n * (d - off)
        verts.append(bm.verts.new((fx + p.x + lean[0] * u, fy + p.y + lean[1] * u,
                                   fz - 0.03 + (height + 0.03) * u)))
    ret = bmesh.ops.convex_hull(bm, input=verts)
    junk = {v for v in ret['geom_interior'] + ret['geom_unused'] if isinstance(v, bmesh.types.BMVert)}
    if junk:
        bmesh.ops.delete(bm, geom=list(junk), context='VERTS')
    faces = [f for f in bm.faces if f not in before]
    edges = list({e for f in faces for e in f.edges})
    bmesh.ops.subdivide_edges(bm, edges=edges, cuts=1, use_grid_fill=True)
    faces = [f for f in bm.faces if f not in before]
    bm.normal_update()
    off3 = Vector((fx * 7.1, fy * 5.3, 0.4))
    for v in {v for f in faces for v in f.verts}:
        if cut is not None:
            n, off = cut
            if (v.co.x - fx) * n.x + (v.co.y - fy) * n.y > off - 0.002:
                continue                                            # the quarried face stays flat
        v.co += v.normal * noise.noise(v.co * 28 + off3) * chip
    bm.normal_update()
    if cut is not None and cut_faces is not None:
        n3 = Vector((cut[0].x, cut[0].y, 0))
        cut_faces.update(f for f in faces if f.normal.dot(n3) > 0.95)
    return faces


def boulder(name, seed, m, coll, radius=0.03, height=0.04):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    shard_into(bm, rng, (0, 0, 0.02), radius, height, taper=0.35, points=12, chip=0.003)
    C.box_uv(bm, 3.0)
    C.paint(bm, lambda co, n, f: C.lerp(ROCK_DARK, MOSS if n.z > 0.6 else ROCK_LIGHT,
                                        0.3 + 0.5 * max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['crag']], coll, smooth=False)


def block(name, seed, m, coll, size=(0.05, 0.034, 0.03)):
    """A dressed stone block with chamfered edges that catch the light."""
    rng = C.rng_for(seed)
    bm = bmesh.new()
    C.box_into(bm, size, (0, 0, size[2] / 2))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.0035, offset_type='OFFSET', segments=1, profile=0.5,
                    affect='EDGES', clamp_overlap=True)
    for v in bm.verts:
        v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.0012
    C.box_uv(bm, 6.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.22, 0.22, 0.23), CUT_STONE,
                                        0.35 + 0.5 * max(0.0, n.z) + 0.15 * noise.noise(co * 60 + Vector((seed, 0, 0)))))
    return C.mesh_object(name, bm, [m['cut']], coll, smooth=False)


def wheelbarrow(m, coll, at, rot, z):
    """A plank barrow: splayed tray, one iron-shod wheel in front, two handles resting on legs."""
    bm = bmesh.new()
    tray = C.cone_into(bm, 0.026, 0.036, 0.024, 4, at=(0, 0, 0.022), rot=Matrix.Rotation(math.pi / 4, 4, 'Z'))
    for v in {v for f in tray for v in f.verts}:
        v.co.x *= 1.35
    bmesh.ops.delete(bm, geom=[f for f in tray if f.normal.z > 0.9 and f.calc_center_median().z > 0.04],
                     context='FACES_ONLY')
    wheel = C.cone_into(bm, 0.016, 0.016, 0.007, 12, at=(0.052, 0.0035, 0.016), rot=Matrix.Rotation(math.pi / 2, 4, 'X'))
    for f in wheel:
        f.material_index = 1
    for sy in (-1, 1):
        C.box_into(bm, (0.11, 0.005, 0.005), (-0.012, sy * 0.022, 0.03), 0, Matrix.Rotation(math.radians(-8), 4, 'Y'))
        C.box_into(bm, (0.005, 0.005, 0.024), (-0.03, sy * 0.022, 0.012))
    C.finish('wheelbarrow', bm, [m['planks'], m['iron']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.34, 0.27, 0.20), (0.55, 0.45, 0.34), max(0.0, n.z)) if f.material_index == 0
             else (1, 1, 1), uv=9.0)
