"""Signs of everyday life for the tiles (realism step 5, no animals): a washing line, a vegetable
plot, a stone well, straw beehives on a bench, a fish-drying rack, pots drying on a plank, a water
trough, a bench, a traveller's camp, a tattered banner, a cairn.

Scale: a barrel is 0.042 tall, so a metre is about 0.047. Each builder makes its object in place:
(m, coll, at, rot, z_fn) with at = (x, y) on the tile, rot about z, z_fn(x, y) the ground height.
All low and small: they stand inside RIM_CLEAR like everything else, so pieces stay seen.
Materials are shared by name across the tiles (one texture each in the files)."""
import math

import bmesh
from mathutils import Matrix, Vector

import common as C

M = 0.047                     # a metre


def mats(m):
    """The tile's materials plus the few these props need."""
    out = dict(m)
    out.setdefault('planks', C.material('planks', 'old_planks_02', rough=0.45, normal=0.8))
    out.setdefault('cloth', C.material('sailcloth', rough=0.75))
    out.setdefault('straw', C.material('straw', 'thatch_roof_angled', rough=0.8, normal=0.8, gain=0.72))
    out.setdefault('stone', C.material('fieldstone', 'castle_wall_slates', rough=0.45, normal=1.0))
    out.setdefault('rope', C.material('rope', rough=0.8))
    out.setdefault('plants', C.material('plants', rough=0.6))
    out.setdefault('iron', C.material('iron', colour=(0.2, 0.2, 0.22), rough=0.45, metallic=0.7, vcol=False))
    out['garden'] = C.material('garden_soil', 'farm_soil', rough=0.7, normal=0.6)
    out['linen'] = C.material('linen', rough=0.85)
    out['terracotta'] = C.material('terracotta', rough=0.75)
    return out


def _wood(co, n, f, lo=(0.30, 0.23, 0.17), hi=(0.52, 0.42, 0.31)):
    return C.lerp(lo, hi, 0.5 + 0.5 * max(-1.0, min(1.0, n.z)))


def _rot_to(a, b):
    """The rotation turning +z towards b - a, and the distance."""
    d = Vector(b) - Vector(a)
    return d.to_track_quat('Z', 'Y').to_matrix().to_4x4(), d.length


def _stick_into(bm, a, b, r, mi=0, segs=5):
    """A round stick from a to b (3D points) into bm."""
    rot, length = _rot_to(a, b)
    return C.cone_into(bm, r, r * 0.85, length, segs, at=a, rot=rot)


def washing_line(m, coll, a, b, z_fn, rng, colours=None):
    """Two posts, a sagging line and four or five pieces of washing on it."""
    a3 = Vector((a[0], a[1], z_fn(*a))); b3 = Vector((b[0], b[1], z_fn(*b)))
    top = 1.75 * M
    bm = bmesh.new()
    for p in (a3, b3):
        _stick_into(bm, p - Vector((0, 0, 0.01)), p + Vector((0, 0, top)), 0.0035)
    C.box_uv(bm, 8.0); bm.normal_update()
    C.paint(bm, _wood)
    C.mesh_object('washing_posts', bm, [m['planks']], coll)
    # the line: a sagging curve
    pts = []
    for k in range(13):
        t = k / 12
        p = a3.lerp(b3, t) + Vector((0, 0, top - 0.004 - 0.012 * math.sin(math.pi * t)))
        pts.append(p)
    bm = bmesh.new()
    for p, q in zip(pts, pts[1:]):
        _stick_into(bm, p, q, 0.0007, segs=4)
    C.paint(bm, lambda co, n, f: (0.62, 0.56, 0.45))
    C.mesh_object('washing_line', bm, [m['rope']], coll)
    # the washing: shirts, sheets and cloths hanging from it
    colours = colours or [(0.78, 0.75, 0.68), (0.42, 0.46, 0.55), (0.62, 0.5, 0.38), (0.74, 0.72, 0.64),
                          (0.5, 0.35, 0.3)]
    bm = bmesh.new()
    layer = bm.faces.layers.int.new('c')            # which colour each piece takes
    along = (b3 - a3).normalized()
    side = along.cross(Vector((0, 0, 1))).normalized()
    t = 0.12
    i = 0
    while t < 0.86:
        w = rng.uniform(0.022, 0.04)
        hgt = rng.uniform(0.022, 0.04)
        p = a3.lerp(b3, t + w / 2 / (b3 - a3).length)
        sag = 0.012 * math.sin(math.pi * (t + w / 2 / (b3 - a3).length))
        top_z = p.z + top - 0.004 - sag
        rot = Matrix((along, side, (0, 0, 1))).transposed().to_4x4()
        faces = C.box_into(bm, (w, 0.0012, hgt), (p.x, p.y, top_z - hgt / 2), mi=0,
                           rot=rot @ Matrix.Rotation(rng.uniform(-0.12, 0.12), 4, 'X'))
        for f in faces:
            f[layer] = i % len(colours)
        i += 1
        t += w / (b3 - a3).length + rng.uniform(0.03, 0.08)
    C.box_uv(bm, 20.0); bm.normal_update()
    C.paint(bm, lambda co, n, f: colours[f[layer]])
    C.mesh_object('washing', bm, [m['linen']], coll, smooth=False)


