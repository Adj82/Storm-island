"""The Desert tile (no resource) for the real-time board, after design_refs/board/tile_desert.jpg:
wind-built dunes rippled by the wind, damp from the rain, cracked dry-mud pans holding
puddles, and the ruins of a stone town laid block by block: a tall corner with an arched
doorway over a half-buried paved floor, a back wall with a second arch, a broken double
arcade on the right and a tumbled rubble wall in front, fallen blocks and a toppled column
everywhere. A gnarled, hollow dead tree spreads its roots over the sand at the back right.
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import boulder, puddle

COURSE = 0.025                 # one course of masonry
WIND = Vector((1.0, -0.35)).normalized()
FLOOR = 0.004                  # the paved floor's ground level
PAVE = (Vector((-0.33, 0.14)), (0.22, 0.14), math.radians(6))      # centre, half extents, rotation
TREE = Vector((0.36, 0.34))

# name, start, end, courses, arches (where along 0..1, width, springing course),
# ruin profile: courses still standing along 0..1
WALLS = [
    ('left_front', (-0.64, -0.06), (-0.42, -0.10), 8, [(0.48, 0.08, 3)],
     [(0, 6), (0.2, 8), (0.8, 8), (1, 5)]),
    ('left_side', (-0.64, -0.06), (-0.60, 0.27), 6, [],
     [(0, 6), (0.3, 5), (0.6, 3), (1, 2)]),
    ('left_link', (-0.60, 0.27), (-0.40, 0.37), 3, [],
     [(0, 2), (0.5, 1), (1, 3)]),
    ('back', (-0.38, 0.38), (-0.06, 0.42), 7, [(0.52, 0.09, 3)],
     [(0, 4), (0.15, 7), (0.85, 7), (1, 5)]),
    ('back_return', (-0.06, 0.42), (0.10, 0.37), 5, [],
     [(0, 5), (0.3, 4), (0.65, 2), (1, 3)]),
    ('back_stub', (0.10, 0.37), (0.12, 0.27), 3, [],
     [(0, 3), (1, 1)]),
    ('rubble', (-0.40, -0.34), (-0.08, -0.40), 4, [],
     [(0, 3), (0.2, 2), (0.45, 4), (0.6, 1), (0.8, 3), (1, 2)]),
    ('arcade', (0.12, -0.30), (0.60, -0.12), 8, [(0.36, 0.10, 3), (0.71, 0.10, 3)],
     [(0, 2), (0.12, 5), (0.2, 8), (0.9, 8), (1, 6)]),
]

# cracked mud pans: centre, radii, rotation
PANS = [((0.16, -0.58), (0.22, 0.12), math.radians(8)),
        ((0.62, 0.06), (0.12, 0.17), 0.0),
        ((0.30, 0.28), (0.16, 0.12), math.radians(-20))]

SAND_LO, SAND_HI = (0.78, 0.52, 0.27), (0.98, 0.70, 0.40)
STONE_LO, STONE_HI = (0.21, 0.195, 0.18), (0.42, 0.39, 0.35)
SAND_STAIN = (0.62, 0.52, 0.38)


def mats():
    return {
        'sand': C.material('sand', 'damp_beach_sand', rough=0.82, normal=0.35, gain=0.55),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'mud': C.material('cracked_mud', 'mud_cracked_dry_03', rough=0.7, normal=0.5, gain=0.5, grey=True),
        'crag': C.material('crag', 'rock_face', rough=0.45, normal=0.7, gain=0.55, grey=True),
        'pave': C.material('pave', 'rock_face', rough=0.28, normal=0.4, gain=0.55, grey=True),
        'wood': C.material('deadwood', 'bark_brown_02', rough=0.65, normal=1.0, gain=0.45, grey=True),
        'pottery': C.material('brick', 'red_mud_stones', rough=0.7, normal=0.4, gain=0.7, grey=True),
        'plants': C.material('plants', rough=0.6),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
        'glow': C.material('ember_glow', colour=(1.0, 0.40, 0.10), rough=0.6, vcol=False,
                           emission=(1.0, 0.38, 0.08), strength=7.0),
    }


# ---- Masonry -----------------------------------------------------------------------------------

class Mason:
    """Bevelled stone blocks gathered as plain lists, then built into one mesh at the end
    (one bmesh per block keeps it fast however many blocks there are)."""

    def __init__(self):
        self.verts, self.faces, self.block_of, self.base = [], [], [], []

    def block(self, rng, size, matrix, base_z, wedge=None, bevel=0.0036):
        """A block of [size] (x along, y across, z up) moved by [matrix]. wedge = radius:
        taper it into an arch stone (local +z points at the arch's centre)."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((*size, 1)))
        if wedge:
            for v in bm.verts:
                v.co.x *= 1 - v.co.z / wedge
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bevel, min(size) * 0.3), offset_type='OFFSET',
                        segments=1, profile=0.5, affect='EDGES', clamp_overlap=True)
        for v in bm.verts:
            v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.0009
        bm.transform(matrix)
        first = len(self.verts)
        self.verts += [v.co.copy() for v in bm.verts]
        bm.verts.index_update()
        bid = len(self.base)
        for f in bm.faces:
            self.faces.append(tuple(first + v.index for v in f.verts))
            self.block_of.append(bid)
        self.base.append(base_z)
        bm.free()

    def build(self, name, mats_, coll, colour, uv=6.0, seed=0):
        bm = bmesh.new()
        vs = [bm.verts.new(co) for co in self.verts]
        for f in self.faces:
            bm.faces.new([vs[i] for i in f])
        bm.faces.index_update()
        C.box_uv(bm, uv)
        bm.normal_update()
        tones = [C.rng_for(seed * 1000 + b).random() for b in range(len(self.base))]
        C.paint(bm, lambda co, n, f: colour(co, n, tones[self.block_of[f.index]], self.base[self.block_of[f.index]]))
        return C.mesh_object(name, bm, mats_, coll, smooth=False)


