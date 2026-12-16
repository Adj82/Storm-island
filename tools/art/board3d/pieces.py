"""The players' pieces for the real-time 3D board (see PIECES_PLAN.md): Passage (+ its junction
shaft head), Inn, Home Inn, Guildhall and the Totem.

Same family as the tiles (common.py): plain Principled materials with photo textures times the
vertex colour 'Col', chunky shapes, few materials, low triangle counts (a board holds dozens).
The owner's colour is ONE material named 'player' (crimson here), recoloured per player in
three.js. Each piece is one object at the origin, its ground at z = 0:
- Passage runs along x (one tile edge: corners at x = +-0.5), doors at both ends;
- buildings face -y (their front), the Totem's face looks -y too.
Lights are emissive only (lantern_glow / window_glow, like the tiles): no real lights.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

import common as C

MOSS = (0.34, 0.44, 0.22)
CRIMSON = (0.42, 0.035, 0.045)        # linear; three.js swaps it for the owner's colour


def mats():
    return {
        'stone': C.material('piece_stone', 'mossy_stone_wall', rough=0.5, normal=1.0),
        'blocks': C.material('piece_blocks', 'medieval_blocks_02', rough=0.5, normal=0.9),
        'slate': C.material('shingles', 'roof_slates_02', rough=0.35, normal=0.9),
        # building roofs in the owner's colour: the slates lifted and greyed, tinted per player in three.js
        'roof': C.material('owner_roof', 'roof_slates_02', rough=0.4, normal=0.9, gain=0.5, grey=True),
        'timber': C.material('piece_timber', 'medieval_wood', rough=0.45, normal=0.8),
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'turf': C.material('piece_turf', 'aerial_grass_rock', rough=0.7, normal=0.6),
        'player': C.material('player', colour=CRIMSON, rough=0.45, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'window': C.material('window_glow', colour=(1.0, 0.6, 0.28), rough=0.3, vcol=False,
                             emission=(1.0, 0.5, 0.18), strength=6.0),
        'inside': C.material('passage_glow', colour=(0.004, 0.003, 0.002), rough=0.95, vcol=False,
                             emission=(1.0, 0.45, 0.15), strength=0.035),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'rope': C.material('rope', colour=(0.30, 0.24, 0.16), rough=0.8, vcol=False),
        'gilt': C.material('gilt', colour=(0.75, 0.52, 0.16), rough=0.3, metallic=0.9, vcol=False),
        # the Home Inn's mark: a gilded ridge and finials, faintly lit so it reads at night from above
        'home_gilt': C.material('home_gilt', colour=(0.95, 0.68, 0.22), rough=0.3, metallic=0.6, vcol=False,
                                emission=(1.0, 0.7, 0.28), strength=0.9),
        'copper': C.material('verdigris', colour=(0.16, 0.36, 0.30), rough=0.4, metallic=0.5, vcol=False),
        'driftwood': C.material('driftwood', 'medieval_wood', rough=0.6, normal=1.0, gain=0.62, grey=True),
        'wetrock': C.material('wet_rock', 'dark_rock', rough=0.18, normal=0.8),
        'cloth': C.material('sailcloth', colour=(0.035, 0.035, 0.032), rough=0.85, vcol=False),
        'bone': C.material('bone', colour=(0.62, 0.60, 0.52), rough=0.6, vcol=False),
        'totem': C.material('totem_glow', colour=(0.05, 0.5, 0.42), rough=0.5, vcol=False,
                            emission=(0.15, 0.95, 0.78), strength=4.0),
    }


# ---- small shared parts -----------------------------------------------------------------------

class Parts:
    """One bmesh for a whole piece; every part names its material by key."""

    def __init__(self, m):
        self.m, self.keys, self.bm = m, [], bmesh.new()

    def mi(self, key):
        if key not in self.keys:
            self.keys.append(key)
        return self.keys.index(key)

    def box(self, key, size, at, rot=None):
        return C.box_into(self.bm, size, at, self.mi(key), rot)

    def cyl(self, key, r1, r2, depth, segs, at=(0, 0, 0), rot=None, cap=True):
        fs = C.cone_into(self.bm, r1, r2, depth, segs, at, rot, cap)
        for f in fs:
            f.material_index = self.mi(key)
        return fs

    def faces_of(self, key):
        i = self.keys.index(key) if key in self.keys else -1
        return [f for f in self.bm.faces if f.material_index == i]

    def finish(self, name, coll, colour, uv=14.0, keep_uv=(), smooth=False):
        """UVs by box projection (except materials in keep_uv), vertex colours, the object."""
        keep = {self.keys.index(k) for k in keep_uv if k in self.keys}
        C.box_uv(self.bm, uv, [f for f in self.bm.faces if f.material_index not in keep])
        self.bm.normal_update()
        C.paint(self.bm, lambda co, n, f: colour(self.keys[f.material_index].split('@')[0], co, n, f))
        return C.mesh_object(name, self.bm, [self.m[k.split('@')[0]] for k in self.keys], coll, smooth=smooth)


def orient(f, want):
    """Turn face [f] to face [want] (hand-built faces don't know which way is out)."""
    f.normal_update()
    if f.normal.dot(want) < 0:
        f.normal_flip()


def stone_col(co, n, base=(0.55, 0.53, 0.50), hi=(0.80, 0.78, 0.74), moss_to=0.025, f=40):
    c = C.lerp(base, hi, 0.5 + 0.5 * noise.noise(co * f))
    return C.lerp(c, MOSS, 0.55 * C.smoothstep(moss_to, 0.0, co.z))


def wood_col(co, n, lo=(0.20, 0.16, 0.12), hi=(0.36, 0.29, 0.22)):
    return C.lerp(lo, hi, max(0.0, n.z) * 0.6 + 0.4 * (0.5 + 0.5 * noise.noise(co * 60)))


def lantern_into(P, at, bracket=None):
    """A small iron lantern (glowing box, cap, finial) at [at]; [bracket]: wall direction (x, y)
    for an iron arm back to the wall."""
    at = Vector(at)
    P.box('lantern', (0.0058, 0.0058, 0.0085), at)
    P.box('iron', (0.0078, 0.0078, 0.0022), at + Vector((0, 0, 0.0053)))
    P.cyl('iron', 0.0022, 0.0, 0.0035, 4, at + Vector((0, 0, 0.0064)))
    P.box('iron', (0.007, 0.007, 0.0016), at - Vector((0, 0, 0.0048)))
    if bracket is not None:
        d = Vector((*bracket, 0)).normalized()
        P.box('iron', (0.0016 + abs(d.x) * 0.012, 0.0016 + abs(d.y) * 0.012, 0.0016),
              at + d * 0.006 + Vector((0, 0, 0.0095)))


def marker(coll, name, at, parent):
    """An empty the viewer finds by name (where smoke rises, say), carried by [parent]."""
    e = bpy.data.objects.new(name, None)
    coll.objects.link(e)
    e.location = at
    e.parent = parent
    return e


def puddle_into(P, x, y, r, seed=0.0):
    ring = []
    for k in range(12):
        a = k / 12 * 2 * math.pi
        rr = r * (1 + 0.3 * C.fbm(math.cos(a), math.sin(a), 1.3, 2, seed))
        ring.append(P.bm.verts.new((x + math.cos(a) * rr, y + math.sin(a) * rr * 0.8, 0.0012)))
    f = P.bm.faces.new(ring)
    f.material_index = P.mi('puddle')


# ---- 1. Passage --------------------------------------------------------------------------------

PASS_L, PASS_W, PASS_H = 0.62, 0.085, 0.06
WALL = 0.010            # the low straight wall the vault springs from
DOOR_W, DOOR_H = 0.036, 0.036


def vault_point(t, a, b, x):
    """A point on the vault's cross-section: t from 0 (one foot) to 1 (the other)."""
    if t < 0.08:                                   # the springing wall
        s = t / 0.08
        return Vector((x, -a, WALL * s))
    if t > 0.92:
        s = (1 - t) / 0.08
        return Vector((x, a, WALL * s))
    th = math.pi * (1 - (t - 0.08) / 0.84)
    return Vector((x, a * math.cos(th), WALL + b * math.sin(th)))


def passage(m, coll, name='passage'):
    """A low half-buried barrel vault of fieldstone along a tile edge: turf over its back, a
    ridge of capstones in the owner's colour, an arched doorway with a timber frame and a small
    lantern at each end, a faint warm glow inside, a puddle at each threshold."""
    P = Parts(m)
    bm = P.bm
    a, b = PASS_W / 2, PASS_H - WALL
    L2 = PASS_L / 2
    NX, NT = 18, 14
    uvl = bm.loops.layers.uv.verify()

    def wobble(p, i):                              # hand-laid stone: never quite straight
        if abs(p.x) > L2 - 0.012:
            return p
        k = 0.0018 * noise.noise(Vector((p.x * 9, p.y * 30, p.z * 30)))
        out = Vector((0, p.y, max(p.z - WALL * 0.5, 0))).normalized()
        return p + out * k

    # the vault shell (stone), with its own UVs: along the length and round the arch
    grid = []
    for i in range(NX + 1):
        x = -L2 + PASS_L * i / NX
        grid.append([bm.verts.new(wobble(vault_point(j / NT, a, b, x), i)) for j in range(NT + 1)])
    arc = [0.0]
    for j in range(1, NT + 1):
        arc.append(arc[-1] + (vault_point(j / NT, a, b, 0) - vault_point((j - 1) / NT, a, b, 0)).length)
    S = 16.0
    for i in range(NX):
        for j in range(NT):
            f = bm.faces.new((grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]))
            f.material_index = P.mi('stone@vault')
            for lp, (ii, jj) in zip(f.loops, ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))):
                lp[uvl].uv = ((-L2 + PASS_L * ii / NX) * S, arc[jj] * S)

    # the two end faces: stone round an arched doorway, the door's reveal, the glowing inside
    def door_point(t):                             # t 0..1 round the door from bottom left
        if t < 0.25:
            return (-DOOR_W / 2, DOOR_H * 0.62 * (t / 0.25))
        if t > 0.75:
            return (DOOR_W / 2, DOOR_H * 0.62 * ((1 - t) / 0.25))
        th = math.pi * (1 - (t - 0.25) / 0.5)
        return (DOOR_W / 2 * math.cos(th), DOOR_H * 0.62 + DOOR_H * 0.38 * math.sin(th))

    for s in (-1, 1):
        x = s * L2
        outer = [vault_point(j / NT, a, b, x) for j in range(NT + 1)]
        inner = [Vector((x, *door_point(j / NT))) for j in range(NT + 1)]
        if s < 0:
            outer = [Vector((p.x, -p.y, p.z)) for p in outer]
            inner = [Vector((p.x, -p.y, p.z)) for p in inner]
        vo = [bm.verts.new(p) for p in outer]
        vi = [bm.verts.new(p) for p in inner]
        for j in range(NT):
            f = bm.faces.new((vo[j], vo[j + 1], vi[j + 1], vi[j]))
            f.material_index = P.mi('stone')
            orient(f, Vector((s, 0, 0)))
        depth = 0.03                                # the reveal into the dark
        vd = [bm.verts.new(p - Vector((s * depth, 0, 0))) for p in inner]
        spring = DOOR_H * 0.62
        for j in range(NT):
            f = bm.faces.new((vi[j], vi[j + 1], vd[j + 1], vd[j]))
            f.material_index = P.mi('stone')
            c = f.calc_center_median()
            orient(f, Vector((0, -c.y, spring - c.z if c.z > spring else 0.0)))
        f = bm.faces.new(vd)
        f.material_index = P.mi('inside')
        orient(f, Vector((s, 0, 0)))
        # arch stones (voussoirs) proud of the face, a timber door frame inside the arch
        for k in range(9):
            t = 0.12 + 0.76 * k / 8
            px, pz = door_point(t)
            ang = math.atan2(pz - DOOR_H * 0.62, px) if 0.25 <= t <= 0.75 else (0 if px > 0 else math.pi)
            r = Vector((0, math.cos(ang), math.sin(ang)))
            ctr = Vector((x + s * 0.0015, px, pz)) + r * 0.0045
            P.box('stone', (0.004, 0.0068, 0.0048), ctr, Matrix.Rotation(ang, 4, 'X'))
        for sy in (-1, 1):
            P.box('timber', (0.004, 0.0045, DOOR_H * 0.62 + 0.002), (x - s * 0.004, sy * (DOOR_W / 2 - 0.0028), DOOR_H * 0.31))
        P.box('timber', (0.004, DOOR_W, 0.0045), (x - s * 0.004, 0, DOOR_H * 0.62 + 0.001))
        P.box('stone', (0.014, DOOR_W + 0.01, 0.004), (x + s * 0.006, 0, 0.002))          # threshold slab
        lantern_into(P, (x + s * 0.0075, 0, DOOR_H + 0.015), bracket=(-s, 0))
        puddle_into(P, x + s * 0.026, 0.006 * s, 0.012, seed=s * 3.1)

    # turf in ragged, lumpy patches over the shoulders: the stonework shows between them
    TN = 30
    for side in (-1, 1):
        rows = []
        for i in range(TN + 1):
            x = -L2 + 0.035 + (PASS_L - 0.07) * i / TN
            # how far down the shoulder the grass reaches here (0 = none: bare stone)
            reach = 0.5 + 0.9 * C.fbm(x * 9, side * 3.0, 1.0, 3, 0.7)
            edge = 0.19 + max(0.0, min(reach, 1.0)) * 0.17
            ts = [0.5 + side * (0.17 + (edge - 0.17) * k / 3) for k in range(4)]
            row = []
            for k, t in enumerate(ts):
                lump = 0.0014 + 0.0016 * (0.5 + 0.5 * noise.noise(Vector((x * 60, t * 40, side))))
                if k == 3:
                    lump = 0.0004                       # the patch's edge hugs the stone
                row.append(bm.verts.new(vault_point(t, a + lump, b + lump, x)))
            rows.append((row, edge))
        for i in range(TN):
            if rows[i][1] < 0.2 and rows[i + 1][1] < 0.2:
                continue                                # a bare stretch
            for k in range(3):
                q = (rows[i][0][k], rows[i + 1][0][k], rows[i + 1][0][k + 1], rows[i][0][k + 1])
                f = bm.faces.new(q if side < 0 else tuple(reversed(q)))
                f.material_index = P.mi('turf')

    # the owner's colour: a wide band of glazed tiles over the top of the vault, two courses each side
    # laid along its curve (readable from straight above, where the turf no longer covers it)
    n = 22
    step = (PASS_L - 0.016) / n
    courses = (0.0, 0.0125, 0.025)

    def arch_z(y):
        return WALL + b * math.sqrt(max(0.0, 1 - (y / a) ** 2))

    for i in range(n):
        x = -L2 + 0.008 + step * (i + 0.5)
        wob = 0.04 * noise.noise(Vector((x * 20, 1.7, 0)))
        for sy in (-1, 1):
            for c in range(len(courses) - 1):
                y0, y1 = courses[c], courses[c + 1] + 0.0012
                p0, p1 = Vector((sy * y0, arch_z(y0))), Vector((sy * y1, arch_z(y1)))
                d = p1 - p0
                nrm = Vector((-d.y, d.x)).normalized()
                if nrm.y < 0:
                    nrm = -nrm
                lift = 0.0005 * noise.noise(Vector((x * 31, c + 0.4, sy)))
                mid = (p0 + p1) / 2 + nrm * (0.0019 + lift)
                P.box('player', (step - 0.0011, d.length, 0.0032), (x, mid.x, mid.y),
                      Matrix.Rotation(wob, 4, 'Z') @ Matrix.Rotation(math.atan2(d.y, d.x), 4, 'X'))
    # two small vents on the shoulders, glowing faintly when the lamp passes beneath
    for x, sy in ((-0.09, 1), (0.12, -1)):
        p = vault_point(0.5 + sy * 0.24, a, b, x)
        P.box('blocks', (0.010, 0.009, 0.009), p + Vector((0, 0, 0.002)))
        P.box('inside', (0.005, 0.0032, 0.0015), p + Vector((0, 0, 0.0063)))

    def col(key, co, nrm, f):
        if key == 'stone':
            return stone_col(co, nrm, moss_to=0.02, f=55)
        if key == 'blocks':
            return C.lerp((0.36, 0.36, 0.36), (0.54, 0.53, 0.51), 0.5 + 0.5 * noise.noise(co * 80))
        if key == 'turf':
            return C.lerp((0.55, 0.62, 0.40), (0.85, 0.92, 0.62), 0.5 + 0.5 * noise.noise(co * 30))
        if key == 'timber':
            return wood_col(co, nrm)
        return (1.0, 1.0, 1.0)

    return P.finish(name, coll, col, uv=18.0, keep_uv=('stone@vault',))


