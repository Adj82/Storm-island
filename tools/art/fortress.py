"""The island as a sea fortress: a curtain wall of dressed stone round the whole coast with a
battlemented walk on top, a round tower at every outward corner, two lighthouses on the
northern headlands, and at each of the game's nine harbours a gate in the wall, a timber
jetty on posts and boats moored alongside. Tumbled rocks and surf lie at the wall's foot.

Used by seascape.py. Everything up to the tiles' face goes in the `sea` sprite (drawn under
the tiles); what stands above it (battlements, towers, lighthouses) is also rendered alone
as the `ramparts` sprite, drawn over the tiles so the walls stand in front of them.
"""
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

import isle_art as A

S3 = math.sqrt(3)
LAND = [(q, r) for q in range(-2, 3) for r in range(-2, 3) if abs(-q - r) <= 2]
DIRS = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]
HARBOUR_GAPS = [3, 3, 4, 3, 3, 4, 3, 3, 4]  # lib/isles/rules.dart harbourGaps


def coast():
    """The coast's sides as (land hex, sea hex), in the game's order round the island
    (lib/isles/game.dart coastSides: by the angle of the side's middle, y southward)."""
    land = set(LAND)
    sides = []
    for q, r in LAND:
        for dq, dr in DIRS:
            if (q + dq, r + dr) not in land:
                sides.append(((q, r), (q + dq, r + dr)))

    def angle(s):
        (qa, ra), (qb, rb) = s
        return math.atan2(1.5 * (ra + rb), S3 * (qa + qb + (ra + rb) / 2))

    return sorted(sides, key=angle)


def harbour_sides():
    sides = coast()
    at, out = 0, []
    for i in range(9):
        out.append(sides[at % len(sides)])
        at += HARBOUR_GAPS[i % len(HARBOUR_GAPS)]
    return out


def side_geometry(land, sea):
    c, o = A.hex_center(*land), A.hex_center(*sea)
    m = (c + o) / 2
    n = (o - c).normalized()
    s = Vector((-n.y, n.x, 0))
    return m, n, s


def coast_vertices():
    """Every corner on the coast with how many land hexes meet there: 1 is an outward
    corner (a tower stands there), 2 an inward one."""
    count = {}
    for q, r in LAND:
        c = A.hex_center(q, r)
        for v in A.hex_corners(1.0, 0.0, (c.x, c.y)):
            key = (round(v.x, 3), round(v.y, 3))
            count[key] = count.get(key, 0) + 1
    return {k: n for k, n in count.items() if n < 3}


class Mesh:
    """Collects boxes, cylinders and the like into one mesh object."""

    def __init__(self):
        self.bm = bmesh.new()

    def box(self, centre, size, rot=0.0, tilt=0.0):
        vs = bmesh.ops.create_cube(self.bm, size=1.0)['verts']
        m = Matrix.Translation(centre) @ Matrix.Rotation(rot, 4, 'Z') @ Matrix.Rotation(tilt, 4, 'X')
        for v in vs:
            v.co = m @ Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))

    def cylinder(self, centre, r, depth, segments=24, r2=None):
        vs = bmesh.ops.create_cone(self.bm, cap_ends=True, segments=segments, radius1=r,
                                   radius2=r if r2 is None else r2, depth=depth)['verts']
        for v in vs:
            v.co += centre

    def sphere(self, centre, scale, sub=2, wobble=0.0, seed=0.0):
        vs = bmesh.ops.create_icosphere(self.bm, subdivisions=sub, radius=1.0)['verts']
        for v in vs:
            k = 1 + wobble * noise.noise(v.co * 1.7 + Vector((seed, 0, 0)))
            v.co = centre + Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2])) * k

    def object(self, name, mat, smooth=False, bevel=0.0):
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for p in mesh.polygons:
            p.use_smooth = smooth
        obj = A.link(bpy.data.objects.new(name, mesh))
        obj.data.materials.append(mat)
        if bevel:
            b = obj.modifiers.new('bevel', 'BEVEL')
            b.width = bevel
            b.segments = 2
            b.limit_method = 'ANGLE'
        return obj