def stone_col(co, n, tone, base):
    c = C.lerp(STONE_LO, STONE_HI, 0.25 + 0.45 * tone + 0.3 * max(0.0, n.z))
    c = tuple(x * (0.9 + 0.2 * noise.noise(co * 45)) for x in c)
    return C.lerp(c, SAND_STAIN, 0.7 * (1 - C.smoothstep(0.0, 0.045, co.z - base)))


def _cut(spans, lo, hi):
    """Remove [lo, hi] from a list of (a, b) spans."""
    out = []
    for a, b in spans:
        if hi <= a or lo >= b:
            out.append((a, b))
            continue
        if lo > a:
            out.append((a, lo))
        if hi < b:
            out.append((hi, b))
    return out


def wall(mason, rng, a, b, z0, courses, arches, profile, thick=0.034):
    """A ruined wall laid course by course in running bond from [a] to [b], standing on z0,
    with round arches (voussoirs and keystone) and its top broken down to [profile]."""
    a, b = Vector(a), Vector(b)
    d = b - a
    L = d.length
    ang = math.atan2(d.y, d.x)
    R = Matrix.Rotation(ang, 4, 'Z')
    vh = 0.026                                                   # the arch stones' depth

    def kept(u):
        f = u / L
        for (f0, k0), (f1, k1) in zip(profile, profile[1:]):
            if f0 <= f <= f1:
                return k0 + (k1 - k0) * (f - f0) / max(1e-6, f1 - f0)
        return profile[-1][1]

    def place(u, v, z, size, extra=Matrix.Identity(4), wedge=None, top=False):
        jr = rng.uniform(-0.03, 0.03) + (rng.uniform(-0.12, 0.12) if top else 0)
        dv = rng.uniform(-0.0015, 0.0015) + (rng.uniform(-0.004, 0.004) if top else 0)
        p = a + d.normalized() * u
        nrm = Vector((-d.y, d.x)).normalized()
        p += nrm * dv
        tilt = Matrix.Rotation(rng.uniform(-0.08, 0.08), 4, 'X') if top else Matrix.Identity(4)
        mason.block(rng, size, Matrix.Translation((p.x, p.y, z)) @ R @ Matrix.Rotation(jr, 4, 'Z') @ tilt @ extra,
                    z0, wedge=wedge)

    # the masonry, course by course, skipping the arch openings
    for c in range(courses):
        zb, zt = z0 + c * COURSE, z0 + (c + 1) * COURSE
        spans = [(0.0, L)]
        for f, w, spring in arches:
            u0, ri = f * L, w / 2
            zs = z0 + spring * COURSE
            Ro = ri + vh
            if zb < zs - 0.001:
                spans = _cut(spans, u0 - ri, u0 + ri)
            elif zb < zs + Ro:
                half = math.sqrt(max(0.0, Ro * Ro - max(0.0, zb - zs) ** 2))
                spans = _cut(spans, u0 - half, u0 + half)
        for s0, s1 in spans:
            u = s0 - (0.024 if c % 2 else 0.0)
            while u < s1 - 0.001:
                ln = rng.uniform(0.038, 0.064)
                lo, hi = max(u, s0), min(u + ln, s1)
                u += ln
                if hi - lo < 0.008:
                    continue
                mid = (lo + hi) / 2
                k = kept(mid) + rng.uniform(-0.6, 0.6)
                if c >= k:
                    continue
                if 2 <= c < k - 2 and rng.random() < 0.03:
                    continue                                    # a stone fallen out of the face
                place(mid, 0, (zb + zt) / 2, (hi - lo, thick + rng.uniform(-0.004, 0.007), COURSE),
                      top=c >= k - 1)

    # the arches: wedge-shaped voussoirs round a half circle, a proud keystone
    for f, w, spring in arches:
        u0, ri = f * L, w / 2
        zs = z0 + spring * COURSE
        rho = ri + vh / 2
        n = max(7, round(math.pi * rho / 0.026)) | 1
        for k in range(n):
            th = math.pi * (k + 0.5) / n
            u, z = u0 + math.cos(th) * rho, zs + math.sin(th) * rho
            if (z - z0) / COURSE > kept(u) + 0.5:
                continue
            key = k == n // 2
            size = (math.pi * rho / n - 0.0006, thick + (0.006 if key else 0.002), vh * (1.18 if key else 1.0))
            place(u, 0, z + (0.002 if key else 0), size, Matrix.Rotation(-(th + math.pi / 2), 4, 'Y'), wedge=rho)