def junction(m, coll, name='junction'):
    """Where Passages meet at a corner with no Inn: a small round fieldstone shaft head with its
    rim capstones in the owner's colour, a wooden A-frame winch with rope and bucket, a lantern."""
    P = Parts(m)
    R, r, H = 0.050, 0.034, 0.030
    seg = 16
    # the ring wall: outside, inside, top
    P.cyl('stone', R, R * 0.96, H, seg, cap=False)
    inner = P.cyl('stone', r, r, H, seg, cap=False)
    bmesh.ops.reverse_faces(P.bm, faces=inner)
    top = []
    for k in range(seg):
        a0, a1 = 2 * math.pi * k / seg, 2 * math.pi * (k + 1) / seg
        vs = [P.bm.verts.new((rr * math.cos(aa), rr * math.sin(aa), H))
              for rr, aa in ((r, a0), (R * 0.96, a0), (R * 0.96, a1), (r, a1))]
        f = P.bm.faces.new(vs)
        f.material_index = P.mi('stone')
    # the dark shaft, glowing faintly far down
    ring = [P.bm.verts.new((r * math.cos(2 * math.pi * k / seg), r * math.sin(2 * math.pi * k / seg), 0.006)) for k in range(seg)]
    f = P.bm.faces.new(ring)
    f.material_index = P.mi('inside')
    # rim capstones in the owner's colour
    for k in range(12):
        a = 2 * math.pi * (k + 0.5) / 12
        rr = (R + r) / 2
        P.box('player', (0.0135, R - r + 0.004, 0.0045), (rr * math.cos(a), rr * math.sin(a), H + 0.0022),
              Matrix.Rotation(a + math.pi / 2, 4, 'Z') @ Matrix.Rotation(0.05 * math.sin(k * 2.3), 4, 'X'))
    # the A-frame winch across the shaft (along y), a roller with a crank, rope and bucket
    apex = 0.088
    for sy in (-1, 1):
        for sx in (-1, 1):
            foot = Vector((sx * 0.022, sy * (R - 0.004), H))
            top_ = Vector((0, sy * (R - 0.004), apex))
            d = top_ - foot
            rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
            P.box('timber', (0.0055, 0.0055, d.length + 0.004), (foot + top_) / 2, rot)
        P.box('timber', (0.03, 0.0045, 0.004), (0, sy * (R - 0.004), H + 0.02))
    P.cyl('planks', 0.006, 0.006, 2 * R - 0.004, 8, at=(0, -(R - 0.002), apex - 0.004),
          rot=Matrix.Rotation(-math.pi / 2, 4, 'X'))
    P.box('iron', (0.002, 0.002, 0.014), (0.0, R + 0.004, apex - 0.01))
    P.box('iron', (0.012, 0.002, 0.002), (0.006, R + 0.004, apex - 0.017))
    P.cyl('rope', 0.0012, 0.0012, apex - 0.052, 5, at=(0, 0, 0.05))
    P.cyl('planks', 0.0075, 0.0095, 0.012, 8, at=(0, 0, 0.040))
    P.cyl('iron', 0.0098, 0.0098, 0.0018, 8, at=(0, 0, 0.0475))
    lantern_into(P, (0.0, R + 0.002, apex + 0.002))

    def col(key, co, nrm, f):
        if key == 'stone':
            return stone_col(co, nrm, moss_to=0.018, f=60)
        if key == 'timber':
            return wood_col(co, nrm)
        if key == 'planks':
            return (0.45, 0.38, 0.30)
        return (1.0, 1.0, 1.0)

    return P.finish(name, coll, col, uv=18.0)