def veg_plot(m, coll, at, rot, z_fn, size=(0.15, 0.1), rows=4, rng=None):
    """Raised rows of dark soil with cabbages and leeks, a wattle edge on two sides."""
    import random
    rng = rng or random.Random(1)
    z = z_fn(*at)
    bm = bmesh.new()
    sx, sy = size
    for r in range(rows):
        y = -sy / 2 + (r + 0.5) * sy / rows
        C.box_into(bm, (sx, sy / rows * 0.62, 0.008), (0, y, 0.002))
    C.finish('veg_rows', bm, [m['garden']], coll, at, rot, z, lambda co, n, f: (0.5, 0.42, 0.36), uv=12.0)
    bm = bmesh.new()
    for r in range(rows):
        y = -sy / 2 + (r + 0.5) * sy / rows
        n = int(sx / 0.022)
        for k in range(n):
            x = -sx / 2 + (k + 0.5) * sx / n + rng.uniform(-0.003, 0.003)
            if r % 2:                                              # leeks: thin upright tufts
                for j in range(3):
                    C.cone_into(bm, 0.0018, 0.0, 0.014 + rng.uniform(0, 0.005), 4,
                                at=(x + rng.uniform(-0.002, 0.002), y + rng.uniform(-0.002, 0.002), 0.008),
                                rot=Matrix.Rotation(rng.uniform(-0.25, 0.25), 4, 'X'))
            else:                                                  # cabbages: round leafy heads
                C.blob_into(bm, 0.0065, (x, y, 0.012), rng.uniform(0, 50), squash=0.75, rough=0.35, subdiv=1)
    C.finish('veg_plants', bm, [m['plants']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.16, 0.26, 0.12), (0.36, 0.5, 0.24), max(0.0, n.z)), flat=(0,))
    # a low wattle fence along the back and one side
    bm = bmesh.new()
    for (x0, y0), (x1, y1) in (((-sx / 2 - 0.008, sy / 2 + 0.008), (sx / 2 + 0.008, sy / 2 + 0.008)),
                               ((-sx / 2 - 0.008, -sy / 2 - 0.008), (-sx / 2 - 0.008, sy / 2 + 0.008))):
        L = math.hypot(x1 - x0, y1 - y0)
        n = max(2, int(L / 0.025))
        for k in range(n + 1):
            t = k / n
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            C.cone_into(bm, 0.0016, 0.0014, 0.02, 4, at=(x, y, -0.004))
        for hh in (0.006, 0.011, 0.016):
            _stick_into(bm, Vector((x0, y0, hh)), Vector((x1, y1, hh)), 0.0013, segs=4)
    C.finish('veg_fence', bm, [m['planks']], coll, at, rot, z, lambda co, n, f: (0.36, 0.28, 0.2))