# ---- Tubes (the dead tree, the column, the urns) ---------------------------------------------

def tube_into(bm, pts, radii, sides, shape=None, uv=8.0, cap=(False, False)):
    """A tube through [pts]: a ring of [sides] verts per point (parallel-transported frames,
    so it doesn't twist), UVs unrolled around it. shape(i, k, a) scales a ring vertex's radius.
    Returns the rings."""
    uvl = bm.loops.layers.uv.verify()
    t0 = (pts[1] - pts[0]).normalized()
    nrm = t0.cross(Vector((0, 0, 1)) if abs(t0.z) < 0.9 else Vector((1, 0, 0))).normalized()
    rings, lengths, run = [], [], 0.0
    for i, p in enumerate(pts):
        if i == 0:
            tan = t0
        elif i == len(pts) - 1:
            tan = (pts[i] - pts[i - 1]).normalized()
        else:
            tan = (pts[i + 1] - pts[i - 1]).normalized()
        nrm = (nrm - tan * nrm.dot(tan)).normalized()
        bi = tan.cross(nrm)
        if i:
            run += (p - pts[i - 1]).length
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            r = radii[i] * (shape(i, k, a) if shape else 1.0)
            ring.append(bm.verts.new(p + (nrm * math.cos(a) + bi * math.sin(a)) * r))
        rings.append(ring)
        lengths.append(run)
    for i in range(len(rings) - 1):
        ra, rb = rings[i], rings[i + 1]
        circ = math.pi * (radii[i] + radii[i + 1]) * uv
        for k in range(sides):
            k2 = (k + 1) % sides
            f = bm.faces.new((ra[k], ra[k2], rb[k2], rb[k]))
            u1, u2 = k / sides * circ, (k + 1) / sides * circ
            for lp, (u, v) in zip(f.loops, ((u1, lengths[i]), (u2, lengths[i]), (u2, lengths[i + 1]),
                                            (u1, lengths[i + 1]))):
                lp[uvl].uv = (u, v * uv)
    if cap[0]:
        bm.faces.new(list(reversed(rings[0])))
    if cap[1]:
        bm.faces.new(rings[-1])
    return rings