# ---- building helpers --------------------------------------------------------------------------

class Frame:
    """Places parts in a building's local frame: [at] (x, y) on the ground, turned by [rot] about z."""

    def __init__(self, P, at=(0, 0), rot=0.0):
        self.P, self.R = P, Matrix.Rotation(rot, 4, 'Z')
        self.T = Matrix.Translation((at[0], at[1], 0))

    def box(self, key, size, at, rot=None):
        M = self.T @ self.R
        return self.P.box(key, size, M @ Vector(at), self.R @ (rot if rot is not None else Matrix.Identity(4)))

    def cyl(self, key, r1, r2, depth, segs, at, rot=None):
        M = self.T @ self.R
        return self.P.cyl(key, r1, r2, depth, segs, M @ Vector(at), self.R @ (rot if rot is not None else Matrix.Identity(4)))

    def prism(self, key, pts, thick, normal_axis='x'):
        """A flat polygon (y, z) pts at x = 0 (normal_axis x) given [thick]ness, for gable ends."""
        P, M = self.P, self.T @ self.R
        out = []
        for dx in (-thick / 2, thick / 2):
            out.append([P.bm.verts.new(M @ Vector((pts_[0] if False else dx, y, z))) for (y, z), pts_ in zip(pts, pts)])
        a, b = out
        faces = [P.bm.faces.new(list(reversed(a))), P.bm.faces.new(b)]
        n = len(pts)
        for i in range(n):
            j = (i + 1) % n
            faces.append(P.bm.faces.new((a[i], a[j], b[j], b[i])))
        bmesh.ops.recalc_face_normals(P.bm, faces=faces)
        for f in faces:
            f.material_index = P.mi(key)
        return faces


