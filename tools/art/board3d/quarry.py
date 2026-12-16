"""The Quarry tile (Stone) for the real-time board, after design_refs/board/tile_quarry.jpg:
two jagged rock peaks with a mossy pass between them, a stone cottage with a slate roof, a
chimney and a lean-to, a lantern on a gallows post lighting a wet yard, wooden scaffolding in
front of a stepped quarry face, stacks of cut stone blocks, a workbench, planks and boulders.

The peaks are built from many convex rock shards (one mesh), so they read as broken, faceted
stone from every side. Everything tall stays inside RIM_CLEAR so pieces on the edges stay seen.
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import (CUT_STONE, MOSS, ROCK_DARK, ROCK_LIGHT, barrel, block, boulder, crate, lantern, lantern_post,
                   puddle, shard_into, tuft, wheelbarrow)

COTTAGE_SCALE = 1.2         # the cottage is the tile's landmark, as in the design
WOOD = (0.46, 0.36, 0.27)

# (x, y, height, radius, shards): two peaks and their shoulders, a pass between them at x ~ 0.08
MOUNTAINS = [(-0.28, 0.30, 0.56, 0.38, 60), (-0.58, 0.10, 0.22, 0.20, 14), (-0.12, 0.54, 0.24, 0.17, 12),
             (0.40, 0.22, 0.46, 0.34, 50), (0.62, -0.10, 0.18, 0.17, 12), (0.30, 0.50, 0.22, 0.16, 12)]
YARD = Vector((-0.02, -0.30))
COTTAGE = Vector((-0.38, -0.26))
PATH = [((0.0, -0.18), (0.07, 0.30)), ((0.07, 0.30), (0.09, 0.52))]
SCAFFOLD = Vector((0.30, -0.02))
FACE_N = Vector((-0.73, -0.68)).normalized()      # the quarry face looks at the yard
FACE_AT = Vector((0.337, 0.014))                   # a point on its lower step
MINE = Vector((-0.15, 0.03))                       # the mine's mouth, in the flank of the left peak
MINE_N = Vector((0.38, -0.92)).normalized()        # it looks out over the yard
MINE_W, MINE_H, MINE_D = 0.058, 0.07, 0.08        # tunnel width, height, depth


def mats():
    return {
        'grass': C.material('grass_moss', 'aerial_grass_rock', rough=0.7, normal=0.6),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'mud': C.material('track_mud', 'brown_mud_02', rough=0.38, normal=0.15),
        'scree': C.material('scree', 'coast_sand_rocks_02', rough=0.75, normal=0.3, gain=0.5, grey=True),
        'crag': C.material('crag', 'rock_face', rough=0.45, normal=0.7, gain=0.55, grey=True),
        'cut': C.material('cut_stone', 'moon_dusted_01', rough=0.55, normal=0.5, gain=0.5, grey=True),
        'walls': C.material('cottage_wall', 'medieval_blocks_02', rough=0.55, normal=0.9),
        'roof': C.material('shingles', 'roof_slates_02', rough=0.35, normal=0.9),
        'planks': C.material('planks', 'old_planks_02', rough=0.45, normal=0.8),
        'plants': C.material('plants', rough=0.6),
        'puddle': C.material('puddle', colour=(0.03, 0.036, 0.042), rough=0.02, vcol=False),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'window': C.material('window_glow', colour=(1.0, 0.6, 0.28), rough=0.3, vcol=False,
                             emission=(1.0, 0.5, 0.18), strength=6.0),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
        'mine_glow': C.material('mine_glow', colour=(1.0, 0.55, 0.25), rough=0.8, vcol=False,
                                emission=(1.0, 0.32, 0.06), strength=0.45),
    }


# ---- Rock ------------------------------------------------------------------------------------

def crags(m, coll, h, ok, rng, extra=()):
    """Both peaks, their shoulders and the stepped quarry face: one faceted mesh."""
    bm = bmesh.new()
    cut_faces = set()
    for px, py, H, R, n in MOUNTAINS:
        shard_into(bm, rng, (px, py, h(px, py)), R * 0.42, H, taper=0.7, points=18)     # the summit
        made = tries = 0
        while made < n and tries < n * 30:
            tries += 1
            a, t = rng.uniform(0, 2 * math.pi), math.sqrt(rng.random())
            x, y = px + math.cos(a) * t * R, py + math.sin(a) * t * R
            r = R * rng.uniform(0.22, 0.36) * (0.85 + 0.4 * t)
            edge = C.hexdist(x, y) + r / C.INR
            if edge > 0.88 or not ok(x, y, r):
                continue
            height = H * (1 - t) ** 0.75 * rng.uniform(0.75, 1.05) * (1 - 0.35 * C.smoothstep(0.55, 1.0, t)) + 0.03
            height *= 0.25 + 0.75 * C.smoothstep(0.88, 0.62, edge)                     # low at the rim
            lean = (-math.cos(a) * t * R * 0.3, -math.sin(a) * t * R * 0.3)            # into the peak
            taper = rng.uniform(0.3, 0.6) * (1 - 0.5 * C.smoothstep(0.55, 1.0, t))          # blunt at the foot
            shard_into(bm, rng, (x, y, h(x, y)), r, height, taper=taper, lean=lean, points=16)
            made += 1

    # the quarry face behind the scaffold: a low front step and a taller one set back, cut flat
    tangent = Vector((-FACE_N.y, FACE_N.x))
    for back, height, r in ((0.0, 0.09, 0.055), (0.05, 0.17, 0.06), (0.10, 0.25, 0.065)):
        for k in range(5):
            s = -0.13 + k * 0.065 + rng.uniform(-0.008, 0.008)
            face = FACE_AT - FACE_N * back + tangent * s
            centre = face - FACE_N * r * 0.6
            shard_into(bm, rng, (centre.x, centre.y, h(centre.x, centre.y)), r,
                       height * rng.uniform(0.92, 1.05), taper=0.1, points=16, cut=(FACE_N, r * 0.6),
                       cut_faces=cut_faces)

    for foot, r, height, taper, lean in extra:                    # placed by hand (the rock over the mine)
        shard_into(bm, rng, foot, r, height, taper=taper, lean=lean, points=16)

    C.box_uv(bm, 3.0)
    off = Vector((3.3, 1.1, 0))

    def col(co, n, f):
        if f in cut_faces:                                       # freshly cut stone
            return C.lerp((0.62, 0.60, 0.56), (0.80, 0.78, 0.74), 0.5 + 0.5 * noise.noise(co * 30))
        k = noise.noise(co * 6 + off) * 0.5 + noise.noise(co * 19) * 0.25
        base = C.lerp(ROCK_DARK, ROCK_LIGHT, min(1.0, max(0.0, 0.35 + 0.6 * k + 0.6 * co.z)))
        wet = 0.7 + 0.3 * C.smoothstep(0.0, 0.08, co.z)
        base = tuple(c * wet for c in base)
        moss = C.smoothstep(0.35, 0.75, n.z) * (0.45 + 0.55 * C.smoothstep(0.45, 0.05, co.z))
        moss *= C.smoothstep(-0.2, 0.3, noise.noise(co * 9 + off))
        return C.lerp(base, MOSS, moss)

    C.paint(bm, col)
    return C.mesh_object('crags', bm, [m['crag']], coll, smooth=False)


def pile(protos, rng, centre, rot, levels, z0, size=(0.054, 0.038, 0.03)):
    """Merge items for a stepped stack of blocks: levels = [(along, across), ...] bottom up."""
    items = []
    R = Matrix.Rotation(rot, 3, 'Z')
    for lvl, (nx, ny) in enumerate(levels):
        for i in range(nx):
            for j in range(ny):
                p = R @ Vector(((i - (nx - 1) / 2) * size[0] + rng.uniform(-0.003, 0.003),
                                (j - (ny - 1) / 2) * size[1] + rng.uniform(-0.003, 0.003), 0))
                items.append((protos[rng.randrange(len(protos))], (centre.x + p.x, centre.y + p.y, z0 + lvl * size[2]),
                              rot + rng.uniform(-0.07, 0.07), 1.0))
    return items


# ---- Buildings and props ---------------------------------------------------------------------

def cottage(m, coll, at, rot, z):
    """A one-room stone cottage facing local -y: plank door and lit window on the front, a slate
    gable roof with a chimney, a lean-to on its left. Returns the spot under the lean-to."""
    W, D, HW, pitch = 0.20, 0.15, 0.10, math.radians(40)
    rise = (D / 2) * math.tan(pitch)
    over = 0.018
    bm = bmesh.new()
    prof = [(-D / 2, -0.01), (D / 2, -0.01), (D / 2, HW), (0, HW + rise), (-D / 2, HW)]
    a = [bm.verts.new((-W / 2, py, pz)) for py, pz in prof]
    b = [bm.verts.new((W / 2, py, pz)) for py, pz in prof]
    bm.faces.new(list(reversed(a)))
    bm.faces.new(b)
    for i in range(5):
        j = (i + 1) % 5
        bm.faces.new((a[i], a[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    C.box_into(bm, (W + 0.012, D + 0.012, 0.018), (0, 0, 0.0), 4)                  # footing course
    slope = (D / 2 + over) / math.cos(pitch)
    for s in (-1, 1):                                                                # the two roof slabs
        centre = Vector((0, s * (D / 2 + over) / 2,
                         HW + rise - (D / 2 + over) * math.tan(pitch) / 2 + 0.006))
        C.box_into(bm, (W + 2 * over, slope, 0.01), centre, 1, Matrix.Rotation(-s * pitch, 4, 'X'))
    C.box_into(bm, (W + 2 * over + 0.004, 0.014, 0.012), (0, 0, HW + rise + 0.011), 2)  # ridge board
    C.box_into(bm, (0.034, 0.034, 0.13), (W / 2 - 0.045, 0.03, HW + 0.065), 4)          # chimney
    C.box_into(bm, (0.042, 0.042, 0.009), (W / 2 - 0.045, 0.03, HW + 0.134), 4)
    # front: door with lintel and step, a lit window with shutters, sill and lintel
    C.box_into(bm, (0.042, 0.008, 0.068), (0.035, -D / 2 - 0.002, 0.034), 2)
    C.box_into(bm, (0.056, 0.012, 0.009), (0.035, -D / 2 - 0.003, 0.073), 2)
    C.box_into(bm, (0.06, 0.03, 0.008), (0.035, -D / 2 - 0.016, 0.0), 4)
    C.box_into(bm, (0.026, 0.008, 0.024), (-0.045, -D / 2 - 0.002, 0.058), 3)
    C.box_into(bm, (0.036, 0.014, 0.006), (-0.045, -D / 2 - 0.004, 0.044), 2)
    C.box_into(bm, (0.036, 0.012, 0.007), (-0.045, -D / 2 - 0.003, 0.073), 2)
    for sx in (-1, 1):
        C.box_into(bm, (0.012, 0.005, 0.026), (-0.045 + sx * 0.022, -D / 2 - 0.006, 0.058), 2,
                   Matrix.Rotation(sx * 0.5, 4, 'Z'))
    C.box_into(bm, (0.008, 0.024, 0.022), (W / 2 + 0.002, -0.01, 0.06), 3)            # side window
    # the lean-to: a slate slab on two posts and a beam
    run, drop = 0.085, 0.03
    phi = math.atan2(drop, run)
    C.box_into(bm, (math.hypot(run, drop) + 0.012, D + 0.02, 0.008),
               (-W / 2 - run / 2, 0, 0.092 - drop / 2 + 0.005), 1, Matrix.Rotation(-phi, 4, 'Y'))
    for sy in (-1, 1):
        C.box_into(bm, (0.01, 0.01, 0.062), (-W / 2 - run + 0.006, sy * (D / 2 - 0.004), 0.031), 2)
    C.box_into(bm, (0.01, D + 0.004, 0.01), (-W / 2 - run + 0.006, 0, 0.062), 2)
    roofs = {f for f in bm.faces if f.material_index == 1}

    def col(co, n, f):
        lz = co.z - z
        if f.material_index == 0:
            stone = C.lerp((0.52, 0.49, 0.45), (0.80, 0.76, 0.70), 0.5 + 0.5 * noise.noise(co * 40))
            return C.lerp(stone, MOSS, 0.6 * C.smoothstep(0.03, 0.0, lz))
        if f in roofs:
            return C.lerp((0.38, 0.40, 0.44), (0.62, 0.64, 0.68), max(0.0, n.z))
        if f.material_index == 2:
            return C.lerp((0.36, 0.28, 0.21), (0.55, 0.45, 0.35), max(0.0, n.z))
        if f.material_index == 4:
            return C.lerp((0.42, 0.42, 0.43), (0.62, 0.61, 0.60), max(0.0, n.z))
        return (1.0, 1.0, 1.0)

    C.finish('cottage', bm, [m['walls'], m['roof'], m['planks'], m['window'], m['cut']], coll, at, rot, z, col,
             uv=7.0 / COTTAGE_SCALE, scale=COTTAGE_SCALE)
    spot = Matrix.Rotation(rot, 3, 'Z') @ (Vector((-W / 2 - 0.045, -0.035, 0)) * COTTAGE_SCALE)
    return Vector((at[0] + spot.x, at[1] + spot.y))


def scaffold(m, coll, at, rot, z):
    """Two storeys of poles, beams and plank decks against the quarry face, braced, with a ladder."""
    Wd, Dp, Ht, mid = 0.10, 0.07, 0.24, 0.11
    bm = bmesh.new()
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box_into(bm, (0.009, 0.009, Ht + 0.025), (sx * Wd / 2, sy * Dp / 2, (Ht + 0.025) / 2))
    for zz in (mid, Ht):
        for sy in (-1, 1):
            C.box_into(bm, (Wd + 0.02, 0.008, 0.008), (0, sy * Dp / 2, zz))
        for sx in (-1, 1):
            C.box_into(bm, (0.008, Dp + 0.02, 0.008), (sx * Wd / 2, 0, zz))
        for k in range(5):
            C.box_into(bm, (Wd + 0.03, 0.0125, 0.005), (0, -Dp / 2 + 0.006 + k * 0.0145, zz + 0.0065))
    for z0, z1, sgn in ((0.0, mid, 1), (mid, Ht, -1)):                       # cross braces, front
        length = math.hypot(Wd, z1 - z0)
        C.box_into(bm, (0.006, 0.006, length), (0, -Dp / 2 - 0.006, (z0 + z1) / 2), 0,
                   Matrix.Rotation(sgn * math.atan2(Wd, z1 - z0), 4, 'Y'))
    for sx in (-1, 1):                                                       # and the sides
        length = math.hypot(Dp, mid)
        C.box_into(bm, (0.006, 0.006, length), (sx * (Wd / 2 + 0.006), 0, mid / 2), 0,
                   Matrix.Rotation(sx * math.atan2(Dp, mid), 4, 'X'))
    # the ladder, leaning from the ground onto the lower deck's front beam
    foot, top = Vector((-Wd / 2 + 0.025, -Dp / 2 - 0.055, 0)), Vector((-Wd / 2 + 0.025, -Dp / 2 - 0.008, mid + 0.03))
    axis = top - foot
    tilt = axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
    for sx in (-1, 1):
        C.box_into(bm, (0.005, 0.005, axis.length), foot + axis / 2 + Vector((sx * 0.014, 0, 0)), 0, tilt)
    for k in range(5):
        p = foot + axis * ((k + 0.7) / 6)
        C.box_into(bm, (0.03, 0.004, 0.004), p, 0)
    C.finish('scaffold', bm, [m['planks']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.32, 0.25, 0.19), (0.55, 0.45, 0.34), max(0.0, n.z)), uv=9.0)
    return Ht


def workbench(m, coll, at, rot, z):
    bm = bmesh.new()
    C.box_into(bm, (0.08, 0.036, 0.008), (0, 0, 0.042))
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box_into(bm, (0.007, 0.007, 0.04), (sx * 0.034, sy * 0.012, 0.02))
    C.box_into(bm, (0.07, 0.006, 0.005), (0, 0, 0.014))
    C.box_into(bm, (0.016, 0.011, 0.011), (0.024, 0.004, 0.0515))           # mallet head
    C.box_into(bm, (0.03, 0.004, 0.004), (0.004, 0.004, 0.0485))            # and handle
    C.box_into(bm, (0.024, 0.003, 0.003), (-0.012, -0.010, 0.0475), 1)      # chisel
    C.box_into(bm, (0.022, 0.016, 0.012), (-0.024, 0.006, 0.052), 2)        # a block being dressed
    C.finish('workbench', bm, [m['planks'], m['iron'], m['cut']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.36, 0.28, 0.21), (0.58, 0.48, 0.37), max(0.0, n.z)) if f.material_index == 0
             else C.lerp((0.55, 0.55, 0.56), CUT_STONE, max(0.0, n.z)) if f.material_index == 2 else (1, 1, 1),
             uv=9.0)


def mine(m, coll, h, z0):
    """A drift mine in the flank of the left peak: a timbered portal, a short tunnel (dark rock,
    two more timber sets, a glowing work face at the back), rails out to the yard with an ore cart,
    a spoil heap, and a lantern on the portal. Marker empties tell the animation where the work
    face and the mouth are. Local frame: -y looks out of the mountain."""
    import bpy
    rot = math.atan2(MINE_N.x, -MINE_N.y)
    R3 = Matrix.Rotation(rot, 3, 'Z')
    W, H, D = MINE_W, MINE_H, MINE_D
    rng = C.rng_for(91)

    # the tunnel: an inward-facing box, rock inside; the work face at the back glows
    bm = bmesh.new()
    lo, hi = Vector((-W / 2, 0.0, 0.0)), Vector((W / 2, D, H))
    v = [bm.verts.new((x, y, z)) for z in (lo.z, hi.z) for y in (lo.y, hi.y) for x in (lo.x * 0.92, hi.x * 0.92)] 
    # v index: z*4 + y*2 + x ; floors wider than the roof would need more verts, so the walls lean in a touch
    for i in (4, 5, 6, 7):
        v[i].co.x *= 0.86
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 2, 6, 4), (1, 5, 7, 3), (2, 3, 7, 6)]     # floor, roof, walls, back
    for q in quads:
        bm.faces.new([v[i] for i in q])
    mid = Vector((0, D / 2, H / 2))
    for f in bm.faces:                                                              # seen from inside
        f.normal_update()
        if f.normal.dot(mid - f.calc_center_median()) < 0:
            f.normal_flip()
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3, use_grid_fill=True)
    for vert in bm.verts:                                                           # rough-hewn
        if 0.002 < vert.co.y < D - 0.002 and vert.co.z > 0.001:
            vert.co.x += rng.uniform(-0.003, 0.003)
            vert.co.z += rng.uniform(-0.002, 0.003) if vert.co.z > H * 0.5 else 0
    for f in bm.faces:
        c = f.calc_center_median()
        if c.y > D - 0.004 and c.z < H * 0.75:
            f.material_index = 1                                                    # the lit work face
    # timber sets: the portal (heavier, with a header board) and two inside
    for y, post, cap in ((-0.004, 0.008, 0.009), (0.03, 0.006, 0.007), (0.065, 0.006, 0.007)):
        for sx in (-1, 1):
            C.box_into(bm, (post, post, H), (sx * (W / 2 - post / 2 - 0.001), y, H / 2), 2,
                       Matrix.Rotation(sx * 0.07, 4, 'Y'))
        C.box_into(bm, (W + 0.016, cap, cap), (0, y, H + cap / 2 - 0.002), 2)
    C.box_into(bm, (W + 0.03, 0.004, 0.016), (0, -0.01, H + 0.016), 2)               # header board
    C.box_into(bm, (W + 0.02, 0.03, 0.004), (0, 0.004, H + 0.012), 2,
               Matrix.Rotation(-0.25, 4, 'X'))                                     # a little roof over it
    # rails and sleepers, from the work face out over the lip; outside they follow the ground
    outside = 0.21
    steps = 24
    for k in range(steps + 1):
        y = D - 0.006 - (D - 0.006 + outside) * k / steps
        w = Vector((MINE.x, MINE.y, 0)) + R3 @ Vector((0, y, 0))
        z = z0 if y > 0 else h(w.x, w.y)
        C.box_into(bm, (0.032, 0.007, 0.003), (0, y, z - z0 + 0.0015), 2,
                   Matrix.Rotation(rng.uniform(-0.06, 0.06), 4, 'Z'))
        if k < steps:
            y2 = D - 0.006 - (D - 0.006 + outside) * (k + 1) / steps
            w2 = Vector((MINE.x, MINE.y, 0)) + R3 @ Vector((0, y2, 0))
            z2 = z0 if y2 > 0 else h(w2.x, w2.y)
            dz = (z2 - z) / (y2 - y)
            for sx in (-1, 1):
                C.box_into(bm, (0.0022, abs(y2 - y) + 0.0006, 0.0028), (sx * 0.0095, (y + y2) / 2, (z + z2) / 2 - z0 + 0.0042),
                           3, Matrix.Rotation(math.atan(dz), 4, 'X'))
    # the ore cart, just out of the mouth
    cy = -0.07
    w = Vector((MINE.x, MINE.y, 0)) + R3 @ Vector((0, cy, 0))
    cz = h(w.x, w.y) - z0 + 0.006
    tub = C.box_into(bm, (0.026, 0.036, 0.018), (0, cy, cz + 0.014), 2)
    for vert in {vv for f in tub for vv in f.verts}:
        if vert.co.z > cz + 0.014:
            vert.co.x *= 1.15
            vert.co.y = cy + (vert.co.y - cy) * 1.12
    for by in (-0.012, 0.012):
        C.box_into(bm, (0.032, 0.003, 0.02), (0, cy + by, cz + 0.015), 3)          # iron bands
    for sx in (-1, 1):
        for by in (-0.011, 0.011):
            for f in C.cone_into(bm, 0.0045, 0.0045, 0.003, 10, at=(sx * 0.0095, cy + by, cz + 0.001),
                                 rot=Matrix.Rotation(math.pi / 2, 4, 'Y')):
                f.material_index = 3
    for k in range(9):                                                             # a heap of ore
        C.blob_into(bm, rng.uniform(0.004, 0.0065),
                    (rng.uniform(-0.009, 0.009), cy + rng.uniform(-0.013, 0.013), cz + 0.022 + rng.uniform(0, 0.004)),
                    k, rough=0.35, subdiv=1)
    # the spoil heap tipped beside the track
    for k in range(26):
        a, t = rng.uniform(0, 2 * math.pi), math.sqrt(rng.random())
        x, y = 0.055 + math.cos(a) * t * 0.04, -0.07 + math.sin(a) * t * 0.045
        ww = Vector((MINE.x, MINE.y, 0)) + R3 @ Vector((x, y, 0))
        C.blob_into(bm, rng.uniform(0.005, 0.009) * (1.2 - t * 0.6),
                    (x, y, h(ww.x, ww.y) - z0 + 0.012 * (1 - t) + 0.002), k + 40, rough=0.4, subdiv=1)

    def col(co, n, f):
        mi = f.material_index
        if mi == 1:
            return (1, 1, 1)
        lp = Matrix.Rotation(-rot, 3, 'Z') @ (co - Vector((MINE.x, MINE.y, z0)))
        deep = C.smoothstep(0.004, 0.03, lp.y)                                     # darker the further in
        if mi == 2:                                                                # timber
            c = C.lerp((0.26, 0.20, 0.15), (0.46, 0.37, 0.28), max(0.0, n.z))
            return C.lerp(c, tuple(v * 0.25 for v in c), deep if lp.z < H else 0.0)
        if mi == 3:
            return (1, 1, 1)
        if -0.001 < lp.y < D + 0.001 and abs(lp.x) < W:                           # inside: dark, soot near the roof
            return C.lerp((0.035, 0.03, 0.028), (0.015, 0.013, 0.012), C.smoothstep(0.02, 0.05, lp.z))
        return C.lerp((0.18, 0.17, 0.16), (0.36, 0.34, 0.31), 0.5 + 0.5 * noise.noise(co * 60))   # ore and spoil

    C.finish('mine', bm, [m['crag'], m['mine_glow'], m['planks'], m['iron']], coll, MINE, rot, z0, col, uv=12.0)

    # a lantern hung under the portal's roof, a warm light at the work face
    p = Vector((MINE.x, MINE.y, z0)) + R3 @ Vector((-W / 2 - 0.016, -0.012, H * 0.62))      # hung on the left post
    lantern(m, coll, p, energy=0.15, name='mine_lantern')
    for name, local, energy in (('mine_light', Vector((0, D * 0.2, H * 0.45)), 0.06),):
        light = bpy.data.lights.new(name, 'POINT')
        light.energy = energy
        light.color = (1.0, 0.55, 0.22)
        light.shadow_soft_size = 0.02
        lo = bpy.data.objects.new(name, light)
        lo.location = Vector((MINE.x, MINE.y, z0)) + R3 @ local
        coll.objects.link(lo)
    for name, local in (('mine_face', Vector((0.006, D - 0.008, H * 0.35))), ('mine_mouth', Vector((0, -0.004, H * 0.4)))):
        e = bpy.data.objects.new(name, None)
        e.location = Vector((MINE.x, MINE.y, z0)) + R3 @ local
        coll.objects.link(e)


def plank_stack(m, coll, at, rot, z, rng):
    bm = bmesh.new()
    for sx in (-1, 1):
        C.box_into(bm, (0.012, 0.06, 0.01), (sx * 0.04, 0, 0.005))           # bearers
    for k in range(6):
        C.box_into(bm, (0.13, 0.016, 0.005), (rng.uniform(-0.006, 0.006), -0.022 + (k % 3) * 0.022,
                                              0.0125 + (k // 3) * 0.0055), 0, Matrix.Rotation(rng.uniform(-0.05, 0.05), 4, 'Z'))
    C.finish('planks_stack', bm, [m['planks']], coll, at, rot, z,
             lambda co, n, f: C.lerp((0.40, 0.32, 0.24), (0.66, 0.55, 0.42), max(0.0, n.z)), uv=9.0)


# ---- The tile --------------------------------------------------------------------------------

def build(coll, seed=5):
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('quarry')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_quarry', hidden=True)
    face_t = Vector((-FACE_N.y, FACE_N.x))

    def path_d(x, y):
        return min(C.seg_dist((x, y), a, b) for a, b in PATH)

    def wob(x, y):
        return 0.03 * C.fbm(x, y, 5.0, 2, seed + 3)

    def is_mud(x, y):
        return (Vector((x, y)) - YARD).length < 0.24 + wob(x, y) or \
            path_d(x + 0.035 * C.fbm(x, y, 3.0, 2, seed + 5), y) < 0.026 + 0.3 * wob(x, y)

    def mountain_d(x, y):
        return min(math.hypot(x - px, y - py) / R for px, py, H, R, n in MOUNTAINS)

    def by_face(x, y, margin=0.1):
        rel = Vector((x, y)) - FACE_AT
        return abs(rel.dot(face_t)) < 0.17 and -0.1 < rel.dot(FACE_N) < margin

    def h0(x, y):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        lift = 0.0
        for px, py, H, R, n in MOUNTAINS:
            d = math.hypot(x - px, y - py)
            lift = max(lift, (0.03 + 0.10 * H) * C.smoothstep(R * 1.15, R * 0.35, d))
        flat = C.smoothstep(0.16, 0.30, (Vector((x, y)) - YARD).length)
        return (0.006 + 0.012 * C.fbm(x, y, 2.5, 3, seed) * flat + lift) * rim

    mine_t = Vector((-MINE_N.y, MINE_N.x))
    mine_z = h0(*MINE)

    def mine_rel(x, y):
        rel = Vector((x, y)) - MINE
        return rel.dot(MINE_N), rel.dot(mine_t)          # out of the mountain, across

    def h(x, y):
        # the mine's cutting: the slope is dug down to the tunnel floor round the mouth
        z = h0(x, y)
        a, b = mine_rel(x, y)
        w = C.smoothstep(0.06, 0.035, abs(b)) * C.smoothstep(-0.14, -0.11, a) * C.smoothstep(0.07, 0.0, a)
        return z + (min(z, mine_z) - z) * w

    def near_mine(x, y, r=0.0):
        a, b = mine_rel(x, y)
        return -0.12 < a < 0.26 + r and abs(b) < 0.09 + r

    def classify(x, y):
        if is_mud(x, y):
            return 2
        if mountain_d(x, y) < 0.98 or by_face(x, y):
            return 3
        return None

    def ground_col(co, n):
        x, y = co.x, co.y
        k = classify(x, y)
        if k == 2:
            return (0.56, 0.48, 0.41)
        if k == 3:
            return C.lerp((0.22, 0.23, 0.26), (0.38, 0.39, 0.42), 0.5 + 0.5 * C.fbm(x, y, 4, 2, seed + 2))
        return C.lerp((0.42, 0.52, 0.34), (0.62, 0.60, 0.44), 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 1))

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        moss = C.smoothstep(-0.08, -0.01, co.z) * 0.6
        rock_c = (0.40 + 0.25 * wet, 0.44 + 0.27 * wet, 0.52 + 0.30 * wet)
        return C.lerp(rock_c, (0.40, 0.52, 0.30), moss)

    C.plinth('quarry_ground', h, [m['grass'], m['cliff'], m['mud'], m['scree']], coll,
             classify=classify, colour_top=ground_col, colour_side=cliff_col, seed=seed)

    # the rock: nothing on the yard, the path, the cottage or in front of the quarry face
    def rock_ok(x, y, r):
        p = Vector((x, y))
        if (p - YARD).length < 0.30 + r or (p - COTTAGE).length < 0.23 + r or path_d(x, y) < 0.07 + r:
            return False
        a, b = mine_rel(x, y)
        if abs(b) < 0.042 + r * 0.8 and a > -0.125 - r * 0.6:                     # the cutting and the tunnel
            return False
        rel = p - FACE_AT
        return not (abs(rel.dot(face_t)) < 0.2 and rel.dot(FACE_N) > -0.16 - r * 0.5)

    # the rock hood over the tunnel: low, wide shards sitting on its roof and shoulders
    hood = []
    for a, b, r, ht, tp in ((-0.03, 0.0, 0.05, 0.05, 0.45), (-0.08, 0.012, 0.06, 0.09, 0.5),
                            (-0.04, -0.045, 0.04, 0.07, 0.5), (-0.04, 0.05, 0.04, 0.06, 0.5)):
        p = MINE + MINE_N * a + mine_t * b
        base = mine_z + (MINE_H + 0.004 if abs(b) < 0.03 else 0.0)
        hood.append(((p.x, p.y, base), r, ht, tp, (MINE_N.x * -0.01, MINE_N.y * -0.01)))
    crags(m, coll, h, rock_ok, rng, hood)
    mine(m, coll, h, mine_z)

    # the cottage, the lantern on its post, the workbench, flagstones before the door
    cot_rot = math.radians(12)
    lean_spot = cottage(m, coll, COTTAGE, cot_rot, h(*COTTAGE))
    lantern(m, coll, lantern_post(m, coll, (0.05, -0.15), math.radians(-150), h(0.05, -0.15)), energy=0.9)
    workbench(m, coll, (-0.20, -0.42), math.radians(8), h(-0.20, -0.42))
    barrel_p = barrel('barrel', m, protos)
    C.place(barrel_p, coll, (lean_spot.x, lean_spot.y, h(*lean_spot)), 0.4)
    C.place(barrel_p, coll, (lean_spot.x + 0.012, lean_spot.y + 0.045, h(*lean_spot)), 1.9)
    crate_p = crate('crate', m, protos)
    for x, y, dz, r in ((-0.27, -0.47, 0, 0.3), (-0.235, -0.495, 0, -0.2), (-0.255, -0.48, 0.035, 0.5)):
        C.place(crate_p, coll, (x, y, h(x, y) + dz), r)
    door = COTTAGE + Matrix.Rotation(cot_rot, 2) @ (Vector((0.035, -0.11)) * COTTAGE_SCALE)
    slab = block('flag', seed + 40, m, protos, size=(0.032, 0.024, 0.006))
    flags = [(slab, (door.x + dx, door.y + dy, h(door.x + dx, door.y + dy) - 0.002), rng.uniform(-0.4, 0.4), 1.0)
             for dx, dy in ((0.0, 0.0), (0.035, -0.012), (0.012, -0.035), (0.05, -0.045), (0.03, -0.07), (0.07, -0.08))]
    C.merge('flagstones', flags, coll)

    # the scaffold before the quarry face, planks for it, blocks on its deck
    sc_rot = math.atan2(FACE_N.x, -FACE_N.y)              # local -y (its ladder side) faces the yard
    deck = scaffold(m, coll, SCAFFOLD, sc_rot, h(*SCAFFOLD))
    plank_stack(m, coll, (0.36, -0.22), math.radians(-40), h(0.36, -0.22), rng)

    # cut stone: two stepped stacks, a few loose blocks, two up on the deck
    blocks = [block(f'block_{i}', seed + i, m, protos) for i in range(3)]
    items = pile(blocks, rng, Vector((-0.40, -0.50)), 0.25, [(3, 2), (2, 1), (1, 1)], h(-0.40, -0.50) - 0.002)
    items += pile(blocks, rng, Vector((0.14, -0.38)), -0.35, [(3, 2), (3, 1), (2, 1)], h(0.14, -0.38) - 0.002)
    for x, y, r in ((0.02, -0.46, 0.8), (0.26, -0.30, 1.3), (0.21, -0.16, 0.3), (-0.06, -0.52, 2.2)):
        items.append((blocks[rng.randrange(3)], (x, y, h(x, y) - 0.002), r, 1.0))
    on_deck = SCAFFOLD + Matrix.Rotation(sc_rot, 2) @ Vector((0.02, 0.005))
    items.append((blocks[0], (on_deck.x, on_deck.y, h(*SCAFFOLD) + deck + 0.009), sc_rot + 0.1, 0.9))
    C.merge('stone_blocks', items, coll)

    # boulders at the mountains' feet, rubble under the face
    bould = [boulder(f'boulder_{i}', seed + 20 + i, m, protos) for i in range(3)]

    def foot_ok(x, y, r):
        md = mountain_d(x, y)
        return (0.85 < md < 1.25 and C.hexdist(x, y) < 0.92 and not is_mud(x, y) and not near_mine(x, y, r)
                and (Vector((x, y)) - COTTAGE).length > 0.17 and (Vector((x, y)) - SCAFFOLD).length > 0.1)

    items = [(bould[i % 3], (x, y, h(x, y) - 0.01), rng.uniform(0, 6.28), r * 25)
             for i, (x, y, r) in enumerate(C.scatter_points(rng, 12, lambda g: g.uniform(0.03, 0.05), foot_ok))]
    for k in range(22):
        s = rng.uniform(-0.15, 0.15)
        p = FACE_AT + face_t * s + FACE_N * rng.uniform(0.005, 0.06)
        if (p - SCAFFOLD).length > 0.06:
            items.append((bould[k % 3], (p.x, p.y, h(p.x, p.y) - 0.006), rng.uniform(0, 6.28), rng.uniform(0.25, 0.5)))
    C.merge('boulders', items, coll)

    # the meadow: a few half-sunk boulders, pebbles everywhere, the barrow by the big stack
    def meadow_ok(x, y, r):
        return (C.hexdist(x, y) < 0.9 and not is_mud(x, y) and mountain_d(x, y) > 1.1
                and (Vector((x, y)) - COTTAGE).length > 0.2 and (Vector((x, y)) - Vector((0.14, -0.38))).length > 0.12
                and (Vector((x, y)) - Vector((-0.40, -0.50))).length > 0.12)

    items = [(bould[i % 3], (x, y, h(x, y) - 0.012), rng.uniform(0, 6.28), r * 18)
             for i, (x, y, r) in enumerate(C.scatter_points(rng, 7, lambda g: g.uniform(0.03, 0.045), meadow_ok))]
    items += [(bould[i % 3], (x, y, h(x, y) - 0.004), rng.uniform(0, 6.28), rng.uniform(0.12, 0.28))
              for i, (x, y, r) in enumerate(C.scatter_points(rng, 70, lambda g: 0.012,
                                                             lambda x, y, r: C.hexdist(x, y) < 0.93 and mountain_d(x, y) > 0.9
                                                             and not near_mine(x, y)))]
    C.merge('pebbles', items, coll)
    wheelbarrow(m, coll, (0.26, -0.42), math.radians(150), h(0.26, -0.42))

    # puddles in the yard (one under the lantern), grass on the meadow
    for x, y, r in ((-0.06, -0.26, 0.032), (0.04, -0.20, 0.024), (-0.02, -0.40, 0.026), (0.10, -0.26, 0.018)):
        puddle(m, coll, x, y, r, h(x, y), seed)

    def grass_ok(x, y, r):
        return (C.hexdist(x, y) < 0.94 and not is_mud(x, y) and mountain_d(x, y) > 0.95 and not by_face(x, y, 0.16)
                and not near_mine(x, y, r)
                and (Vector((x, y)) - COTTAGE).length > 0.16)

    tufts = [tuft(f'qtuft_{i}', seed + i, m, protos) for i in range(2)]
    pts = C.scatter_points(rng, 80, lambda g: 0.022, grass_ok)
    C.merge('grass', [(tufts[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.8, 1.3))
                      for i, (x, y, r) in enumerate(pts)], coll)
    lived_tiles.add('quarry', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