def dead_tree(m, coll, at, z, rng, ground):
    """A gnarled dead tree: a fluted trunk broken off and hollow at the top, a dark hole in its
    front, four crooked limbs forking into bare twigs, and long roots crawling over the sand."""
    bm = bmesh.new()
    dark = set()
    base = Vector((at.x, at.y, z))

    # the trunk
    segs, top = 24, 0.27
    pts, radii = [], []
    for i in range(segs + 1):
        t = i / segs
        zz = -0.03 + (top + 0.03) * t
        pts.append(base + Vector((0.014 * math.sin(t * 3.0), 0.009 * math.sin(t * 2.2 + 1.0), zz)))
        radii.append(0.024 + 0.010 * (1 - t) + 0.04 * math.exp(-(zz + 0.03) / 0.035))

    def flutes(i, k, a):
        return 1 + 0.17 * math.sin(5 * a + i * 0.32) + 0.08 * noise.noise(Vector((a * 2, i * 0.4, 3.3)))

    rings = tube_into(bm, pts, radii, 16, flutes, cap=(True, False))
    for v in rings[-1]:                                         # splintered, broken-off top
        v.co.z += rng.uniform(0.0, 0.035) if rng.random() < 0.5 else rng.uniform(0, 0.008)
    for i, ring in enumerate(rings):                            # the hollow in its front
        axis = pts[i]
        for v in ring:
            off = v.co - axis
            a = math.atan2(off.y, off.x)
            da = (a - math.radians(-80) + math.pi) % (2 * math.pi) - math.pi
            dz = v.co.z - (base.z + 0.13)
            if (da / 0.6) ** 2 + (dz / 0.04) ** 2 < 1.0:
                v.co = axis + Vector((off.x, off.y, 0)) * 0.45 + Vector((0, 0, off.z))
                dark.add(v)
    inner = [pts[-1] + Vector((0, 0, -0.07)), pts[-1] + Vector((0, 0, 0.004))]
    for ring in tube_into(bm, inner, [radii[-1] * 0.72] * 2, 12, cap=(True, False)):
        dark.update(ring)

    # limbs, branches, twigs
    def grow(level, p, d, length, r0):
        nseg, sides = (7, 5, 3)[level], (8, 6, 4)[level]
        pts_, dd = [p], d.normalized()
        for s in range(nseg):
            dd = (dd + Vector((rng.gauss(0, 0.28), rng.gauss(0, 0.28), rng.gauss(0, 0.2) + 0.10))).normalized()
            p = p + dd * (length / nseg)
            pts_.append(p)
        rad = [max(0.0007, r0 * (1 - 0.88 * (i / nseg))) for i in range(nseg + 1)]
        tube_into(bm, pts_, rad, sides, lambda i, k, a: 1 + 0.12 * math.sin(3 * a + i), uv=12.0)
        if level < 2:
            for _ in range(rng.randint(2, 3) if level == 0 else rng.randint(1, 2)):
                i = rng.randint(int(nseg * 0.4), nseg - 1)
                along = (pts_[i + 1] - pts_[i]).normalized()
                side = along.cross(Vector((0, 0, 1)))
                side = side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))
                cd = along + side * rng.choice((-1, 1)) * rng.uniform(0.6, 1.1) + Vector((0, 0, rng.uniform(-0.1, 0.4)))
                grow(level + 1, pts_[i], cd, length * rng.uniform(0.45, 0.65), rad[i] * 0.75)

    a0 = rng.uniform(0, 2 * math.pi)
    for j in range(5):
        a = a0 + j * 2 * math.pi / 5 + rng.uniform(-0.35, 0.35)
        el = rng.uniform(0.5, 1.0)
        i = rng.randint(int(segs * 0.62), int(segs * 0.9))
        d = Vector((math.cos(a) * math.cos(el), math.sin(a) * math.cos(el), math.sin(el)))
        grow(0, pts[i], d, rng.uniform(0.13, 0.19), radii[i] * 0.55)

    # roots crawling over the sand and diving into it
    def root(a, start, length, r0, nseg=9, child=True):
        rp, rr = [], []
        for s in range(nseg + 1):
            t = s / nseg
            aa = a + 0.35 * math.sin(t * 5 + a * 3)
            dist = start + length * t
            x, y = at.x + math.cos(aa) * dist, at.y + math.sin(aa) * dist
            r = r0 * (1 - t) ** 0.9 + 0.0015
            zz = ground(x, y) + r * 0.35 + 0.03 * (1 - t) ** 3 * (start < 0.03) - 0.022 * C.smoothstep(0.7, 1.0, t)
            rp.append(Vector((x, y, zz)))
            rr.append(r)
        tube_into(bm, rp, rr, 7, lambda i, k, a: 1 + 0.15 * math.sin(2 * a + i), uv=12.0)
        if child and rng.random() < 0.6:
            s = rng.randint(3, 5)
            off = rp[s] - Vector((at.x, at.y, 0))
            root(math.atan2(off.y, off.x) + rng.choice((-1, 1)) * 0.5, Vector((off.x, off.y)).length,
                 length * 0.5, rr[s] * 0.7, nseg=5, child=False)

    for j in range(9):
        root(a0 + j * 2 * math.pi / 9 + rng.uniform(-0.25, 0.25), 0.012, rng.uniform(0.14, 0.24),
             rng.uniform(0.013, 0.019))

    bm.normal_update()

    def col(co, n, f):
        if all(v in dark for v in f.verts):
            return (0.02, 0.017, 0.014)
        c = C.lerp((0.42, 0.38, 0.33), (0.82, 0.76, 0.67),
                   C.smoothstep(-1, 1, 0.4 * n.z + 0.6 * noise.noise(co * 40)))
        return C.lerp(c, SAND_STAIN, 0.6 * (1 - C.smoothstep(0.0, 0.03, co.z - z)))

    C.paint(bm, col)
    return C.mesh_object('dead_tree', bm, [m['wood']], coll, smooth=True)