def gable_roof(F, length, depth, z0, pitch, over_e=0.012, over_g=0.010, at=(0, 0), rot=0.0, thick=0.008,
               home=False):
    """A steep slate roof, ridge along local x, on walls [length] x [depth] whose tops are at z0:
    timber gable triangles, and in the owner's colour the ridge cap, barge boards and eaves trim.
    [home]: the Home Inn's mark instead of the ridge cap: a broad gilded ridge with a finial at
    each end. Returns the ridge height."""
    G = Frame(F.P, (0, 0), 0.0)
    G.T = F.T @ F.R @ Matrix.Translation((at[0], at[1], 0))
    G.R = F.R @ Matrix.Rotation(rot, 4, 'Z')
    G.T = F.T @ Matrix.Translation((F.R @ Vector((at[0], at[1], 0))).to_tuple())
    tn = math.tan(pitch)
    rise = depth / 2 * tn
    ridge = z0 + rise
    run = depth / 2 + over_e
    slope = run / math.cos(pitch)
    for sgn in (-1, 1):
        rx = Matrix.Rotation(-sgn * pitch, 4, 'X')
        G.box('roof', (length + 2 * over_g, slope, thick), (0, sgn * run / 2, ridge - run * tn / 2 + thick * 0.6), rx)
        for gx in (-1, 1):                                                   # barge boards
            G.box('player', (0.0042, slope + 0.002, 0.011),
                  (gx * (length / 2 + over_g + 0.001), sgn * run / 2, ridge - run * tn / 2 + 0.0015), rx)
        G.box('player', (length + 2 * over_g + 0.006, 0.0042, 0.0095),       # eaves trim
              (0, sgn * (run + 0.001), z0 - over_e * tn + 0.0015))
    if home:
        G.box('home_gilt', (length + 2 * over_g + 0.008, 0.026, 0.011), (0, 0, ridge + thick * 1.0))
        for gx in (-1, 1):
            G.box('home_gilt', (0.016, 0.016, 0.022), (gx * (length / 2 + over_g - 0.004), 0, ridge + 0.017),
                  Matrix.Rotation(math.pi / 4, 4, 'Z'))
    else:
        G.box('player', (length + 2 * over_g + 0.008, 0.016, 0.0085), (0, 0, ridge + thick * 0.9))   # ridge cap
    for gx in (-1, 1):                                                       # gable triangles
        pts = [(-depth / 2, z0), (depth / 2, z0), (0, ridge)]
        H = Frame(F.P)
        H.T, H.R = G.T @ G.R @ Matrix.Translation((gx * (length / 2 - 0.003), 0, 0)), Matrix.Identity(4)
        H.prism('timber', pts, 0.006)
    return ridge


def window(F, at, face, w=0.016, h=0.02):
    """A small warm window on a wall facing [face] (+-1 along x or y as 'x+', 'y-', ...)."""
    axis, sgn = face[0], (1 if face[1] == '+' else -1)
    out = Vector((sgn, 0, 0)) if axis == 'x' else Vector((0, sgn, 0))
    p = Vector(at)
    flat = (0.003, w, h) if axis == 'x' else (w, 0.003, h)
    F.box('timber', tuple(v + (0.004 if i != (0 if axis == 'x' else 1) else 0) for i, v in enumerate(flat)), p + out * 0.0008)
    F.box('window', flat, p + out * 0.0022)
    sill = (0.006, w + 0.006, 0.003) if axis == 'x' else (w + 0.006, 0.006, 0.003)
    F.box('stone', sill, p + out * 0.003 - Vector((0, 0, h / 2 + 0.0015)))
    bar = (0.0015, 0.0015, h) if axis == 'x' else (0.0015, 0.0015, h)
    F.box('timber', bar, p + out * 0.0032)                                    # mullion


def timber_frame(F, W, D, z0, z1, posts=5):
    """Dark posts, a rail and braces standing proud of a timber storey's walls."""
    mid = (z0 + z1) / 2
    for sy in (-1, 1):
        for i in range(posts):
            x = -W / 2 + W * i / (posts - 1)
            F.box('planks', (0.006, 0.004, z1 - z0), (x, sy * (D / 2 + 0.0015), mid))
        F.box('planks', (W + 0.004, 0.004, 0.005), (0, sy * (D / 2 + 0.0016), z0 + (z1 - z0) * 0.45))
        F.box('planks', (W + 0.006, 0.006, 0.006), (0, sy * (D / 2 + 0.002), z0 + 0.002))   # sill beam
    for sx in (-1, 1):
        for y in (-D / 2, 0, D / 2):
            F.box('planks', (0.004, 0.006, z1 - z0), (sx * (W / 2 + 0.0015), y, mid))
        F.box('planks', (0.004, D + 0.004, 0.005), (sx * (W / 2 + 0.0016), 0, z0 + (z1 - z0) * 0.45))