def well(m, coll, at, rot, z_fn):
    """A round fieldstone well: a low wall, two posts, a little shingled roof, the winch, a bucket."""
    z = z_fn(*at)
    r = 0.6 * M
    bm = bmesh.new()
    for course in range(4):
        n = 12
        for k in range(n):
            a = (k + 0.5 * (course % 2)) / n * 2 * math.pi
            C.box_into(bm, (0.012, 0.009, 0.0085), (math.cos(a) * r, math.sin(a) * r, 0.0045 + course * 0.0088),
                       rot=Matrix.Rotation(a, 4, 'Z'))
    C.finish('well_wall', bm, [m['stone']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.36, 0.36, 0.38), (0.55, 0.55, 0.56), max(0.0, n.z)), uv=14.0)
    # the dark water inside
    bm = bmesh.new()
    C.cone_into(bm, r * 0.82, r * 0.82, 0.002, 12, at=(0, 0, 0.022))
    C.finish('well_water', bm, [m['puddle']], coll, at, rot, z, lambda co, n, f: (0.1, 0.12, 0.14))
    # posts, roof frame, winch
    post_h = 0.085
    bm = bmesh.new()
    for s in (-1, 1):
        C.box_into(bm, (0.005, 0.005, post_h), (s * (r + 0.004), 0, post_h / 2))
    _stick_into(bm, Vector((-(r + 0.006), 0, 0.052)), Vector((r + 0.006, 0, 0.052)), 0.003, segs=6)  # winch
    C.box_into(bm, (0.002, 0.014, 0.002), (r + 0.01, 0.005, 0.052))                                  # crank
    _stick_into(bm, Vector((0, 0, 0.051)), Vector((0, 0, 0.03)), 0.0005, segs=3)                      # rope
    C.finish('well_frame', bm, [m['planks']], coll, at, rot, z, _wood, uv=10.0)
    bm = bmesh.new()
    for s in (-1, 1):                                    # two roof slopes
        C.box_into(bm, (2 * r + 0.03, 0.03, 0.002), (0, s * 0.011, post_h + 0.008),
                   rot=Matrix.Rotation(s * math.radians(40), 4, 'X'))
    C.finish('well_roof', bm, [m['planks']], coll, at, rot, z, lambda co, n, f: (0.34, 0.27, 0.2), uv=14.0)
    bm = bmesh.new()                                     # the bucket on the rim
    C.cone_into(bm, 0.0045, 0.0055, 0.009, 8, at=(r * 0.75, -r * 0.62, 0.035))
    C.finish('well_bucket', bm, [m['planks']], coll, at, rot, z, lambda co, n, f: (0.45, 0.35, 0.25))


def beehives(m, coll, at, rot, z_fn, n=3):
    """Straw skeps (woven domes) in a row on a plank bench."""
    z = z_fn(*at)
    L = 0.025 * n + 0.01
    bm = bmesh.new()
    C.box_into(bm, (L, 0.022, 0.003), (0, 0, 0.017))
    for s in (-1, 1):
        C.box_into(bm, (0.004, 0.018, 0.016), (s * (L / 2 - 0.005), 0, 0.008))
    C.finish('hive_bench', bm, [m['planks']], coll, at, rot, z, _wood, uv=10.0)
    bm = bmesh.new()
    for k in range(n):
        x = -L / 2 + 0.005 + 0.0125 + k * 0.025
        faces = C.blob_into(bm, 0.0105, (x, 0, 0.0185), 3 + k, squash=1.15, rough=0.04, subdiv=2)
        for v in {v for f in faces for v in f.verts}:      # flat bottom, ridged coils
            if v.co.z < 0.0185:
                v.co.z = 0.0185
            v.co.x += (v.co.x - x) * 0.06 * math.sin(v.co.z * 900)
    C.finish('hives', bm, [m['straw']], coll, at, rot, z, lambda co, n, f: (0.72, 0.6, 0.42), uv=30.0, smooth=True)


def fish_rack(m, coll, a, b, z_fn, rng, fish_proto=None):
    """Two A-frames and a pole, fish hung in pairs along it to dry."""
    a3 = Vector((a[0], a[1], z_fn(*a))); b3 = Vector((b[0], b[1], z_fn(*b)))
    along = (b3 - a3).normalized()
    side = along.cross(Vector((0, 0, 1))).normalized()
    top = 0.065
    bm = bmesh.new()
    for p in (a3, b3):
        for s in (-1, 1):
            _stick_into(bm, p + side * s * 0.016, p + Vector((0, 0, top + 0.004)), 0.0022)
    _stick_into(bm, a3 + Vector((0, 0, top)) - along * 0.008, b3 + Vector((0, 0, top)) + along * 0.008, 0.0022)
    C.box_uv(bm, 8.0); bm.normal_update()
    C.paint(bm, _wood)
    C.mesh_object('fish_rack', bm, [m['planks']], coll)
    # the fish: slim bodies hanging head down
    bm = bmesh.new()
    L = (b3 - a3).length
    k = 0.08
    while k < 0.92:
        p = a3.lerp(b3, k) + Vector((0, 0, top - 0.004))
        for s in (-1, 1):
            q = p + side * s * 0.003
            body = C.cone_into(bm, 0.0035, 0.0012, 0.022, 6, at=q - Vector((0, 0, 0.024)))
            for v in {v for f in body for v in f.verts}:
                v.co += side * (v.co - q).dot(side) * -0.4       # flatten sideways
            C.cone_into(bm, 0.0012, 0.0035, 0.004, 4, at=q - Vector((0, 0, 0.003)))   # the tail at the top
        k += rng.uniform(0.1, 0.15)
    C.box_uv(bm, 20.0); bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.36, 0.33, 0.3), (0.62, 0.6, 0.55), max(0.0, n.z) * 0.6 + 0.2))
    C.mesh_object('drying_fish', bm, [m.get('fish', m['cloth'])], coll)


