"""The Clay pit tile (Clay) for the real-time board, after design_refs/board/tile_clay.jpg:
dark wet terracotta clay churned by the rain; hand-dug pits with cut walls, ledges and muddy
water at the bottom, ladders and shovels; wheel ruts holding rainwater curving up to an open
workshop (shingled gable roof on braced posts, plank walls, workbench, a lantern under the
eave); tall drying racks full of bricks, brick stacks on pallets under canvas, barrows,
barrels, crates and sacks, and a rail fence along both sides of the rim.
"""
import math

import bmesh
from mathutils import Matrix, Vector, noise

import common as C
import lived_tiles
from props import barrel, boulder, crate, fence, lantern, log, puddle, ring_into, sack, tuft, wheelbarrow

# pit lobes: centre, radii, rotation, depth, how far down the first ledge sits (0..1).
# Three lobes run together into the big pit on the left; the fourth is the pit on the right.
LOBES = [((-0.30, -0.10), (0.20, 0.15), math.radians(20), 0.10, 0.45),
         ((-0.20, -0.36), (0.17, 0.12), math.radians(-10), 0.13, 0.50),
         ((-0.47, -0.30), (0.10, 0.09), 0.0, 0.07, 0.60),
         ((0.13, -0.33), (0.15, 0.12), math.radians(25), 0.12, 0.40)]
SHED = Vector((0.32, 0.30))
SHED_ROT = math.radians(-20)
SHED_SCALE = 1.35
BRICK = (0.028, 0.014, 0.009)
TRACK = ((0.30, -0.72), (0.50, -0.25), (0.20, 0.12))      # quadratic bezier: rim -> shed
RUT = 0.028                                                # half the wheel gauge
KILN = Vector((0.49, -0.42))                         # the furnace
HEAP = Vector((0.31, -0.13))

CLAY_LO, CLAY_HI = (0.68, 0.24, 0.09), (0.86, 0.34, 0.13)
CUT = (0.95, 0.42, 0.16)


def mats():
    return {
        'clay': C.material('clay_mud', 'brown_mud_02', rough=0.78, normal=0.35, gain=0.5, grey=True),
        'wet': C.material('clay_wet', 'brown_mud_02', rough=0.3, normal=0.2, gain=0.5, grey=True),
        'cliff': C.material('cliff_rock', 'quarry_wall_02', rough=0.5, normal=1.0),
        'grass': C.material('grass_moss', 'aerial_grass_rock', rough=0.7, normal=0.6),
        'brick': C.material('brick', 'red_mud_stones', rough=0.7, normal=0.4, gain=0.7, grey=True),
        'tarp': C.material('tarp_canvas', rough=0.85),
        'cloth': C.material('sailcloth', rough=0.75),
        'water': C.material('pit_water', colour=(0.075, 0.038, 0.02), rough=0.04, vcol=False),
        'ripple': C.material('clay_ripple', colour=(0.16, 0.11, 0.08), rough=0.2, vcol=False),
        'rut': C.material('rut_water', colour=(0.055, 0.032, 0.018), rough=0.04, vcol=False),
        'puddle': C.material('mud_puddle', colour=(0.06, 0.035, 0.02), rough=0.03, vcol=False),
        'planks': C.material('planks_rough', 'old_planks_02', rough=0.68, normal=0.8),
        'roof': C.material('shingles_wood', 'old_planks_02', rough=0.62, normal=0.9),
        'crag': C.material('crag', 'rock_face', rough=0.45, normal=0.7, gain=0.55, grey=True),
        'plants': C.material('plants', rough=0.6),
        'lantern': C.material('lantern_glow', colour=(1.0, 0.62, 0.3), rough=0.4, vcol=False,
                              emission=(1.0, 0.55, 0.2), strength=14.0),
        'bark': C.material('bark_logs', 'bark_brown_02', rough=0.6, normal=1.0),
        'wood_end': C.material('wood_end', rough=0.6),
        'glow': C.material('furnace_glow', colour=(1.0, 0.45, 0.12), rough=0.5, vcol=False,
                           emission=(1.0, 0.40, 0.08), strength=9.0),
        'iron': C.material('iron', colour=(0.03, 0.03, 0.03), rough=0.35, metallic=0.8, vcol=False),
    }


def wood_col(lo=(0.34, 0.27, 0.20), hi=(0.58, 0.47, 0.36)):
    return lambda co, n, f: C.lerp(lo, hi, max(0.0, n.z)) if f.material_index == 0 else (1, 1, 1)


def bez(t):
    a, b, c = TRACK
    return Vector(tuple((1 - t) ** 2 * a[i] + 2 * (1 - t) * t * b[i] + t * t * c[i] for i in range(2)))


# ---- Bricks ----------------------------------------------------------------------------------

def brick(name, seed, m, coll):
    rng = C.rng_for(seed)
    bm = bmesh.new()
    C.box_into(bm, BRICK, (0, 0, BRICK[2] / 2))
    bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.0012, offset_type='OFFSET', segments=1, affect='EDGES',
                    clamp_overlap=True)
    for v in bm.verts:
        v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * 0.0005
    C.box_uv(bm, 20.0)
    bm.normal_update()
    tone = rng.uniform(0.8, 1.1)
    C.paint(bm, lambda co, n, f: tuple(c * tone for c in C.lerp((0.40, 0.13, 0.06), (0.68, 0.25, 0.12),
                                                                0.4 + 0.6 * max(0.0, n.z))))
    return C.mesh_object(name, bm, [m['brick']], coll, smooth=False)