def barrel_into(F, at, r=0.0105, h=0.026):
    x, y = at
    F.cyl('planks', r, r, h, 10, (x, y, 0))
    for zz in (0.005, h - 0.007):
        F.cyl('iron', r + 0.0007, r + 0.0007, 0.0018, 10, (x, y, zz))


def crate_into(F, at, s=0.02, rot=0.0, z=0.0):
    F.box('planks', (s, s, s), (at[0], at[1], z + s / 2), Matrix.Rotation(rot, 4, 'Z'))


def building_col(key, co, nrm, f):
    if key == 'stone':
        return stone_col(co, nrm, base=(0.45, 0.44, 0.42), hi=(0.68, 0.66, 0.63), moss_to=0.03, f=50)
    if key == 'blocks':
        return C.lerp((0.42, 0.41, 0.40), (0.62, 0.60, 0.57), 0.5 + 0.5 * noise.noise(co * 60))
    if key == 'slate':
        return C.lerp((0.36, 0.38, 0.42), (0.58, 0.60, 0.64), 0.5 + 0.5 * noise.noise(co * 45))
    if key == 'roof':
        return C.lerp((0.74, 0.74, 0.74), (1.0, 1.0, 1.0), 0.5 + 0.5 * noise.noise(co * 45))
    if key == 'timber':
        return C.lerp((0.16, 0.13, 0.11), (0.26, 0.21, 0.17), 0.5 + 0.5 * noise.noise(co * 50))
    if key == 'planks':
        return C.lerp((0.12, 0.10, 0.085), (0.22, 0.18, 0.15), 0.5 + 0.5 * noise.noise(co * 70))
    return (1.0, 1.0, 1.0)


# ---- 2. Inn (and the Home Inn) -------------------------------------------------------------------

def inn(m, coll, name='inn', home=False):
    """Stone ground floor, a dark tarred timber upper floor jettied out, a steep slate roof edged in
    the owner's colour, a stone chimney, small warm windows, a lantern by the door, the hanging
    sign in the owner's colour with a gilt lantern on it, crates, a rain barrel and a bench.
    [home]: the Home Inn — its door stands open on the hearth's glow and a pennant flies from the
    chimney."""
    P = Parts(m)
    F = Frame(P)
    W, D, H1 = 0.150, 0.124, 0.078
    W2, D2, H2 = 0.162, 0.138, 0.064
    P.box('stone', (W + 0.012, D + 0.012, 0.012), (0, 0, 0.006))                       # footing
    P.box('stone', (W, D, H1), (0, 0, H1 / 2))
    for sy in (-1, 1):                                                                   # jetty joists
        for i in range(7):
            P.box('planks', (0.005, 0.012, 0.005), (-W / 2 + 0.01 + i * (W - 0.02) / 6, sy * (D / 2 + 0.004), H1 - 0.003))
    z2 = H1 + 0.004
    P.box('timber', (W2, D2, H2), (0, 0, z2 + H2 / 2))
    timber_frame(F, W2, D2, z2, z2 + H2)
    ridge = gable_roof(F, W2, D2, z2 + H2, math.radians(52), home=home)
    # chimney through the back slope
    cx, cy = W2 / 2 - 0.03, D2 / 4
    P.box('stone', (0.028, 0.028, ridge + 0.03 - 0.10), (cx, cy, 0.10 + (ridge + 0.03 - 0.10) / 2))
    P.box('stone', (0.034, 0.034, 0.007), (cx, cy, ridge + 0.03))
    for k in (-1, 1):
        P.box('iron', (0.006, 0.006, 0.008), (cx + k * 0.006, cy, ridge + 0.036))       # pots
    # windows: front, back, sides
    for x in (-0.045,):
        window(F, (x, -D / 2, 0.045), 'y-')
    for x in (-0.045, 0.045):
        window(F, (x, -D2 / 2 - 0.002, z2 + 0.033), 'y-')
        window(F, (x, D2 / 2 + 0.002, z2 + 0.033), 'y+')
    window(F, (0.03, D / 2, 0.045), 'y+')
    for sx in (-1, 1):
        window(F, (sx * (W2 / 2 + 0.002), 0.0, z2 + 0.033), 'x+' if sx > 0 else 'x-')
        window(F, (sx * W / 2, -0.02, 0.045), 'x+' if sx > 0 else 'x-', w=0.014)
    # the door (open on the hearth's glow at the Home Inn), frame, step
    dx = 0.03
    if home:
        P.box('lantern', (0.024, 0.002, 0.044), (dx, -D / 2 + 0.006, 0.026))
        P.box('planks', (0.004, 0.022, 0.044), (dx - 0.012, -D / 2 - 0.009, 0.026), Matrix.Rotation(0.5, 4, 'Z'))
    else:
        P.box('planks', (0.024, 0.003, 0.044), (dx, -D / 2 - 0.0012, 0.026))
    P.box('timber', (0.032, 0.004, 0.006), (dx, -D / 2 - 0.002, 0.051))
    for k in (-1, 1):
        P.box('timber', (0.0045, 0.004, 0.05), (dx + k * 0.0145, -D / 2 - 0.002, 0.025))
    P.box('stone', (0.036, 0.014, 0.005), (dx, -D / 2 - 0.007, 0.0025))
    lantern_into(P, (dx + 0.026, -D / 2 - 0.007, 0.056), bracket=(0, 1))
    # the hanging sign at the front left corner: bracket, chains, board in the owner's colour, gilt lantern
    sx_, sy_ = -W / 2 + 0.004, -D / 2 - 0.022
    P.box('iron', (0.0022, 0.03, 0.0022), (sx_, -D / 2 - 0.013, 0.074))
    P.box('iron', (0.0016, 0.02, 0.0016), (sx_, -D / 2 - 0.008, 0.066), Matrix.Rotation(0.75, 4, 'X'))
    P.box('player', (0.0036, 0.028, 0.024), (sx_, sy_, 0.055))
    for gy in (-1, 1):
        P.box('gilt', (0.0046, 0.006, 0.009), (sx_, sy_, 0.055))
        P.box('gilt', (0.0046, 0.009, 0.0022), (sx_, sy_, 0.0612))
    # yard clutter
    crate_into(F, (-W / 2 + 0.006, -D / 2 - 0.05), 0.02, 0.3)
    crate_into(F, (-W / 2 + 0.03, -D / 2 - 0.045), 0.018, -0.2)
    crate_into(F, (-W / 2 + 0.008, -D / 2 - 0.05), 0.016, 0.1, z=0.02)
    barrel_into(F, (W / 2 + 0.006, -D / 2 - 0.018))
    P.box('planks', (0.04, 0.012, 0.004), (dx + 0.05, -D / 2 - 0.01, 0.016))         # bench
    for k in (-1, 1):
        P.box('planks', (0.004, 0.01, 0.014), (dx + 0.05 + k * 0.016, -D / 2 - 0.01, 0.007))
    for i, (x, y, r) in enumerate(((dx - 0.01, -D / 2 - 0.03, 0.012), (dx + 0.012, -D / 2 - 0.036, 0.01), (dx - 0.03, -D / 2 - 0.04, 0.011))):
        P.box('stone', (r * 1.4, r, 0.003), (x, y, 0.0015), Matrix.Rotation(i * 0.7, 4, 'Z'))   # flagstones
    puddle_into(P, dx + 0.025, -D / 2 - 0.05, 0.012, seed=2.0)
    if home:                                                                            # pennant
        px_ = -W2 / 2 + 0.012                                                          # on the left gable peak
        P.box('iron', (0.0022, 0.0022, 0.07), (px_, 0, ridge + 0.04))
        pts = [(0, 0), (0.042, -0.008), (0.03, -0.012), (0.042, -0.018), (0, -0.024)]
        vs = [P.bm.verts.new((px_ + 0.0015 + px, 0, ridge + 0.073 + pz)) for px, pz in pts]
        f = P.bm.faces.new(vs)
        f.material_index = P.mi('player')
        f2 = P.bm.faces.new(list(reversed([P.bm.verts.new(v.co + Vector((0, 0.0005, 0))) for v in vs])))
        f2.material_index = P.mi('player')
    obj = P.finish(name, coll, building_col, uv=16.0)
    marker(coll, name + '_smoke', (cx, cy, ridge + 0.042), obj)
    return obj