def build(top, sea_level):
    """Builds the fortress. Returns (objects below the tiles' face, objects standing above it,
    the island's top as a holdout plane for the ramparts pass)."""
    rnd = random.Random(11)
    stone = A.tex_material('fortress stone', 'medieval_blocks_02', 3.2, rough=0.8, bump=0.6, brightness=0.2, sat=0.25)
    cap = A.tex_material('coping', 'castle_wall_slates', 5.0, rough=0.8, bump=0.4, brightness=0.26, sat=0.25)
    wood = A.tex_material('jetty wood', 'old_planks_02', 6.0, rough=0.75, bump=0.4, brightness=1.05)
    dark_wood = A.tex_material('boat wood', 'medieval_wood', 6.0, rough=0.6, bump=0.3, brightness=0.8)
    roof = A.tex_material('lighthouse roof', 'roof_slates_02', 8.0, rough=0.6, bump=0.3, tint=(0.45, 0.17, 0.1))
    white = A.tex_material('lighthouse stone', 'castle_wall_slates', 4.0, rough=0.7, bump=0.3, brightness=0.8, sat=0.25)
    rock = A.tex_material('shore rock', 'dark_rock', 4.0, rough=0.4, bump=0.7, brightness=0.75)
    door = A.flat_material('gate', (0.05, 0.03, 0.018), rough=0.7)
    lamp = A.emissive('lamp', (1.0, 0.72, 0.35), 18.0)
    sail = A.flat_material('sail', (0.5, 0.43, 0.33), rough=0.9)

    below, above = [], []
    sides = coast()
    harbours = set(harbour_sides())
    verts = coast_vertices()
    out_corners = [Vector((x, y, 0)) for (x, y), n in verts.items() if n == 1]
    foot = sea_level - 0.25

    # ---- the curtain wall: a sloped (battered) face of dressed stone to the sea -----------------
    wall, footing, parapet = Mesh(), Mesh(), Mesh()
    for land, sea in sides:
        m, n, s = side_geometry(land, sea)
        h = top - foot
        wall.box(m - n * 0.1 + Vector((0, 0, foot + h / 2)), (0.2, 1.04, h), rot=math.atan2(n.y, n.x), tilt=0)
        footing.box(m + n * 0.03 + Vector((0, 0, foot + 0.2)), (0.22, 1.08, 0.4), rot=math.atan2(n.y, n.x))
        # the wall walk's parapet on the outer edge, and merlons on it
        rot = math.atan2(n.y, n.x)
        parapet.box(m - n * 0.025 + Vector((0, 0, top + 0.022)), (0.05, 1.0, 0.07), rot=rot)
        k = 9
        for i in range(k):
            t = (i + 0.5) / k - 0.5
            parapet.box(m - n * 0.025 + s * t + Vector((0, 0, top + 0.08)), (0.056, 0.058, 0.05), rot=rot)
    below.append(wall.object('curtain wall', stone, bevel=0.01))
    below.append(footing.object('footing', stone, bevel=0.02))
    above.append(parapet.object('battlements', cap, bevel=0.006))

    # ---- towers at the outward corners, two lighthouses on the northern headlands ---------------
    def bearing(v):
        return math.degrees(math.atan2(v.y, v.x))

    lights = set()
    for want in (128, 52):
        best = min(out_corners, key=lambda v: abs(bearing(v) - want) - v.length * 4)
        lights.add((round(best.x, 3), round(best.y, 3)))
    towers, roofs, lanterns, whites = Mesh(), Mesh(), Mesh(), Mesh()
    for v in out_corners:
        key = (round(v.x, 3), round(v.y, 3))
        out = v.normalized() * 0.02
        if key in lights:
            base = v + out
            towers.cylinder(base + Vector((0, 0, foot + 0.2)), 0.23, 0.4, 32, r2=0.2)
            towers.cylinder(base + Vector((0, 0, (foot + top + 0.1) / 2)), 0.17, top + 0.1 - foot, 32)
            whites.cylinder(base + Vector((0, 0, top + 0.1 + 0.32)), 0.1, 0.64, 32, r2=0.08)
            towers.cylinder(base + Vector((0, 0, top + 0.78)), 0.12, 0.03, 32)  # the gallery
            lanterns.cylinder(base + Vector((0, 0, top + 0.86)), 0.065, 0.13, 16)
            roofs.cylinder(base + Vector((0, 0, top + 0.98)), 0.09, 0.12, 24, r2=0.0)
            light = bpy.data.lights.new('beacon', 'POINT')
            light.energy = 2.5
            light.color = (1.0, 0.75, 0.4)
            light.shadow_soft_size = 0.05
            lo = A.link(bpy.data.objects.new('beacon', light))
            lo.location = base + Vector((0, 0, top + 0.86))
            continue
        base = v + out
        h = top + 0.2 - foot
        towers.cylinder(base + Vector((0, 0, foot + 0.2)), 0.2, 0.4, 28, r2=0.16)
        towers.cylinder(base + Vector((0, 0, foot + h / 2)), 0.13, h, 28)
        for i in range(8):  # merlons round the top
            a = 2 * math.pi * i / 8 + rnd.uniform(-0.05, 0.05)
            p = base + Vector((math.cos(a) * 0.115, math.sin(a) * 0.115, top + 0.225))
            towers.box(p, (0.045, 0.04, 0.05), rot=a)
    # warm lanterns along the wall walk and on every tower, as the evening comes on
    lamps = Mesh()
    for land, sea in sides:
        m, n, s = side_geometry(land, sea)
        lamps.sphere(m - n * 0.025 + Vector((0, 0, top + 0.13)), (0.016, 0.016, 0.02))
        posts_at = m - n * 0.025 + Vector((0, 0, top + 0.09))
        towers.box(posts_at, (0.012, 0.012, 0.06))
    for v in out_corners:
        key = (round(v.x, 3), round(v.y, 3))
        if key not in lights:
            lamps.sphere(v + v.normalized() * 0.15 + Vector((0, 0, top + 0.12)), (0.016, 0.016, 0.02))
    above.append(lamps.object('wall lanterns', lamp, smooth=True))
    above.append(towers.object('towers', stone, smooth=True, bevel=0.008))
    above.append(whites.object('lighthouses', white, smooth=True))
    above.append(roofs.object('lighthouse roofs', roof, smooth=True))
    above.append(lanterns.object('lanterns', lamp, smooth=True))

    # ---- harbours: a gate and stairs, a timber quay along the wall, a pier out to sea, a shed
    # with a lit window, barrels and crates, a crane on some, boats moored, lanterns, and a small
    # gatehouse with a tiled roof on the wall above ------------------------------------------------
    gates, decks, posts, hulls, masts, sails = Mesh(), Mesh(), Mesh(), Mesh(), Mesh(), Mesh()
    sheds, roofs2, windows, cargo, houses, house_roofs = Mesh(), Mesh(), Mesh(), Mesh(), Mesh(), Mesh()
    deck_z = sea_level + 0.1

    def lantern(at, energy=0.5):
        windows.sphere(at, (0.014, 0.014, 0.018))
        light = bpy.data.lights.new('lantern', 'POINT')
        light.energy = energy
        light.color = (1.0, 0.68, 0.32)
        light.shadow_soft_size = 0.02
        A.link(bpy.data.objects.new('lantern', light)).location = at

    def gable(mesh, centre, rot, w, d, h):
        """A pitched roof on [centre]: two slabs sloping down towards and away from the sea,
        meeting on a ridge [h] up that runs along the wall ([w] long, [d] deep)."""
        pitch = math.atan2(h, d / 2)
        half = math.hypot(h, d / 2)
        for side in (-1, 1):
            vs = bmesh.ops.create_cube(mesh.bm, size=1.0)['verts']
            mtx = (Matrix.Translation(centre + Vector((0, 0, h / 2)))
                   @ Matrix.Rotation(rot, 4, 'Z')
                   @ Matrix.Translation(Vector((side * d / 4, 0, 0)))
                   @ Matrix.Rotation(side * pitch, 4, 'Y'))
            for v in vs:
                v.co = mtx @ Vector((v.co.x * (half + 0.02), v.co.y * (w + 0.03), v.co.z * 0.014))

    for k, (land, sea) in enumerate(sorted(harbours)):
        m, n, s = side_geometry(land, sea)
        rot = math.atan2(n.y, n.x)
        flip = 1 if k % 2 else -1  # mirror every other harbour, so no two look the same

        def at(dn, ds, z=0.0):
            return m + n * dn + s * (ds * flip) + Vector((0, 0, z))

        # the gate in the wall and stairs down to the quay
        gates.box(at(0.006, 0.0, deck_z + 0.16), (0.02, 0.16, 0.2), rot=rot)
        for i in range(4):
            cargo.box(at(0.16 + i * 0.03, 0.0, deck_z + 0.08 - i * 0.02), (0.03, 0.14, 0.02), rot=rot)
        # the quay along the wall's foot
        q0, q1 = 0.15, 0.38
        for i in range(30):
            t = -0.48 + i * 0.033
            decks.box(at((q0 + q1) / 2, t, deck_z + rnd.uniform(-0.003, 0.003)), (q1 - q0, 0.03, 0.02), rot=rot)
        for t in (-0.46, -0.23, 0.0, 0.23, 0.46):
            posts.cylinder(at(q1, t, deck_z - 0.12), 0.016, 0.3, 8)
        # the pier out to sea, off-centre so the harbour's sign leaves it in view
        p_s, p_end = 0.22, 0.95
        for i in range(int((p_end - q1) / 0.033)):
            decks.box(at(q1 + 0.015 + i * 0.033, p_s, deck_z + rnd.uniform(-0.003, 0.003)), (0.03, 0.15, 0.02), rot=rot)
        for i in range(-4, 5):
            decks.box(at(p_end + 0.06, p_s + i * 0.033, deck_z), (0.12, 0.03, 0.02), rot=rot)
        for d in (0.6, 0.8, p_end + 0.1):
            for side in (-0.08, 0.08):
                posts.cylinder(at(d, p_s + side, deck_z - 0.12), 0.015, 0.3, 8)
        lantern(at(p_end + 0.1, p_s + 0.12, deck_z + 0.14))
        posts.cylinder(at(p_end + 0.1, p_s + 0.12, deck_z + 0.06), 0.007, 0.13, 6)
        # a shed with a lit window, barrels and crates by it
        sh = at(0.27, -0.3, deck_z + 0.085)
        sheds.box(sh, (0.2, 0.26, 0.15), rot=rot)
        gable(roofs2, sh + Vector((0, 0, 0.075)), rot, 0.26, 0.22, 0.08)
        windows.box(at(0.372, -0.3, deck_z + 0.08), (0.006, 0.06, 0.05), rot=rot)
        lantern(at(0.37, -0.18, deck_z + 0.1), 0.35)
        for b in range(4):
            cargo.cylinder(at(0.2 + rnd.uniform(0, 0.12), -0.1 + rnd.uniform(-0.04, 0.06), deck_z + 0.04),
                           0.026, 0.06, 10)
        for b in range(3):
            cargo.box(at(0.22 + rnd.uniform(0, 0.1), 0.06 + rnd.uniform(0, 0.08), deck_z + 0.025),
                      (0.04, 0.04, 0.04), rot=rot + rnd.uniform(-0.3, 0.3))
        if k % 3 == 0:  # a timber crane over the water
            base = at(0.33, 0.42, deck_z)
            posts.cylinder(base + Vector((0, 0, 0.16)), 0.014, 0.32, 8)
            boom_mid = at(0.5, 0.42, deck_z + 0.28)
            posts.box(boom_mid, (0.36, 0.018, 0.018), rot=rot, tilt=0)
            cargo.box(at(0.66, 0.42, deck_z + 0.12), (0.05, 0.05, 0.04), rot=rot)
            posts.cylinder(at(0.66, 0.42, deck_z + 0.2), 0.002, 0.16, 4)
        # boats: a sailing boat along the pier, a rowing boat by the quay
        for where, big in ((at(0.72, p_s + 0.2 * (1 if k % 2 else -1) * flip, sea_level + 0.01), True),
                           (at(0.5, -0.1, sea_level + 0.01), False)):
            L, W = (0.5, 0.14) if big else (0.26, 0.08)
            hull = bmesh.ops.create_icosphere(hulls.bm, subdivisions=3, radius=1.0)['verts']
            mtx = Matrix.Translation(where) @ Matrix.Rotation(rot + (0 if big else 1.2), 4, 'Z')
            dead = []
            for v in hull:
                if v.co.z > 0.35:
                    dead.append(v)
                    continue
                v.co = mtx @ Vector((v.co.x * L / 2, v.co.y * W / 2, v.co.z * 0.075 + 0.02))
            bmesh.ops.delete(hulls.bm, geom=dead, context='VERTS')
            if big:
                masts.cylinder(where + Vector((0, 0, 0.3)), 0.01, 0.6, 8)
                sails.box(where + Vector((0, 0, 0.34)) + n * 0.01, (0.24, 0.006, 0.34), rot=rot)
        # the gatehouse on the wall above the gate
        gh = m - n * 0.08 + Vector((0, 0, top + 0.07))
        houses.box(gh, (0.16, 0.24, 0.16), rot=rot)
        gable(house_roofs, gh + Vector((0, 0, 0.08)), rot, 0.24, 0.18, 0.08)
        windows.box(m - n * 0.0 + Vector((0, 0, top + 0.08)) + n * 0.002, (0.006, 0.05, 0.05), rot=rot)
    tile_roof = A.tex_material('tile roof', 'roof_slates_02', 9.0, rough=0.6, bump=0.3, tint=(0.45, 0.17, 0.1), brightness=0.6)
    below.append(gates.object('gates', door))
    below.append(decks.object('quays', wood, bevel=0.003))
    below.append(posts.object('posts', dark_wood))
    below.append(sheds.object('sheds', wood))
    below.append(roofs2.object('shed roofs', tile_roof))
    below.append(cargo.object('cargo', dark_wood, bevel=0.002))
    below.append(windows.object('lit windows', lamp))
    hull_obj = hulls.object('boats', dark_wood, smooth=True)
    sol = hull_obj.modifiers.new('solid', 'SOLIDIFY')
    sol.thickness = 0.008
    below.append(hull_obj)
    below.append(masts.object('masts', dark_wood))
    below.append(sails.object('sails', sail))
    above.append(houses.object('gatehouses', stone, bevel=0.004))
    above.append(house_roofs.object('gatehouse roofs', tile_roof))

    # ---- rocks tumbled at the foot of the wall ---------------------------------------------------
    rocks = Mesh()
    harbour_mids = [side_geometry(a, b)[0] for a, b in harbours]
    for land, sea in sides:
        m, n, s = side_geometry(land, sea)
        for _ in range(10):
            t = rnd.uniform(-0.5, 0.5)
            p = m + s * t + n * rnd.uniform(0.14, 0.5)
            if any((p - h).length < 0.75 for h in harbour_mids):
                continue  # keep the harbour water clear for the boats
            r = rnd.uniform(0.04, 0.13)
            rocks.sphere(p + Vector((0, 0, sea_level + rnd.uniform(-0.05, 0.02))),
                         (r * rnd.uniform(1, 1.5), r * rnd.uniform(0.8, 1.2), r * rnd.uniform(0.5, 0.8)),
                         wobble=0.3, seed=rnd.uniform(0, 100))
    below.append(rocks.object('shore rocks', rock, smooth=True))

    # ---- the island's top, under the tiles: a holdout for the ramparts pass ----------------------
    top_mesh = Mesh()
    for q, r in LAND:
        c = A.hex_center(q, r)
        vs = [top_mesh.bm.verts.new(v) for v in A.hex_corners(1.0, top - 0.004, (c.x, c.y))]
        top_mesh.bm.faces.new(vs)
    holdout = top_mesh.object('island top', A.flat_material('top', (0.02, 0.02, 0.015), rough=0.9))
    below.append(holdout)
    return below, above, holdout