def brick_stack(protos, rng, at, rot, z, along=3, across=6, layers=5):
    """Bricks laid in a stack, every other layer turned across (merge items)."""
    items = []
    R = Matrix.Rotation(rot, 3, 'Z')
    for lyr in range(layers):
        turned = lyr % 2 == 1
        nx, ny = (across, along) if turned else (along, across)
        sx, sy = (BRICK[1] + 0.002, BRICK[0] + 0.002) if turned else (BRICK[0] + 0.002, BRICK[1] + 0.002)
        for i in range(nx):
            for j in range(ny):
                p = R @ Vector(((i - (nx - 1) / 2) * sx, (j - (ny - 1) / 2) * sy, 0))
                items.append((protos[rng.randrange(len(protos))],
                              (at.x + p.x, at.y + p.y, z + lyr * (BRICK[2] + 0.0006)),
                              rot + (math.pi / 2 if turned else 0) + rng.uniform(-0.04, 0.04), 1.0))
    return items


def pallet(bm, at, rot, size=(0.10, 0.10)):
    R = Matrix.Rotation(rot, 4, 'Z')
    for k in range(5):                                                    # top slats
        y = -size[1] / 2 + (k + 0.5) * size[1] / 5
        C.box_into(bm, (size[0], size[1] / 5 - 0.004, 0.004), Vector(at) + (R @ Vector((0, y, 0.012))), 0, R)
    for y in (-size[1] / 2 + 0.006, 0.0, size[1] / 2 - 0.006):           # bearers
        C.box_into(bm, (size[0], 0.008, 0.01), Vector(at) + (R @ Vector((0, y, 0.005))), 0, R)
    return 0.014


def tarp(m, coll, at, rot, z_top, size, height, ground, seed, hang=(0.75, 0.25, 0.85, 0.3)):
    """Wet canvas thrown over a stack: sagging on top, falling straight down the sides in
    folds, further on some sides than others (hang: -x, +x, -y, +y as a share of [height])."""
    lx, ly = size
    ext = [hang[k] * height + 0.004 for k in range(4)]
    nx, ny = 22, 20
    bm = bmesh.new()
    grid = {}
    R = Matrix.Rotation(rot, 3, 'Z')
    u0, u1 = -lx / 2 - ext[0], lx / 2 + ext[1]
    v0, v1 = -ly / 2 - ext[2], ly / 2 + ext[3]
    for i in range(nx + 1):
        for j in range(ny + 1):
            u = u0 + (u1 - u0) * i / nx
            v = v0 + (v1 - v0) * j / ny
            ox, oy = max(0.0, abs(u) - lx / 2), max(0.0, abs(v) - ly / 2)
            pu = math.copysign(lx / 2 + 0.004 + ox * 0.12, u) if ox > 0 else u
            pv = math.copysign(ly / 2 + 0.004 + oy * 0.12, v) if oy > 0 else v
            sag = -0.004 * (1 - (2 * u / lx) ** 2) * (1 - (2 * v / ly) ** 2) if not (ox or oy) else 0.0
            fold = 0.004 * noise.noise(Vector((u * 55, v * 55, seed))) * min(1.0, (ox + oy) * 40)
            zz = z_top + 0.004 + sag - math.hypot(ox, oy) * 1.05
            p = R @ Vector((pu + (fold if oy else 0), pv + (fold if ox else 0), 0))
            x, y = at.x + p.x, at.y + p.y
            grid[i, j] = bm.verts.new((x, y, max(zz, ground(x, y) + 0.002)))
    for i in range(nx):
        for j in range(ny):
            bm.faces.new((grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1]))
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.03, 0.026, 0.015), (0.07, 0.06, 0.036),
                                        0.5 + 0.5 * noise.noise(co * 30 + Vector((seed, 0, 0)))))
    return C.mesh_object('tarp', bm, [m['tarp']], coll)


def drying_rack(bm, at, rot, z):
    """Four posts, three plank shelves and a top rail (bricks are added separately).
    Returns the shelf heights."""
    R = Matrix.Rotation(rot, 4, 'Z')
    base = Vector((at.x, at.y, z))
    W, D, H = 0.17, 0.05, 0.17
    for sx in (-1, 1):
        for sy in (-1, 1):
            C.box_into(bm, (0.009, 0.009, H), base + R @ Vector((sx * W / 2, sy * D / 2, H / 2)), 0, R)
        C.box_into(bm, (0.006, D, 0.006), base + R @ Vector((sx * W / 2, 0, 0.012)), 0, R)
    shelves = (0.035, 0.085, 0.135)
    for zz in shelves:
        C.box_into(bm, (W + 0.014, D, 0.005), base + R @ Vector((0, 0, zz)), 0, R)
    for sy in (-1, 1):
        C.box_into(bm, (W + 0.014, 0.008, 0.008), base + R @ Vector((0, sy * D / 2, H)), 0, R)
    C.box_into(bm, (0.005, 0.005, math.hypot(W, H) * 0.92), base + R @ Vector((0, D / 2 + 0.004, H / 2)), 0,
               R @ Matrix.Rotation(math.atan2(W, H), 4, 'Y'))                       # diagonal brace
    return [zz + 0.0025 for zz in shelves]


# ---- Tools, ladders, the workshop -----------------------------------------------------------

def tool_into(bm, kind, base, rot_z, tilt, lean_axis='X'):
    """A long-handled tool standing on [base] (x, y, z), leaning [tilt] radians:
    'shovel' (pointed blade), 'spade' (square blade) or 'fork' (three tines)."""
    T = Matrix.Translation(Vector(base)) @ Matrix.Rotation(rot_z, 4, 'Z') @ Matrix.Rotation(tilt, 4, lean_axis)
    parts = [((0.004, 0.004, 0.11), (0, 0, 0.08), 0), ((0.016, 0.004, 0.004), (0, 0, 0.135), 0)]
    if kind == 'fork':
        parts += [((0.003, 0.003, 0.028), (dx, 0, 0.014), 1) for dx in (-0.007, 0, 0.007)]
        parts += [((0.017, 0.003, 0.004), (0, 0, 0.029), 1)]
    else:
        w = 0.02 if kind == 'spade' else 0.017
        parts += [((w, 0.003, 0.026), (0, 0, 0.013), 1)]
    for size, at, mi in parts:
        C.box_into(bm, size, T @ Vector(at), mi, T.to_3x3().to_4x4())