def home_inn(m, coll):
    return inn(m, coll, 'home_inn', home=True)


# ---- 3. Guildhall --------------------------------------------------------------------------------

def guildhall(m, coll, name='guildhall'):
    """The Inn grown up: a stone hall with a jettied timber upper floor and a front cross-wing,
    steep slate roofs edged in the owner's colour, a stone bell tower with an open belfry and a
    copper weathervane, two long banners in the owner's colour, a hoist beam with a cargo net,
    barrels by an arched door, warm windows. Returns (hall, banners, vane)."""
    P = Parts(m)
    F = Frame(P)
    # main hall along x, at the back
    W, D, H1 = 0.205, 0.118, 0.084
    W2, D2, H2 = 0.215, 0.13, 0.066
    hy = 0.035
    P.box('stone', (W + 0.012, D + 0.012, 0.012), (0, hy, 0.006))
    P.box('stone', (W, D, H1), (0, hy, H1 / 2))
    z2 = H1 + 0.004
    P.box('timber', (W2, D2, H2), (0, hy, z2 + H2 / 2))
    Fh = Frame(P, (0, hy))
    timber_frame(Fh, W2, D2, z2, z2 + H2, posts=7)
    hridge = gable_roof(Fh, W2, D2, z2 + H2, math.radians(52))
    # a chimney through the back slope, over the hall's hearth
    gx, gy = 0.07, hy + D2 / 4
    P.box('stone', (0.03, 0.03, hridge + 0.03 - 0.10), (gx, gy, 0.10 + (hridge + 0.03 - 0.10) / 2))
    P.box('stone', (0.036, 0.036, 0.007), (gx, gy, hridge + 0.03))
    for k in (-1, 1):
        P.box('iron', (0.006, 0.006, 0.008), (gx + k * 0.007, gy, hridge + 0.036))
    # the front cross-wing on the right, its gable to the front
    wx, wW, wD = 0.06, 0.092, 0.13
    wy = hy - D / 2 - wD / 2 + 0.04
    P.box('stone', (wW + 0.012, wD + 0.012, 0.012), (wx, wy, 0.006))
    P.box('stone', (wW, wD, H1), (wx, wy, H1 / 2))
    P.box('timber', (wW + 0.01, wD + 0.01, H2), (wx, wy, z2 + H2 / 2))
    Fw = Frame(P, (wx, wy), math.pi / 2)
    timber_frame(Fw, wD + 0.01, wW + 0.01, z2, z2 + H2, posts=5)
    wridge = gable_roof(Fw, wD + 0.01, wW + 0.01, z2 + H2, math.radians(52))
    # the bell tower at the back left
    tx, ty, tw, th = -0.07, hy + 0.03, 0.066, 0.30
    P.box('stone', (tw + 0.01, tw + 0.01, 0.014), (tx, ty, 0.007))
    P.box('stone', (tw, tw, th), (tx, ty, th / 2))
    P.box('stone', (tw + 0.008, tw + 0.008, 0.008), (tx, ty, th + 0.004))
    bz = th + 0.008
    bh = 0.05
    for sx in (-1, 1):
        for sy in (-1, 1):
            P.box('stone', (0.012, 0.012, bh), (tx + sx * (tw / 2 - 0.006), ty + sy * (tw / 2 - 0.006), bz + bh / 2))
    P.cyl('gilt', 0.012, 0.007, 0.02, 10, (tx, ty, bz + 0.016))                       # the bell
    P.box('timber', (tw, 0.004, 0.004), (tx, ty, bz + bh - 0.008))
    top = bz + bh
    P.box('stone', (tw + 0.01, tw + 0.01, 0.006), (tx, ty, top + 0.003))
    # pyramid slate roof with hips in the owner's colour
    apex = top + 0.075
    hr = tw / 2 + 0.012
    base = [Vector((tx + hr * cx_, ty + hr * cy_, top + 0.006)) for cx_, cy_ in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    av = P.bm.verts.new((tx, ty, apex))
    bv = [P.bm.verts.new(v) for v in base]
    for i in range(4):
        f = P.bm.faces.new((bv[i], bv[(i + 1) % 4], av))
        f.material_index = P.mi('slate')
        orient(f, (base[i] + base[(i + 1) % 4]) / 2 - Vector((tx, ty, top)))
    for i in range(4):
        a_, b_ = base[i], Vector((tx, ty, apex))
        d = b_ - a_
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        P.box('player', (0.006, 0.006, d.length), (a_ + b_) / 2 + Vector((0, 0, 0.002)), rot)
        e0, e1 = base[i], base[(i + 1) % 4]
        P.box('player', ((e1 - e0).length + 0.004 if abs(e1.x - e0.x) > 1e-4 else 0.0045,
                         (e1 - e0).length + 0.004 if abs(e1.y - e0.y) > 1e-4 else 0.0045, 0.006),
              (e0 + e1) / 2 - Vector((0, 0, 0.001)))
    P.box('iron', (0.003, 0.003, 0.03), (tx, ty, apex + 0.012))
    P.box('iron', (0.02, 0.0016, 0.0016), (tx, ty, apex + 0.02))                         # compass cross
    P.box('iron', (0.0016, 0.02, 0.0016), (tx, ty, apex + 0.02))
    # warm windows
    for x in (-0.085, -0.04, -0.0):
        window(Fh, (x, -D2 / 2 - 0.002, z2 + 0.034), 'y-')
    for x in (-0.08, 0.0, 0.07):
        window(Fh, (x, D2 / 2 + 0.002, z2 + 0.034), 'y+')
    window(Fh, (-0.02, -D / 2, 0.048), 'y-')
    window(F, (wx, wy - wD / 2 - 0.007, z2 + 0.034), 'y-', w=0.022)
    window(F, (wx, wy - wD / 2, 0.05), 'y-', w=0.02)
    window(F, (tx - tw / 2, ty, 0.2), 'x-', w=0.012, h=0.026)
    window(F, (tx, ty - tw / 2, 0.14), 'y-', w=0.012, h=0.024)
    # the arched door between the tower and the wing, barrels beside it
    dx = -0.07
    dyf = hy - D / 2
    P.box('planks', (0.028, 0.003, 0.046), (dx, dyf - 0.0012, 0.025))
    for k in range(7):
        a_ = math.pi * k / 6
        P.box('blocks', (0.007, 0.006, 0.006), (dx + 0.018 * math.cos(a_), dyf - 0.002, 0.048 + 0.012 * math.sin(a_)),
              Matrix.Rotation(-a_ + math.pi / 2, 4, 'Y'))
    for k in (-1, 1):
        P.box('blocks', (0.007, 0.006, 0.048), (dx + k * 0.018, dyf - 0.002, 0.024))
    lantern_into(P, (dx + 0.03, dyf - 0.006, 0.062), bracket=(0, 1))
    for (bx, by) in ((dx - 0.035, dyf - 0.016), (dx - 0.012, dyf - 0.02), (dx - 0.026, dyf - 0.036)):
        barrel_into(F, (bx, by))
    crate_into(F, (dx + 0.04, dyf - 0.02), 0.018, 0.4)
    # the hoist beam out of the wing's gable, rope and a cargo net
    gz = z2 + H2 + 0.035
    P.box('planks', (0.007, 0.05, 0.007), (wx, wy - wD / 2 - 0.02, gz))
    P.cyl('rope', 0.0011, 0.0011, gz - 0.095, 5, (wx, wy - wD / 2 - 0.04, 0.095))
    for k, (ox, oz) in enumerate(((0, 0), (0.004, 0.006), (-0.003, 0.009))):
        P.box('rope', (0.016 - k * 0.003, 0.016 - k * 0.003, 0.013), (wx + ox, wy - wD / 2 - 0.04, 0.085 + oz),
              Matrix.Rotation(0.3 * k, 4, 'Z'))
    puddle_into(P, dx + 0.01, dyf - 0.05, 0.014, seed=4.0)
    hall = P.finish(name, coll, building_col, uv=16.0)

    # banners (own object: they sway) — long, swallow-tailed, on short poles off the upper floor
    B = Parts(m)
    for bx in (-0.105, -0.06):
        by = hy - D2 / 2 - 0.006
        B.box('planks', (0.026, 0.003, 0.003), (bx + 0.07, by, z2 + H2 - 0.004))
        pts = [(-0.011, 0), (0.011, 0), (0.011, -0.08), (0, -0.068), (-0.011, -0.08)]
        vs = [B.bm.verts.new((bx + 0.07 + px, by - 0.0005, z2 + H2 - 0.006 + pz)) for px, pz in pts]
        f = B.bm.faces.new(vs)
        f.material_index = B.mi('player')
        orient(f, Vector((0, -1, 0)))
        B.box('gilt', (0.008, 0.0012, 0.008), (bx + 0.07, by - 0.0012, z2 + H2 - 0.03))
    banners = B.finish(name + '_banners', coll, building_col, uv=16.0)

    # the weathervane (own object: it turns with the gusts), pivot at its foot
    V = Parts(m)
    V.box('copper', (0.04, 0.0025, 0.003), (0.004, 0, 0))                                 # arrow shaft
    V.box('copper', (0.012, 0.0025, 0.012), (0.022, 0, 0), Matrix.Rotation(math.pi / 4, 4, 'Y'))
    V.box('copper', (0.014, 0.002, 0.016), (-0.014, 0, 0.005))                            # tail fin
    V.box('copper', (0.012, 0.002, 0.012), (0.004, 0, 0.012))                             # a little cockerel
    vane = V.finish(name + '_vane', coll, building_col, uv=16.0)
    vane.location = (tx, ty, apex + 0.028)
    banners.parent = hall                 # they travel with the hall (three.js finds them by name)
    vane.parent = hall
    marker(coll, name + '_smoke', (gx, gy, hridge + 0.042), hall)
    return hall


# ---- 4. Totem ----------------------------------------------------------------------------------

def totem(m, coll, name='totem'):
    """A sea-bleached driftwood post on a cairn of wet stones: rope bindings, nails driven into it,
    a stylised carved face whose eye slits glow cold teal, faint spiral and wave carvings, torn dark
    sailcloth hanging from one bent, broken spar, shells and fish bones at its foot."""
    P = Parts(m)
    Hh = 0.30
    segs, rings = 9, 14
    bm = P.bm
    prev = None
    cols = []
    for i in range(rings + 1):
        t = i / rings
        z = 0.015 + (Hh - 0.015) * t
        r = 0.021 - 0.007 * t
        bend = Vector((0.012 * math.sin(t * 2.2), 0.006 * t * t, 0))
        ring = []
        for k in range(segs):
            a = 2 * math.pi * k / segs
            rr = r * (1 + 0.12 * noise.noise(Vector((math.cos(a) * 3, math.sin(a) * 3, z * 25))))
            top = 0.0
            if i == rings:                                                   # the splintered top
                top = 0.025 * (0.5 + 0.5 * math.sin(k * 2.7)) * (0.4 + 0.6 * (k % 3 == 0))
            ring.append(bm.verts.new(bend + Vector((rr * math.cos(a), rr * math.sin(a), z + top))))
        if prev:
            for k in range(segs):
                f = bm.faces.new((prev[k], prev[(k + 1) % segs], ring[(k + 1) % segs], ring[k]))
                f.material_index = P.mi('driftwood')
        prev = ring
    f = bm.faces.new(list(reversed(prev)))
    f.material_index = P.mi('driftwood')
    face_z = 0.22
    fy = -0.019
    bx = 0.012 * math.sin(((face_z - 0.015) / (Hh - 0.015)) * 2.2)
    P.box('driftwood', (0.03, 0.008, 0.007), (bx, fy - 0.002, face_z + 0.012))             # brow
    P.box('driftwood', (0.007, 0.009, 0.02), (bx, fy - 0.003, face_z - 0.004))             # nose ridge
    for sx in (-1, 1):                                                                       # eye slits
        P.box('totem', (0.011, 0.003, 0.0032), (bx + sx * 0.0085, fy - 0.0025, face_z + 0.004),
              Matrix.Rotation(-sx * 0.35, 4, 'Y'))
    P.box('totem', (0.014, 0.003, 0.0026), (bx, fy - 0.001, face_z - 0.022))               # mouth
    # spiral and wave carvings, glowing faintly
    for k in range(16):
        t = k / 16
        a = -math.pi / 2 + t * 2.6 * math.pi
        z = 0.07 + 0.09 * t
        tt = (z - 0.015) / (Hh - 0.015)
        r = 0.021 - 0.007 * tt + 0.0008
        c = Vector((0.012 * math.sin(tt * 2.2) + r * math.cos(a), r * math.sin(a), z))
        P.box('totem', (0.006, 0.0016, 0.0016), c, Matrix.Rotation(a + math.pi / 2, 4, 'Z') @ Matrix.Rotation(0.35, 4, 'Y'))
    # rope bindings
    for z in (0.045, 0.125, 0.27):
        tt = (z - 0.015) / (Hh - 0.015)
        r = 0.021 - 0.007 * tt + 0.0025
        P.cyl('rope', r, r, 0.006, 10, (0.012 * math.sin(tt * 2.2), 0.006 * tt * tt, z - 0.003))
    # nails driven into the body
    for k, (z, a) in enumerate(((0.1, 0.4), (0.15, 2.2), (0.19, 3.9), (0.25, 1.1), (0.08, 5.0))):
        tt = (z - 0.015) / (Hh - 0.015)
        r = 0.021 - 0.007 * tt
        c = Vector((0.012 * math.sin(tt * 2.2) + (r + 0.003) * math.cos(a), (r + 0.003) * math.sin(a), z))
        P.box('iron', (0.008, 0.0017, 0.0017), c, Matrix.Rotation(a, 4, 'Z') @ Matrix.Rotation(-0.25, 4, 'Y'))
    # the broken spar
    s0 = Vector((0.026, 0.0, 0.235))
    sd = Vector((0.075, -0.012, 0.035))
    rot = Vector((0, 0, 1)).rotation_difference(sd.normalized()).to_matrix().to_4x4()
    P.cyl('driftwood', 0.006, 0.0035, sd.length, 6, s0, rot)
    # the cairn of wet stones, shells and fish bones
    rng = C.rng_for(9)
    for k in range(11):
        a = 2 * math.pi * k / 11 + rng.uniform(-0.2, 0.2)
        rr = rng.uniform(0.026, 0.05)
        for fc in C.blob_into(bm, rng.uniform(0.012, 0.02), (rr * math.cos(a), rr * math.sin(a), 0.006), k * 1.3, squash=0.65, rough=0.25, subdiv=1):
            fc.material_index = P.mi('wetrock')
    for k in range(4):
        for fc in C.blob_into(bm, 0.009, (0.008 * math.cos(k * 1.6), 0.008 * math.sin(k * 1.6), 0.018), k + 20, squash=0.7, rough=0.2, subdiv=1):
            fc.material_index = P.mi('wetrock')
    for k, (x, y) in enumerate(((0.052, -0.03), (-0.045, -0.04), (0.03, 0.05), (-0.058, 0.015))):
        for fc in C.blob_into(bm, 0.006, (x, y, 0.001), k + 40, squash=0.45, rough=0.15, subdiv=1):
            fc.material_index = P.mi('bone')
    fx, fyy = 0.012, -0.058                                                                  # a fish skeleton
    P.box('bone', (0.04, 0.0018, 0.0015), (fx, fyy, 0.0012), Matrix.Rotation(0.3, 4, 'Z'))
    for k in range(6):
        P.box('bone', (0.0012, 0.012 - k * 0.0012, 0.0012), (fx - 0.014 + k * 0.005, fyy - 0.0045 + k * 0.0015, 0.0012),
              Matrix.Rotation(0.3, 4, 'Z'))
    P.cyl('bone', 0.005, 0.0, 0.01, 5, (fx + 0.02, fyy + 0.006, 0.0012), Matrix.Rotation(math.pi / 2, 4, 'Y') @ Matrix.Rotation(0.3, 4, 'X'))

    def col(key, co, nrm, f):
        if key == 'driftwood':
            return C.lerp((0.36, 0.35, 0.32), (0.62, 0.60, 0.55), 0.5 + 0.5 * noise.noise(co * 70))
        if key == 'wetrock':
            return C.lerp((0.25, 0.26, 0.28), (0.42, 0.43, 0.45), 0.5 + 0.5 * noise.noise(co * 40))
        return building_col(key, co, nrm, f)

    post = P.finish(name, coll, col, uv=22.0)

    # torn sailcloth hanging from the spar (own object: it sways)
    S = Parts(m)
    tip = s0 + sd * 0.92
    NXc, NZc = 6, 7
    vs = []
    for i in range(NXc + 1):
        u = i / NXc
        root = s0 + sd * (0.25 + 0.67 * u)
        length = 0.07 + 0.03 * math.sin(u * 5.0) - 0.025 * u
        col_ = []
        for j in range(NZc + 1):
            v = j / NZc
            wave = 0.004 * math.sin(u * 9 + v * 4)
            col_.append(S.bm.verts.new(root + Vector((0.004 * v, wave - 0.002, -length * v))))
        vs.append(col_)
    for i in range(NXc):
        for j in range(NZc):
            if j > NZc - 3 and (i * 7 + j * 3) % 5 < 2:
                continue                                                     # torn holes in the hem
            f = S.bm.faces.new((vs[i][j], vs[i + 1][j], vs[i + 1][j + 1], vs[i][j + 1]))
            f.material_index = S.mi('cloth')
    cloth = S.finish(name + '_cloth', coll, lambda *a: (1, 1, 1), uv=22.0)
    cloth.parent = post
    return post


# ---- everything --------------------------------------------------------------------------------

BUILDERS = {'passage': passage, 'junction': junction, 'inn': inn, 'home_inn': home_inn,
            'guildhall': guildhall, 'totem': totem}


def build(coll, which=None):
    m = mats()
    out = {}
    for name, fn in BUILDERS.items():
        if which and name not in which:
            continue
        out[name] = fn(m, coll)
    return out