def dry_tuft(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    for j in range(9):
        a = j * 2 * math.pi / 9 + rng.uniform(-0.3, 0.3)
        h = rng.uniform(0.025, 0.045)
        lean = rng.uniform(0.35, 0.8)
        d = Vector((math.cos(a), math.sin(a), 0))
        side = Vector((-d.y, d.x, 0)) * 0.0035
        base = d * 0.005
        tip = base + d * h * math.sin(lean) + Vector((0, 0, h * math.cos(lean)))
        bm.faces.new((bm.verts.new(base - side), bm.verts.new(base + side), bm.verts.new(tip)))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.10, 0.08, 0.04), (0.42, 0.34, 0.18), min(1.0, co.z / 0.035)))
    return C.mesh_object(name, bm, [m['plants']], coll)


# ---- The tile -----------------------------------------------------------------------------------

def build(coll, seed=5):
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('desert')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_desert', hidden=True)
    segs = [(Vector(a), Vector(b)) for _, a, b, *_ in WALLS]

    def wall_near(x, y):
        """(distance to the nearest wall, whether (x, y) is on its windward side)."""
        best = (9.0, False)
        for a, b in segs:
            d = C.seg_dist((x, y), a, b)
            if d < best[0]:
                e = b - a
                nrm = Vector((-e.y, e.x)).normalized()
                side = (Vector((x, y)) - a).dot(nrm)
                best = (d, (side * nrm.dot(WIND)) < 0)
        return best

    def pave_w(x, y):
        (c, (hx, hy), r) = PAVE
        dx, dy = x - c.x, y - c.y
        cs, sn = math.cos(-r), math.sin(-r)
        lx, ly = dx * cs - dy * sn, dx * sn + dy * cs
        edge = min(hx - abs(lx), hy - abs(ly))
        patch = C.smoothstep(0.05, 0.3, C.fbm(x, y, 4.0, 2, seed + 9))      # sand blown over it
        return C.smoothstep(-0.01, 0.05, edge) * (1 - patch)

    def pan_t(x, y):
        best = 9.0
        for (cx, cy), (rx, ry), rot in PANS:
            dx, dy = x - cx, y - cy
            cs, sn = math.cos(-rot), math.sin(-rot)
            lx, ly = dx * cs - dy * sn, dx * sn + dy * cs
            best = min(best, math.hypot(lx / rx, ly / ry) * (1 + 0.3 * C.fbm(x, y, 3.5, 3, seed + 3)))
        return best

    def dune(x, y):
        s = x * WIND.x + y * WIND.y + 0.07 * C.fbm(x, y, 1.8, 2, seed + 5)
        ph = (s / 0.21) % 1.0
        prof = C.smoothstep(0.0, 0.64, ph) if ph < 0.64 else 1 - C.smoothstep(0.64, 1.0, ph)   # long back, steeper slip face
        amp = 0.046 * (0.35 + 0.65 * C.smoothstep(-0.2, 0.3, C.fbm(x, y, 1.4, 2, seed + 7)))
        s2 = x * WIND.x + y * WIND.y + 0.012 * C.fbm(x, y, 6.0, 2, seed + 8)
        ripple = 0.0014 * math.sin(2 * math.pi * s2 / 0.07)
        return amp * prof + ripple * (0.4 + amp / 0.046)

    def h(x, y, drift=True):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        wd, windward = wall_near(x, y)
        pw = C.smoothstep(1.15, 0.9, pan_t(x, y))
        fw = pave_w(x, y)
        clear = C.smoothstep(0.03, 0.12, wd) * (1 - pw) * (1 - fw)
        sand = 0.007 + 0.006 * C.fbm(x, y, 2.5, 3, seed) + dune(x, y) * clear
        if drift:                                               # sand banked against the walls
            sand += (0.016 if windward else 0.008) * math.exp(-(wd / (0.05 if windward else 0.035)) ** 2)
        sand = C.lerp((sand,), (0.002,), pw)[0]
        return C.lerp((sand,), (FLOOR,), fw)[0] * rim

    def classify(x, y):
        return 2 if pan_t(x, y) < 1.0 else None

    puddles = [(0.10, -0.56, 0.035), (0.24, -0.61, 0.02), (0.60, 0.12, 0.025), (0.27, 0.22, 0.02),
               (-0.02, -0.08, 0.025), (-0.26, 0.10, 0.03), (0.46, -0.36, 0.02)]

    def ground_col(co, n):
        x, y = co.x, co.y
        wet = max([1 - C.smoothstep(r, r * 1.8, math.hypot(x - px, y - py)) for px, py, r in puddles])
        if classify(x, y) == 2:
            c = C.lerp((0.66, 0.38, 0.17), (0.82, 0.52, 0.27), 0.5 + 0.5 * C.fbm(x, y, 3.0, 2, seed + 1))
        else:
            c = C.lerp(SAND_LO, SAND_HI, 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 2))
            c = C.lerp(c, tuple(v * 0.82 for v in c), 1 - C.smoothstep(0.80, 0.98, n.z))   # shaded slip faces
            c = C.lerp(c, tuple(min(1.0, v * 1.15) for v in c), C.smoothstep(0.035, 0.06, co.z))   # pale crests
            c = C.lerp(c, tuple(v * 0.6 for v in c), 0.7 * pave_w(x, y))                    # grime between pavers
        return C.lerp(c, tuple(v * 0.55 for v in c), wet)

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        stain = C.smoothstep(-0.10, -0.01, co.z) * 0.5
        rock_c = (0.40 + 0.25 * wet, 0.42 + 0.26 * wet, 0.48 + 0.28 * wet)
        return C.lerp(rock_c, (0.66, 0.56, 0.42), stain)

    C.plinth('desert_ground', h, [m['sand'], m['cliff'], m['mud']], coll, classify=classify,
             colour_top=ground_col, colour_side=cliff_col, seed=seed, cuts=64, top_uv=1.8)

    # the ruined walls
    mason = Mason()
    for name, a, b, courses, arches, profile in WALLS:
        a, b = Vector(a), Vector(b)
        z0 = min(h(*(a.lerp(b, t / 8)), drift=False) for t in range(9)) - 0.008
        wall(mason, rng, a, b, z0, courses, arches, profile)
    mason.build('ruins', [m['crag']], coll, stone_col, seed=seed)

    # the paved floor, sand drifting over it, a few slabs lifted or gone
    paver = Mason()
    (c, (hx, hy), r) = PAVE
    R = Matrix.Rotation(r, 3, 'Z')
    sx, sy = 0.048, 0.038
    for i in range(int(2 * hx / sx)):
        for j in range(int(2 * hy / sy)):
            lx = -hx + (i + 0.5) * sx + (0.5 * sx if j % 2 else 0) * 0.5
            ly = -hy + (j + 0.5) * sy
            p = c + (R @ Vector((lx, ly, 0))).to_2d()
            if rng.random() < 0.12 or abs(lx) > hx - 0.01:
                continue
            if h(p.x, p.y) > FLOOR + 0.007 or min(C.seg_dist(p, s0, s1) for s0, s1 in segs) < 0.03:
                continue                                        # under the sand, or under a wall
            tilt = (Matrix.Rotation(rng.uniform(-0.25, 0.25), 4, 'X') @ Matrix.Rotation(rng.uniform(-0.2, 0.2), 4, 'Y')
                    if rng.random() < 0.15 else Matrix.Identity(4))
            paver.block(rng, (sx - 0.0025, sy - 0.0025, 0.01),
                        Matrix.Translation((p.x, p.y, FLOOR + 0.002)) @ Matrix.Rotation(r + rng.uniform(-0.05, 0.05), 4, 'Z')
                        @ tilt, FLOOR - 0.05, bevel=0.002)
    paver.build('paving', [m['pave']], coll,
                lambda co, n, tone, base: C.lerp((0.26, 0.25, 0.24), (0.48, 0.46, 0.44), 0.3 + 0.6 * tone),
                seed=seed + 1)

    # fallen blocks round every wall, a toppled column
    rubble = Mason()
    for (a, b), (name, _, _, courses, _, profile) in zip(segs, WALLS):
        lost = sum(courses - k for _, k in profile) / len(profile)
        for _ in range(int(3 + lost * 2.2)):
            u = rng.random()
            e = b - a
            nrm = Vector((-e.y, e.x)).normalized()
            p = a + e * u + nrm * rng.choice((-1, 1)) * rng.uniform(0.035, 0.12)
            if min(C.seg_dist(p, s0, s1) for s0, s1 in segs) < 0.03 or C.hexdist(p.x, p.y) > 0.88:
                continue
            size = (rng.uniform(0.03, 0.05), rng.uniform(0.026, 0.032), COURSE)
            tilt = Matrix.Rotation(rng.uniform(-0.45, 0.45), 4, 'X') if rng.random() < 0.45 else Matrix.Identity(4)
            rubble.block(rng, size, Matrix.Translation((p.x, p.y, h(p.x, p.y) + COURSE / 2 - 0.006))
                         @ Matrix.Rotation(rng.uniform(0, math.pi), 4, 'Z') @ tilt, h(p.x, p.y) - 0.01)
    rubble.build('fallen_blocks', [m['crag']], coll, stone_col, seed=seed + 2)

    bm = bmesh.new()                                            # three column drums and the capital
    col_at, col_rot = Vector((-0.02, 0.08)), math.radians(35)
    dirv = Vector((math.cos(col_rot), math.sin(col_rot), 0))
    for k, (off, ln) in enumerate(((0.0, 0.045), (0.050, 0.042), (0.097, 0.04))):
        p0 = Vector((col_at.x, col_at.y, 0)) + dirv * off
        p0.z = h(p0.x, p0.y) + 0.016
        sag = Matrix.Rotation(rng.uniform(-0.08, 0.08), 3, 'Z')
        tube_into(bm, [p0, p0 + sag @ dirv * ln], [0.02, 0.019], 14,
                  lambda i, kk, a: 1 + 0.06 * (kk % 2), uv=8.0, cap=(True, True))
    end = Vector((col_at.x, col_at.y, 0)) + dirv * 0.16
    C.box_into(bm, (0.05, 0.05, 0.022), (end.x, end.y, h(end.x, end.y) + 0.008), 0,
               Matrix.Rotation(col_rot + 0.3, 4, 'Z') @ Matrix.Rotation(0.25, 4, 'X'))
    C.box_uv(bm, 8.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: stone_col(co, n, 0.6, h(col_at.x, col_at.y) - 0.01))
    C.mesh_object('column', bm, [m['crag']], coll, smooth=False)

    # two clay urns: one standing half-buried, one on its side and broken
    prof = [(0.011, 0.0), (0.017, 0.01), (0.019, 0.02), (0.015, 0.031), (0.008, 0.038), (0.0095, 0.044)]
    for k, ((x, y), lie) in enumerate((((-0.50, 0.30), False), ((0.04, -0.24), True))):
        bm = bmesh.new()
        tube_into(bm, [Vector((0, 0, zz)) for _, zz in prof], [max(0.002, r) for r, _ in prof], 12,
                  uv=10.0, cap=(True, False))
        if lie:
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z > 0.03 and v.co.x < -0.004], context='VERTS')
            bm.transform(Matrix.Translation((0, 0, 0.015)) @ Matrix.Rotation(math.pi / 2, 4, 'Y'))
        z = h(x, y) - (0.012 if not lie else 0.004)
        C.finish(f'urn_{k}', bm, [m['pottery']], coll, (x, y), rng.uniform(0, 6.28), z,
                 lambda co, n, f: C.lerp((0.42, 0.22, 0.14), (0.75, 0.42, 0.26), 0.4 + 0.6 * max(0.0, n.z)),
                 uv=10.0, smooth=True)

    # an old iron brazier on the paving, its embers still glowing
    import bpy
    bx, by = -0.40, 0.19
    bz = FLOOR + 0.012
    bm = bmesh.new()
    for k in range(3):
        a = k * 2 * math.pi / 3
        C.box_into(bm, (0.003, 0.003, 0.05), (bx + math.cos(a) * 0.011, by + math.sin(a) * 0.011, bz + 0.022), 0,
                   Matrix.Rotation(a, 4, 'Z') @ Matrix.Rotation(-0.35, 4, 'Y'))
    bowl = C.cone_into(bm, 0.010, 0.019, 0.012, 12, at=(bx, by, bz + 0.042))
    bmesh.ops.delete(bm, geom=[f for f in bowl if f.normal.z > 0.9 and f.calc_center_median().z > bz + 0.05],
                     context='FACES_ONLY')
    for k in range(7):
        a, r = rng.uniform(0, 6.28), rng.uniform(0, 0.011)
        for f in C.blob_into(bm, 0.0045, (bx + math.cos(a) * r, by + math.sin(a) * r, bz + 0.051), k, rough=0.3, subdiv=1):
            f.material_index = 1
    bm.normal_update()
    C.mesh_object('brazier', bm, [m['iron'], m['glow']], coll, smooth=False)
    light = bpy.data.lights.new('brazier_light', 'POINT')
    light.energy = 0.55
    light.color = (1.0, 0.48, 0.18)
    light.shadow_soft_size = 0.02
    lo = bpy.data.objects.new('brazier_light', light)
    lo.location = (bx, by, bz + 0.075)
    coll.objects.link(lo)

    # the dead tree
    dead_tree(m, coll, TREE, h(*TREE) - 0.004, rng, h)

    # pebbles and chips of stone, puddles, dry grass
    bould = [boulder(f'dboulder_{i}', seed + 20 + i, m, protos) for i in range(2)]
    for i, (x, y, s) in enumerate(((-0.66, -0.36, 0.8), (0.62, -0.42, 0.7), (-0.10, 0.62, 0.9), (0.70, 0.30, 0.6))):
        C.place(bould[i % 2], coll, (x, y, h(x, y) - 0.012), rng.uniform(0, 6.28), s)

    def near_ruin(x, y, r):
        return C.hexdist(x, y) < 0.92 and min(C.seg_dist((x, y), a, b) for a, b in segs) < 0.16

    peb = [(bould[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.12, 0.28))
           for i, (x, y, r) in enumerate(C.scatter_points(rng, 45, lambda g: 0.012, near_ruin))]
    C.merge('pebbles', peb, coll)
    for x, y, r in puddles:                                     # on the paving: a sheet over the slabs
        puddle(m, coll, x, y, r, FLOOR + 0.0088 if pave_w(x, y) > 0.5 else h(x, y), seed)

    def tuft_ok(x, y, r):
        hd = C.hexdist(x, y)
        return hd < 0.93 and (hd > 0.78 or near_ruin(x, y, r)) and pan_t(x, y) > 1.1 and pave_w(x, y) < 0.2

    tufts = [dry_tuft(f'dtuft_{i}', seed + i, m, protos) for i in range(2)]
    pts = C.scatter_points(rng, 36, lambda g: 0.025, tuft_ok)
    C.merge('dry_grass', [(tufts[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.8, 1.3))
                          for i, (x, y, r) in enumerate(pts)], coll)
    lived_tiles.add('desert', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