def ladder_into(bm, foot, top, width=0.032, rungs=6):
    foot, top = Vector(foot), Vector(top)
    axis = top - foot
    tilt = axis.to_track_quat('Z', 'Y').to_matrix().to_4x4()
    side = (tilt.to_3x3() @ Vector((1, 0, 0))) * (width / 2)
    for s in (-1, 1):
        C.box_into(bm, (0.006, 0.006, axis.length + 0.02), foot + axis / 2 + side * s, 0, tilt)
    for k in range(rungs):
        C.box_into(bm, (width, 0.005, 0.005), foot + axis * ((k + 0.7) / (rungs + 0.5)), 0, tilt)


def workshop(m, coll, at, rot, z):
    """An open-fronted workshop facing local -y: six braced posts, a gable roof of single
    shingles over a dark underlay, plank walls behind and part-way along the sides, a
    workbench with brick moulds. Returns the lantern spot under the front eave."""
    rng = C.rng_for(41)
    W, D, eave, pitch = 0.30, 0.20, 0.15, math.radians(30)
    rise = (D / 2) * math.tan(pitch)
    over = 0.03
    bm = bmesh.new()
    for x in (-W / 2, 0.0, W / 2):
        for y in (-D / 2, D / 2):
            C.box_into(bm, (0.014, 0.014, eave), (x, y, eave / 2))
        C.box_into(bm, (0.012, D + 0.03, 0.012), (x, 0, eave - 0.004))                    # tie beams
        C.box_into(bm, (0.01, 0.01, rise), (x, 0, eave + rise / 2))                       # king posts
    for y in (-D / 2, D / 2):
        C.box_into(bm, (W + 0.03, 0.012, 0.014), (0, y, eave + 0.004))                    # eave beams
    C.box_into(bm, (W + 2 * over, 0.012, 0.012), (0, 0, eave + rise + 0.004))             # ridge beam
    for x in (-W / 2, 0.0, W / 2):                                                        # knee braces
        for sx in (-1, 1):
            if abs(x + sx * 0.03) > W / 2 + 0.001:
                continue
            for y in (-D / 2, D / 2):
                C.box_into(bm, (0.006, 0.007, 0.05), (x + sx * 0.016, y, eave - 0.02), 0,
                           Matrix.Rotation(sx * math.radians(45), 4, 'Y'))

    # the roof: a dark underlay, then courses of single shingles, butts lifted
    slope = (D / 2 + over) / math.cos(pitch)
    span = W + 2 * over
    for s in (-1, 1):
        dn = Vector((0, s * math.cos(pitch), -math.sin(pitch)))
        nr = Vector((0, s * math.sin(pitch), math.cos(pitch)))
        centre = Vector((0, s * (D / 2 + over) / 2, eave + rise - (D / 2 + over) * math.tan(pitch) / 2 + 0.01))
        C.box_into(bm, (span, slope, 0.008), centre, 1, Matrix.Rotation(-s * pitch, 4, 'X'))
        ridge = centre - dn * (slope / 2) + nr * 0.006
        rows = 7
        step = slope / rows
        for k in range(rows):
            dist = slope - (k + 0.5) * step
            n_sh = 12
            wsh = span / n_sh
            for i in range(n_sh + 1):
                x = -span / 2 + (i + (0.5 if k % 2 else 0.0)) * wsh
                lo, hi = max(-span / 2, x - wsh / 2), min(span / 2, x + wsh / 2)
                if hi - lo < 0.006 or rng.random() < 0.04:                               # edge, or a lost shingle
                    continue
                p = ridge + dn * (dist + rng.uniform(-0.002, 0.002)) + nr * (0.002 * k / rows)
                p.x = (lo + hi) / 2
                C.box_into(bm, (hi - lo - 0.0018, step * 1.45, 0.0035), p, 1,
                           Matrix.Rotation(-s * (pitch - 0.07), 4, 'X')
                           @ Matrix.Rotation(rng.uniform(-0.05, 0.05), 4, 'Z'))
    C.box_into(bm, (span + 0.01, 0.026, 0.008), (0, 0, eave + rise + 0.016), 1)          # ridge cap

    # plank walls: full height behind, waist high along the sides, a few boards short
    x = -W / 2
    while x < W / 2 - 0.005:
        hgt = eave - rng.uniform(0.0, 0.012)
        C.box_into(bm, (0.017, 0.007, hgt), (x + 0.009, D / 2 + 0.002, hgt / 2))
        x += 0.019
    for sx in (-1, 1):
        y = -D * 0.25
        while y < D / 2 - 0.005:
            hgt = 0.085 - rng.uniform(0.0, 0.015)
            C.box_into(bm, (0.007, 0.017, hgt), (sx * (W / 2 + 0.002), y + 0.009, hgt / 2))
            y += 0.019
        C.box_into(bm, (0.008, D * 0.75 + 0.01, 0.008), (sx * (W / 2 + 0.006), D * 0.125, 0.07))

    # the workbench, brick moulds, a shelf of pots, a saw
    C.box_into(bm, (0.16, 0.045, 0.008), (0.04, D / 2 - 0.03, 0.055))
    for sx in (-1, 1):
        C.box_into(bm, (0.008, 0.035, 0.055), (0.04 + sx * 0.07, D / 2 - 0.03, 0.0275))
    for k in range(3):
        C.box_into(bm, (0.034, 0.02, 0.012), (0.0 + k * 0.038, D / 2 - 0.032, 0.065 + (k == 1) * 0.012))
    C.box_into(bm, (0.12, 0.022, 0.005), (-0.07, D / 2 - 0.013, 0.105))
    C.box_into(bm, (0.045, 0.003, 0.014), (0.08, D / 2 - 0.004, 0.10), 2)
    roofs = {f for f in bm.faces if f.material_index == 1}

    def col(co, n, f):
        if f in roofs:
            t = 0.5 + 0.5 * noise.noise(f.calc_center_median() * 90)
            return C.lerp((0.22, 0.16, 0.11), (0.56, 0.44, 0.32), 0.2 + 0.35 * max(0.0, n.z) + 0.45 * t)
        if f.material_index == 2:
            return (1, 1, 1)
        return C.lerp((0.32, 0.25, 0.19), (0.58, 0.47, 0.36), max(0.0, n.z))

    C.finish('workshop', bm, [m['planks'], m['roof'], m['iron']], coll, at, rot, z, col, uv=7.0 / SHED_SCALE,
             scale=SHED_SCALE)
    p = Matrix.Rotation(rot, 3, 'Z') @ (Vector((-0.07, -D / 2 - 0.004, eave - 0.035)) * SHED_SCALE)
    return (at[0] + p.x, at[1] + p.y, z + p.z)