def drying_pots(m, coll, at, rot, z_fn, rng, n=5):
    """Fresh clay pots set out in a row on a plank laid over two stones."""
    z = z_fn(*at)
    L = 0.02 * n + 0.012
    bm = bmesh.new()
    C.box_into(bm, (L, 0.02, 0.003), (0, 0, 0.011))
    C.finish('pot_plank', bm, [m['planks']], coll, at, rot, z, _wood, uv=10.0)
    bm = bmesh.new()
    for s in (-1, 1):
        C.blob_into(bm, 0.008, (s * (L / 2 - 0.008), 0, 0.004), 7 + s, squash=0.7, rough=0.2, subdiv=1)
    C.finish('pot_stones', bm, [m.get('stone', m.get('crag'))], coll, at, rot, z,
             lambda co, n, f: (0.42, 0.42, 0.44), smooth=False)
    bm = bmesh.new()
    for k in range(n):
        x = -L / 2 + 0.006 + 0.01 + k * 0.02
        h = rng.uniform(0.011, 0.017)
        prof = [(0.0035, 0.0), (0.0065, h * 0.35), (0.006, h * 0.75), (0.0035, h * 0.9), (0.0045, h)]
        for (r0, z0), (r1, z1) in zip(prof, prof[1:]):
            C.cone_into(bm, r0, r1, z1 - z0, 10, at=(x, 0, 0.0125 + z0), cap=False)
    C.finish('pots', bm, [m['terracotta']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.36, 0.2, 0.13), (0.55, 0.32, 0.21), max(0.0, n.z)), uv=20.0, smooth=True)


def trough(m, coll, at, rot, z_fn):
    """A plank water trough on two blocks, brimming."""
    z = z_fn(*at)
    bm = bmesh.new()
    L, W, H = 0.07, 0.022, 0.016
    C.box_into(bm, (L, W, 0.002), (0, 0, 0.005))
    for s in (-1, 1):
        C.box_into(bm, (L, 0.002, H), (0, s * W / 2, 0.004 + H / 2))
        C.box_into(bm, (0.002, W, H), (s * L / 2, 0, 0.004 + H / 2))
        C.box_into(bm, (0.008, W + 0.006, 0.006), (s * (L / 2 - 0.01), 0, 0.002))
    C.finish('trough', bm, [m['planks']], coll, at, rot, z, _wood, uv=12.0)
    bm = bmesh.new()
    C.box_into(bm, (L - 0.003, W - 0.003, 0.001), (0, 0, 0.004 + H - 0.003))
    C.finish('trough_water', bm, [m['puddle']], coll, at, rot, z, lambda co, n, f: (0.12, 0.14, 0.16))


def bench(m, coll, at, rot, z_fn):
    """A plank bench on two stumps."""
    z = z_fn(*at)
    bm = bmesh.new()
    C.box_into(bm, (0.06, 0.014, 0.003), (0, 0, 0.0195))
    for s in (-1, 1):
        C.cone_into(bm, 0.0055, 0.006, 0.018, 7, at=(s * 0.022, 0, 0))
    C.finish('bench', bm, [m['planks']], coll, at, rot, z, _wood, uv=10.0)


def camp(m, coll, at, rot, z_fn, rng):
    """A traveller's camp: a ring of stones round grey ash with a few embers, a tripod with a pot
    over it, a rolled blanket and a pack."""
    z = z_fn(*at)
    bm = bmesh.new()
    for k in range(9):
        a = k / 9 * 2 * math.pi
        C.blob_into(bm, 0.0045, (math.cos(a) * 0.017, math.sin(a) * 0.017, 0.002), k * 3.1, squash=0.6, rough=0.3, subdiv=1)
    C.finish('camp_stones', bm, [m.get('stone', m.get('crag'))], coll, at, rot, z,
             lambda co, n, f: (0.32, 0.31, 0.3), smooth=False)
    bm = bmesh.new()
    C.cone_into(bm, 0.013, 0.012, 0.002, 10, at=(0, 0, 0.0))
    C.finish('camp_ash', bm, [m.get('mud', m['planks'])], coll, at, rot, z, lambda co, n, f: (0.16, 0.15, 0.14))
    if 'glow' in m:                                            # embers
        bm = bmesh.new()
        for k in range(6):
            C.box_into(bm, (0.004, 0.0025, 0.002), (rng.uniform(-0.007, 0.007), rng.uniform(-0.007, 0.007), 0.002),
                       rot=Matrix.Rotation(rng.uniform(0, 3), 4, 'Z'))
        C.finish('camp_embers', bm, [m['glow']], coll, at, rot, z, lambda co, n, f: (1, 1, 1))
    bm = bmesh.new()                                           # the tripod and the pot
    for k in range(3):
        a = k / 3 * 2 * math.pi
        _stick_into(bm, Vector((math.cos(a) * 0.02, math.sin(a) * 0.02, 0)), Vector((0, 0, 0.05)), 0.0013, segs=4)
    _stick_into(bm, Vector((0, 0, 0.05)), Vector((0, 0, 0.022)), 0.0004, segs=3)
    C.finish('camp_tripod', bm, [m.get('wood', m['planks'])], coll, at, rot, z, lambda co, n, f: (0.34, 0.27, 0.2))
    bm = bmesh.new()
    C.blob_into(bm, 0.0065, (0, 0, 0.016), 2.0, squash=0.8, rough=0.02, subdiv=2)
    C.finish('camp_pot', bm, [m['iron']], coll, at, rot, z, lambda co, n, f: (1, 1, 1), smooth=True)
    # the bedroll and the pack, a little way off
    bm = bmesh.new()
    _stick_into(bm, Vector((0.032, -0.024, 0.006)), Vector((0.06, -0.008, 0.006)), 0.0058, segs=8)
    C.blob_into(bm, 0.009, (0.04, 0.026, 0.008), 5.0, squash=0.9, rough=0.15, subdiv=1)
    C.finish('camp_bedroll', bm, [m['cloth']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.32, 0.25, 0.2), (0.5, 0.4, 0.3), max(0.0, n.z)), smooth=True)


def banner(m, coll, at, rot, z, rng, height=0.11, colour=(0.42, 0.12, 0.1)):
    """A pole with a tattered, faded banner hanging from a crossbar at its top."""
    bm = bmesh.new()
    _stick_into(bm, Vector((0, 0, -0.01)), Vector((0, 0, height)), 0.0022)
    _stick_into(bm, Vector((-0.002, -0.014, height - 0.006)), Vector((-0.002, 0.014, height - 0.006)), 0.0013, segs=4)
    C.finish('banner_pole', bm, [m.get('wood', m['planks'])], coll, at, rot, z, lambda co, n, f: (0.32, 0.25, 0.18))
    # the cloth: a strip of quads, ragged at the bottom, rippling
    bm = bmesh.new()
    W, H, cols, rows = 0.026, 0.05, 6, 8
    verts = [[bm.verts.new((-0.004 + 0.0015 * math.sin(r * 0.9 + c * 1.3),
                            -W / 2 + W * c / cols,
                            height - 0.007 - H * r / rows * (1 if r < rows else 1 + 0.3 * rng.random())))
              for c in range(cols + 1)] for r in range(rows + 1)]
    for r in range(rows):
        for c in range(cols):
            if r == rows - 1 and rng.random() < 0.35:              # torn
                continue
            bm.faces.new((verts[r][c], verts[r][c + 1], verts[r + 1][c + 1], verts[r + 1][c]))
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    C.finish('banner', bm, [m['cloth']], coll, at, rot, z,
             lambda co, n, f: tuple(c * (0.8 + 0.4 * rng.random()) for c in colour), smooth=True)


def cairn(m, coll, at, rot, z_fn, rng):
    """A small heap of stacked stones: a waymark."""
    z = z_fn(*at)
    bm = bmesh.new()
    zz = 0.0
    for k, r in enumerate((0.011, 0.0095, 0.008, 0.0065, 0.005)):
        C.blob_into(bm, r, (rng.uniform(-0.002, 0.002), rng.uniform(-0.002, 0.002), zz + r * 0.55), k * 4.3,
                    squash=0.62, rough=0.25, subdiv=1)
        zz += r * 1.05
    C.finish('cairn', bm, [m.get('stone', m.get('crag'))], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.32, 0.32, 0.33), (0.55, 0.55, 0.55), max(0.0, n.z)), smooth=False)