def bucket(name, m, coll):
    bm = bmesh.new()
    body = C.cone_into(bm, 0.011, 0.014, 0.022, 10)
    bmesh.ops.delete(bm, geom=[f for f in body if f.normal.z > 0.9 and f.calc_center_median().z > 0.02],
                     context='FACES_ONLY')
    for zz in (0.004, 0.016):
        for f in C.cone_into(bm, 0.0125 + zz * 0.13, 0.0128 + zz * 0.13, 0.002, 10, at=(0, 0, zz), cap=False):
            f.material_index = 1
    C.box_uv(bm, 12.0)
    bm.normal_update()
    C.paint(bm, wood_col())
    return C.mesh_object(name, bm, [m['planks'], m['iron']], coll)


def clod(name, seed, m, coll):
    bm = bmesh.new()
    C.blob_into(bm, 0.007, (0, 0, 0.003), seed, squash=0.7, rough=0.45, subdiv=1)
    C.box_uv(bm, 10.0)
    bm.normal_update()
    C.paint(bm, lambda co, n, f: C.lerp((0.55, 0.26, 0.15), (0.86, 0.45, 0.27), max(0.0, n.z)))
    return C.mesh_object(name, bm, [m['clay']], coll, smooth=False)


def furnace(m, coll, at, rot, z, protos):
    """A brick firing furnace: a block of brick courses with an arched stoking mouth at the front
    (coals glowing inside, embers spilled on the stone hearth), a fire port open in its top so the
    fire shows from above, a tall square chimney at the back, firewood, a poker and a charcoal
    heap. Marker empties (furnace_mouth, furnace_port, chimney_top) place the live flames,
    sparks and smoke. Local frame: -y is the front."""
    import bpy
    rng = C.rng_for(77)
    W, D, HB = 0.13, 0.11, 0.077                      # body width, depth, height
    CH = 0.215                                        # chimney top
    HW, SPRING, RA = 0.021, 0.024, 0.021             # mouth half width, where the arch springs, its radius
    PORT, PR = Vector((-0.012, 0.004)), 0.019        # the fire port in the top
    CHIM = Vector((0.034, D / 2 - 0.02))
    L, T, Hh = BRICK[0], 0.015, 0.0096
    bm = bmesh.new()

    def in_mouth(x, zc, pad=0.0):
        return (abs(x) < HW + pad and zc < SPRING) or math.hypot(x, zc - SPRING) < RA + pad

    def run(p0, p1, zc, k, skip):
        d = p1 - p0
        n = max(1, round(d.length / L))
        step = d.length / n
        ang = math.atan2(d.y, d.x)
        for i in range(n + (1 if k % 2 else 0)):
            s = (i + (0.0 if k % 2 else 0.5)) * step
            s = min(max(s, step * 0.25), d.length - step * 0.25)
            c = p0 + d.normalized() * s
            if skip(c, zc):
                continue
            ln = step * (0.5 if k % 2 and (i == 0 or i == n) else 1.0) - 0.0012
            C.box_into(bm, (ln, T, Hh - 0.0007), (c.x, c.y, zc), 0, Matrix.Rotation(ang, 4, 'Z')
                       @ Matrix.Rotation(rng.uniform(-0.015, 0.015), 4, 'Y'))

    k = 0
    while 0.0048 + k * Hh < HB:
        zc = 0.0048 + k * Hh
        fl, fr, bl, br = Vector((-W / 2, -D / 2)), Vector((W / 2, -D / 2)), Vector((-W / 2, D / 2)), Vector((W / 2, D / 2))
        run(fl, fr, zc, k, lambda c, zz: c.y < -D / 2 + 0.001 and in_mouth(c.x, zz, 0.012))
        run(br, bl, zc, k, lambda c, zz: False)
        run(bl, fl, zc, k + 1, lambda c, zz: False)
        run(fr, br, zc, k + 1, lambda c, zz: False)
        k += 1
    for i in range(9):                                                   # the arch's voussoirs
        a = math.pi * (0.06 + 0.88 * i / 8)
        C.box_into(bm, (0.0085, T + 0.002, 0.014), (-math.cos(a) * (RA + 0.006), -D / 2, SPRING + math.sin(a) * (RA + 0.006)),
                   0, Matrix.Rotation(-(a - math.pi / 2), 4, 'Y'))
    # the top: a course of bricks laid flat, leaving the round fire port open
    for i in range(-3, 4):
        for j in range(-4, 5):
            x, y = i * 0.0185 + (0.009 if j % 2 else 0), j * 0.0125
            if abs(x) > W / 2 - 0.006 or abs(y) > D / 2 - 0.004 or (Vector((x, y)) - PORT).length < PR + 0.006:
                continue
            C.box_into(bm, (0.0175, 0.0115, 0.0085), (x, y, HB + 0.004), 0,
                       Matrix.Rotation(rng.uniform(-0.04, 0.04), 4, 'Z'))
    for i in range(10):                                                  # a ring of bricks on edge round the port
        a = i / 10 * 2 * math.pi
        C.box_into(bm, (0.012, 0.006, 0.012), (PORT.x + math.cos(a) * (PR + 0.004), PORT.y + math.sin(a) * (PR + 0.004), HB + 0.012),
                   0, Matrix.Rotation(a + math.pi / 2, 4, 'Z'))
    # the chimney, courses turned each layer, a wider course at the top
    k = 0
    while HB + 0.0048 + k * Hh < CH:
        zc = HB + 0.0088 + k * Hh
        top = zc > CH - 0.012
        wd = 0.042 if top else 0.036
        for side in range(4):
            a = side * math.pi / 2 + (math.pi / 2 if k % 2 else 0)
            off = Matrix.Rotation(a, 3, 'Z') @ Vector((0, wd / 2 - 0.005, 0))
            C.box_into(bm, (wd - 0.0012, 0.01, Hh - 0.0007), (CHIM.x + off.x, CHIM.y + off.y, zc), 0,
                       Matrix.Rotation(a, 4, 'Z'))
        k += 1
    # the inside: a dark firebox (and flue) the bricks are laid round
    core = C.box_into(bm, (W - 2 * T + 0.004, D - 2 * T + 0.004, HB + 0.002), (0, 0, HB / 2), 1)
    core += C.box_into(bm, (0.02, 0.02, CH - HB), (CHIM.x, CHIM.y, (CH + HB) / 2 - 0.004), 1)
    core_set = set(core)
    for f in core:
        f.normal_flip()                                                  # seen from inside, through the mouth and port
    # the coal bed inside and embers spilled out on the hearth
    for kk in range(46):
        x, y = rng.uniform(-W / 2 + T + 0.006, W / 2 - T - 0.006), rng.uniform(-D / 2 + 0.004, D / 2 - T - 0.006)
        glow = rng.random() < 0.6
        for f in C.blob_into(bm, rng.uniform(0.005, 0.009), (x, y, 0.004 + rng.uniform(0, 0.006)), kk, rough=0.35, subdiv=1):
            f.material_index = 2 if glow else 1
    for kk in range(7):
        x, y = rng.uniform(-0.03, 0.03), -D / 2 - rng.uniform(0.008, 0.034)
        for f in C.blob_into(bm, rng.uniform(0.003, 0.005), (x, y, 0.004), kk + 60, rough=0.35, subdiv=1):
            f.material_index = 2 if kk % 3 else 1
    # the hearth: flat stones before the mouth
    for kk, (x, y) in enumerate(((-0.026, -0.068), (0.008, -0.066), (0.036, -0.07), (-0.012, -0.088), (0.022, -0.09))):
        C.box_into(bm, (0.032, 0.02, 0.004), (x, y, 0.001), 3, Matrix.Rotation(rng.uniform(-0.25, 0.25), 4, 'Z'))
    # a poker leaning by the mouth
    C.box_into(bm, (0.0022, 0.0022, 0.085), (-0.045, -D / 2 - 0.012, 0.04), 4,
               Matrix.Rotation(-0.22, 4, 'Y') @ Matrix.Rotation(0.25, 4, 'X'))

    def col(co, n, f):
        mi = f.material_index
        if mi in (2, 4):
            return (1, 1, 1)
        if f in core_set or mi == 1:
            return (0.025, 0.016, 0.012)
        lp = Matrix.Rotation(-rot, 3, 'Z') @ (co - Vector((at.x, at.y, z)))
        if mi == 3:
            return C.lerp((0.10, 0.09, 0.08), (0.20, 0.18, 0.16), 0.5 + 0.5 * noise.noise(co * 80))
        c = C.lerp((0.36, 0.12, 0.05), (0.66, 0.25, 0.11), 0.5 + 0.5 * noise.noise(f.calc_center_median() * 140))
        soot = 0.0
        if lp.y < -D / 2 + 0.004:                                        # licked black over the mouth
            soot = C.smoothstep(0.045, 0.02, abs(lp.x)) * C.smoothstep(SPRING, SPRING + 0.02, lp.z)
        soot = max(soot, C.smoothstep(PR + 0.02, PR, (Vector((lp.x, lp.y)) - PORT).length) * C.smoothstep(HB - 0.005, HB + 0.008, lp.z))
        soot = max(soot, C.smoothstep(CH - 0.05, CH, lp.z))
        return C.lerp(c, (0.05, 0.04, 0.035), 0.85 * soot)

    obj = C.finish('furnace', bm, [m['brick'], m['brick'], m['glow'], m['crag'], m['iron']], coll, at, rot, z, col, uv=20.0)
    R3 = Matrix.Rotation(rot, 3, 'Z')
    base = Vector((at.x, at.y, z))
    light = bpy.data.lights.new('furnace_light', 'POINT')
    light.energy = 0.7
    light.color = (1.0, 0.45, 0.15)
    light.shadow_soft_size = 0.02
    lo = bpy.data.objects.new('furnace_light', light)
    lo.location = base + R3 @ Vector((0, -D / 2 - 0.055, 0.02))
    coll.objects.link(lo)
    for name, local in (('furnace_mouth', Vector((0, -D / 2 + 0.006, 0.012))),
                        ('furnace_port', Vector((PORT.x, PORT.y, HB + 0.006))),
                        ('chimney_top', Vector((CHIM.x, CHIM.y, CH + 0.004)))):
        e = bpy.data.objects.new(name, None)
        e.location = base + R3 @ local
        coll.objects.link(e)

    # firewood stacked on the right, a charcoal heap on the left
    logs = [log(f'furnace_log_{i}', m, protos, r=0.008, length=0.075) for i in range(2)]
    items = []
    for j, (dx, dz) in enumerate(((-0.0085, 0), (0.0085, 0), (0.0255, 0), (0.0, 0.014), (0.017, 0.014), (0.0085, 0.028))):
        p = base + R3 @ Vector((W / 2 + 0.028 + dx, -0.01, 0))
        items.append((logs[j % 2], (p.x, p.y, z + dz - 0.002), rot + math.pi / 2 + rng.uniform(-0.08, 0.08), 1.0))
    C.merge('firewood', items, coll)
    bm = bmesh.new()
    for kk in range(30):
        a, t = rng.uniform(0, 2 * math.pi), math.sqrt(rng.random())
        C.blob_into(bm, rng.uniform(0.004, 0.007), (-W / 2 - 0.03 + math.cos(a) * t * 0.026, -0.02 + math.sin(a) * t * 0.026,
                                                    0.002 + 0.014 * (1 - t)), kk + 90, rough=0.4, subdiv=1)
    C.finish('charcoal', bm, [m['crag']], coll, at, rot, z, lambda co, n, f: (0.05, 0.048, 0.046), uv=20.0)
    return obj


# ---- The tile --------------------------------------------------------------------------------

def build(coll, seed=3):
    m = mats()
    rng = C.rng_for(seed)
    lived_tiles.reserve('clay')                          # everyday-life props: spots kept clear
    protos = C.collection('protos_clay', hidden=True)

    track = [bez(k / 16) for k in range(17)]

    def track_d(x, y):
        return min(C.seg_dist((x, y), a, b) for a, b in zip(track, track[1:]))

    def lobe_t(x, y, lobe):
        (cx, cy), (rx, ry), rot, depth, ledge = lobe
        dx, dy = x - cx, y - cy
        cs, sn = math.cos(-rot), math.sin(-rot)
        lx, ly = dx * cs - dy * sn, dx * sn + dy * cs
        return math.hypot(lx / rx, ly / ry) * (1 + 0.16 * C.fbm(x, y, 3.0, 3, seed + 11)
                                                + 0.035 * C.fbm(x, y, 14.0, 2, seed + 12))

    def pit(x, y):
        """(depth below ground, 0..1 how far down)."""
        best = (0.0, 0.0)
        for lobe in LOBES:
            t = lobe_t(x, y, lobe)
            if t > 1.05:
                continue
            L = lobe[4]
            prof = (L * C.smoothstep(1.0, 0.9, t) + 0.1 * C.smoothstep(0.9, 0.68, t)
                    + (0.9 - L) * C.smoothstep(0.68, 0.58, t))
            if lobe[3] * prof > best[0]:
                best = (lobe[3] * prof, prof)
        return best

    def lip(x, y):
        """The dug earth heaped round the pits."""
        return max(0.012 * math.exp(-((lobe_t(x, y, lobe) - 1.15) / 0.12) ** 2) for lobe in LOBES)

    def h(x, y):
        rim = 1 - C.smoothstep(0.72, 0.97, C.hexdist(x, y) / C.TOP_R)
        rut = -0.006 * (1 - C.smoothstep(0.003, 0.011, abs(track_d(x, y) - RUT)))
        heap = 0.034 * math.exp(-((x - HEAP.x) ** 2 + (y - HEAP.y) ** 2) / 0.055 ** 2) * (1 + 0.25 * C.fbm(x, y, 9.0, 2, seed + 5))
        ground = (0.008 + 0.007 * C.fbm(x, y, 3.0, 3, seed) + lip(x, y) + rut + heap) * rim
        return ground - pit(x, y)[0]

    def classify(x, y):
        d, prof = pit(x, y)
        if prof > 0.97:
            return 2
        if d == 0 and C.hexdist(x, y) > 0.9 and C.fbm(x, y, 3.5, 2, seed + 4) > 0.2:
            return 3
        return None

    puddles = [(0.02, 0.10, 0.03), (0.12, 0.04, 0.022), (0.30, -0.58, 0.02), (0.44, -0.30, 0.018),
               (-0.04, 0.24, 0.02), (0.20, -0.08, 0.025), (0.56, 0.10, 0.018), (-0.58, 0.02, 0.02)]

    def ground_col(co, n):
        x, y = co.x, co.y
        d, prof = pit(x, y)
        if classify(x, y) == 3:
            return C.lerp((0.36, 0.40, 0.26), (0.52, 0.50, 0.36), 0.5 + 0.5 * C.fbm(x, y, 3.0, 3, seed + 1))
        c = C.lerp(CLAY_LO, CLAY_HI, 0.5 + 0.5 * C.fbm(x, y, 2.5, 3, seed + 2))
        c = C.lerp(c, CUT, 0.8 * (1 - C.smoothstep(0.4, 0.85, n.z)))                 # fresh cut walls
        c = C.lerp(c, tuple(v * 0.7 for v in c), prof)                                # wet pit bottoms
        wet = 1 - C.smoothstep(0.006, 0.05, abs(track_d(x, y) - RUT))
        for px, py, r in puddles:
            wet = max(wet, 1 - C.smoothstep(r, r * 1.9, math.hypot(x - px, y - py)))
        c = C.lerp(c, tuple(v * 0.72 for v in c), wet)
        return C.lerp(c, (0.42, 0.33, 0.28), C.smoothstep(0.9, 0.98, C.hexdist(x, y)))   # rock at the rim

    def cliff_col(co, n):
        wet = C.smoothstep(C.SEA - 0.04, 0.0, co.z)
        rust = C.smoothstep(-0.12, -0.01, co.z) * 0.55                # clay washed down the block
        rock_c = (0.40 + 0.25 * wet, 0.42 + 0.26 * wet, 0.48 + 0.28 * wet)
        return C.lerp(rock_c, (0.55, 0.30, 0.20), rust)

    C.plinth('clay_ground', h, [m['clay'], m['cliff'], m['wet'], m['grass']], coll,
             classify=classify, colour_top=ground_col, colour_side=cliff_col, seed=seed, cuts=64, top_uv=2.2)

    # muddy water in the bottom of each lobe, rain rings on it
    rings = bmesh.new()
    for idx, lobe in enumerate(LOBES):
        (cx, cy), (rx, ry), rot, depth, _ = lobe
        level = h(cx, cy) + 0.016
        n = 26
        r = max(rx, ry) * 0.75
        bm = bmesh.new()
        grid = {}
        for i in range(n + 1):
            for j in range(n + 1):
                x, y = cx + (i / n - 0.5) * 2 * r, cy + (j / n - 0.5) * 2 * r
                grid[i, j] = bm.verts.new((x, y, level))
        for i in range(n):
            for j in range(n):
                q = (grid[i, j], grid[i + 1, j], grid[i + 1, j + 1], grid[i, j + 1])
                if (all(lobe_t(v.co.x, v.co.y, lobe) < 0.75 for v in q)
                        and min(h(v.co.x, v.co.y) for v in q) < level - 0.001):
                    bm.faces.new(q)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
        if bm.faces:
            C.mesh_object(f'pit_water_{idx}', bm, [m['water']], coll, smooth=False)
        else:
            bm.free()
        for _ in range(5):
            a, rr = rng.uniform(0, 6.28), rng.uniform(0, 0.4)
            x, y = cx + math.cos(a) * rx * rr, cy + math.sin(a) * ry * rr
            if h(x, y) < level - 0.002:
                ring_into(rings, (x, y, level + 0.0005), rng.uniform(0.006, 0.016), 0.0012)
    C.mesh_object('pit_ripples', rings, [m['ripple']], coll, smooth=False)

    # rainwater lying in the wheel ruts: ribbons that follow the curve
    bm = bmesh.new()
    for s in (-1, 1):
        run = []
        for k in range(1, 97):
            t = k / 100
            p, q = bez(t), bez(t + 0.01)
            tan = (q - p).normalized()
            nrm = Vector((-tan.y, tan.x))
            if noise.noise(Vector((t * 5, s * 3.1, 0.7))) > -0.3 and C.hexdist(p.x, p.y) < 0.9:
                c = p + nrm * (s * RUT)
                pair = []
                for side in (-1, 1):
                    e = c + nrm * (side * 0.006)
                    pair.append(bm.verts.new((e.x, e.y, h(e.x, e.y) + 0.0012)))
                if run:
                    bm.faces.new((run[-1][0], run[-1][1], pair[1], pair[0]))
                run.append(pair)
            else:
                run = []
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    C.mesh_object('rut_water', bm, [m['rut']], coll, smooth=True)

    # the workshop and its yard
    def S(dx, dy):
        p = SHED + Matrix.Rotation(SHED_ROT, 2) @ (Vector((dx, dy)) * SHED_SCALE)
        return p.x, p.y

    lantern(m, coll, workshop(m, coll, SHED, SHED_ROT, h(*SHED)), energy=0.9)
    barrel_p = barrel('barrel', m, protos)
    for (dx, dy), r in (((-0.19, -0.09), 0.3), ((-0.215, -0.04), 1.2), ((-0.06, 0.05), 0.5)):
        x, y = S(dx, dy)
        C.place(barrel_p, coll, (x, y, h(x, y)), r)
    bucket_p = bucket('bucket', m, protos)
    for dx, dy in ((-0.15, -0.13), (-0.12, -0.11), (0.06, -0.02)):
        x, y = S(dx, dy)
        C.place(bucket_p, coll, (x, y, h(x, y)), rng.uniform(0, 6.28))
    crate_p = crate('crate', m, protos)
    for dx, dy, dz, r in ((0.21, -0.10, 0, 0.1), (0.215, -0.06, 0, -0.1), (0.21, -0.08, 0.035, 0.25),
                          (0.215, 0.0, 0, 0.0)):
        x, y = S(dx, dy)
        C.place(crate_p, coll, (x, y, h(x, y) + dz), SHED_ROT + r)
    sacks = [sack(f'sack_{i}', seed + i, m, protos, tone=0.14) for i in range(2)]
    for i, (dx, dy) in enumerate(((0.17, -0.15), (0.20, -0.165))):
        x, y = S(dx, dy)
        C.place(sacks[i], coll, (x, y, h(x, y)), rng.uniform(0, 6.28))
    wheelbarrow(m, coll, (0.52, -0.06), math.radians(205), h(0.52, -0.06))
    wheelbarrow(m, coll, (-0.53, 0.27), math.radians(-35), h(-0.53, 0.27))
    furnace(m, coll, KILN, math.radians(-30), h(*KILN) - 0.004, protos)

    # tools, ladders, boards
    bm = bmesh.new()
    for dx, kind, tilt in ((-0.11, 'shovel', -0.22), (-0.085, 'fork', -0.18), (0.13, 'spade', -0.2)):
        x, y = S(dx, -0.112)
        tool_into(bm, kind, (x, y, h(x, y)), SHED_ROT, tilt)
    for (x, y), kind, rz, tilt in (((-0.55, -0.13), 'shovel', 0.6, 0.28), ((0.02, -0.19), 'spade', -0.4, 0.2),
                                   ((HEAP.x + 0.01, HEAP.y - 0.005), 'shovel', 2.2, 0.3)):
        tool_into(bm, kind, (x, y, h(x, y) - 0.022), rz, tilt)
    for (cx, cy), (fx, fy), (tx, ty) in (((-0.30, -0.10), (0.02, 0.055), (0.04, 0.17)),
                                         ((-0.20, -0.36), (-0.02, -0.045), (-0.05, -0.15)),
                                         ((0.13, -0.33), (0.04, 0.045), (0.08, 0.15))):
        f = (cx + fx, cy + fy)
        t = (cx + tx, cy + ty)
        ladder_into(bm, (*f, h(*f) - 0.004), (*t, h(*t) + 0.018))
    for x, y, r, dz in ((-0.30, -0.60, 0.35, 0), (-0.26, -0.62, 0.22, 0), (-0.28, -0.605, 0.5, 0.005),
                        (0.58, -0.22, 1.35, 0), (0.60, -0.25, 1.45, 0), (0.59, -0.235, 1.4, 0.006)):
        C.box_into(bm, (0.13, 0.019, 0.005), (x, y, h(x, y) + 0.003 + dz), 0, Matrix.Rotation(r, 4, 'Z'))
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, wood_col((0.22, 0.17, 0.12), (0.38, 0.30, 0.22)))
    C.mesh_object('tools', bm, [m['planks'], m['iron']], coll, smooth=False)

    # bricks: two tall drying racks, stacks on pallets (two under canvas), a few dropped
    bricks = [brick(f'brick_{i}', seed + i, m, protos) for i in range(3)]
    items = []
    bm = bmesh.new()
    for (x, y), r in (((-0.35, 0.44), math.radians(-8)), ((-0.155, 0.475), math.radians(-4))):
        R = Matrix.Rotation(r, 3, 'Z')
        for zz in drying_rack(bm, Vector((x, y)), r, h(x, y)):
            for k in range(5):
                for row in (-0.009, 0.009):
                    for lyr in range(2):
                        if lyr and rng.random() < 0.3:
                            continue
                        p = R @ Vector(((k - 2) * 0.031 + rng.uniform(-0.002, 0.002), row, 0))
                        items.append((bricks[rng.randrange(3)], (x + p.x, y + p.y, h(x, y) + zz + lyr * 0.0096),
                                      r + rng.uniform(-0.05, 0.05), 1.0))
    stacks = [((-0.24, 0.22), 0.35, 5, (0.75, 0.2, 0.85, 0.25)), ((0.04, 0.40), -0.15, 5, (0.3, 0.8, 0.7, 0.2)),
              ((-0.62, 0.06), 1.2, 4, None)]
    for (x, y), r, layers, hang in stacks:
        top = pallet(bm, (x, y, h(x, y)), r)
        items += brick_stack(bricks, rng, Vector((x, y)), r, h(x, y) + top, layers=layers)
        if hang:
            height = top + layers * (BRICK[2] + 0.0006)
            tarp(m, coll, Vector((x, y)), r, h(x, y) + height, (0.092, 0.098), height, h, seed + x, hang)
    for cx, cy, n in ((-0.12, 0.30, 4), (0.12, 0.34, 3), (-0.52, 0.12, 4), (-0.06, 0.48, 3)):
        for k in range(n):
            x, y = cx + rng.uniform(-0.03, 0.03), cy + rng.uniform(-0.03, 0.03)
            items.append((bricks[rng.randrange(3)], (x, y, h(x, y) + (0.009 if k >= 3 else 0.0)),
                          rng.uniform(0, 6.28), 1.0))
    C.box_uv(bm, 9.0)
    bm.normal_update()
    C.paint(bm, wood_col())
    C.mesh_object('racks', bm, [m['planks']], coll, smooth=False)
    C.merge('bricks', items, coll)

    # the rail fence along the left and right of the rim
    k8 = C.corners(0.84)
    fence(m, coll, [tuple(k8[3].lerp(k8[2], 0.12))[:2], tuple(k8[2])[:2], tuple(k8[2].lerp(k8[1], 0.45))[:2]], h,
          'fence_left')
    fence(m, coll, [tuple(k8[1].lerp(k8[0], 0.5))[:2], tuple(k8[0])[:2], tuple(k8[0].lerp(k8[5], 0.85))[:2]], h,
          'fence_right')

    # clods heaped round the pits, a few stones, puddles, grass at the rim
    clods = [clod(f'clod_{i}', seed + 30 + i, m, protos) for i in range(3)]
    pts = C.scatter_points(rng, 60, lambda g: 0.008,
                           lambda x, y, r: 1.0 < min(lobe_t(x, y, lb) for lb in LOBES) < 1.35)
    C.merge('clods', [(clods[i % 3], (x, y, h(x, y) - 0.002), rng.uniform(0, 6.28), rng.uniform(0.6, 1.5))
                      for i, (x, y, r) in enumerate(pts)], coll)
    bould = [boulder(f'boulder_{i}', seed + 20 + i, m, protos) for i in range(2)]
    for i, (x, y, s) in enumerate(((0.40, -0.64, 0.9), (0.46, -0.61, 0.6), (-0.70, 0.14, 0.8), (0.66, 0.26, 0.6))):
        C.place(bould[i % 2], coll, (x, y, h(x, y) - 0.01), rng.uniform(0, 6.28), s)
    peb = [(bould[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.12, 0.22))
           for i, (x, y, r) in enumerate(C.scatter_points(rng, 22, lambda g: 0.02,
                                                          lambda x, y, r: C.hexdist(x, y) < 0.92 and pit(x, y)[0] == 0))]
    C.merge('pebbles', peb, coll)
    for x, y, r in puddles:
        if pit(x, y)[0] == 0:
            puddle(m, coll, x, y, r, h(x, y), seed)

    def grass_ok(x, y, r):
        return 0.8 < C.hexdist(x, y) < 0.95 and pit(x, y)[0] == 0 and C.fbm(x, y, 3.5, 2, seed + 4) > -0.1

    tufts = [tuft(f'ctuft_{i}', seed + i, m, protos) for i in range(2)]
    pts = C.scatter_points(rng, 60, lambda g: 0.016, grass_ok)
    C.merge('grass', [(tufts[i % 2], (x, y, h(x, y) - 0.003), rng.uniform(0, 6.28), rng.uniform(0.55, 0.9))
                      for i, (x, y, r) in enumerate(pts)], coll)
    lived_tiles.add('clay', m, coll, h, seed)                # washing, gardens, wells... (lived.py)
