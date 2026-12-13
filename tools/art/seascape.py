"""The sea round the board's island at dusk: the tiles stand on a rocky landmass whose cliffs
drop straight into the dark water, with only a little broken surf at their foot.

Seen through the board's own camera (orthographic, looking north, 55 degrees down), so the
tile sprites drawn on top sit exactly on the landmass. It is the `sea` sprite: the game clips
each tile to its top face, so the rock here forms the island's sides, and fades the water out
into the dusk scene behind the table (tools/art/scenery.py), whose volcano lights it from the
north-west.

    python tools/art/seascape.py [ppu] [samples]     (with the `bpy` module, Python 3.11)

Built-in parts only (procedural rock, sand and water), so it needs no downloaded textures.
Prints the new sprite entry.
"""
import json
import math
import os
import sys

import bpy  # noqa: I001 (bmesh and mathutils come with bpy)
import bmesh
from mathutils import Vector, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import isle_art as A  # noqa: E402

PPU = int(sys.argv[1]) if len(sys.argv) > 1 else 128
SAMPLES = int(sys.argv[2]) if len(sys.argv) > 2 else 48
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SEA = -0.72  # a tall plinth of stone stands out of the water, as on a real board on a rock
TOP = -0.015  # the landmass just under the tiles' faces
LAND = [(q, r) for q in range(-2, 3) for r in range(-2, 3) if abs(-q - r) <= 2]


def hex_sdf(p):
    """Signed distance (roughly) from p to the game island's edge: negative inside."""
    best = 1e9
    for (q, r) in LAND:
        c = A.hex_center(q, r)
        dx, dy = abs(p.x - c.x), abs(p.y - c.y)
        # pointy-top hex of circumradius 1: apothem sqrt(3)/2 across x
        d = max(dx * 0.5 + dy * (math.sqrt(3) / 2), dx) - math.sqrt(3) / 2
        best = min(best, d)
    return best


def smooth(e0, e1, x):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def island_height(x, y):
    p = Vector((x, y, 0))
    d = hex_sdf(p)
    # a ragged coast: the distance wanders with noise
    d += 0.14 * noise.noise(Vector((x * 0.9, y * 0.9, 0.5))) + 0.05 * noise.noise(Vector((x * 6, y * 6, 2)))
    d -= 0.1  # the land reaches a little past the tiles
    if d < 0.02 or hex_sdf(p) < 0.03:
        return TOP
    # a grassy lip, then a rock cliff falling straight into deep water (no beach), and the
    # sea floor dropping away below
    h = TOP - 0.03 * smooth(0.02, 0.1, d)
    h -= 0.5 * smooth(0.08, 0.34, d)
    ds = d + 0.3 * noise.noise(Vector((x * 0.35, y * 0.35, 11)))
    h -= 0.5 * smooth(0.4, 1.6, max(ds, d))
    h += 0.025 * noise.noise(Vector((x * 9, y * 9, 4))) * smooth(0.05, 0.4, d) * (1 - smooth(0.6, 2.6, d))
    return h


def heightfield(name, x0, x1, y0, y1, step, fn, mat):
    bm = bmesh.new()
    nx, ny = int((x1 - x0) / step) + 1, int((y1 - y0) / step) + 1
    verts = [[bm.verts.new((x0 + i * step, y0 + j * step, fn(x0 + i * step, y0 + j * step))) for i in range(nx)]
             for j in range(ny)]
    for j in range(ny - 1):
        for i in range(nx - 1):
            bm.faces.new((verts[j][i], verts[j][i + 1], verts[j + 1][i + 1], verts[j + 1][i]))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    obj = bpy.data.objects.new(name, mesh)
    A.link(obj)
    obj.data.materials.append(mat)
    return obj


class N:
    def __init__(self, name):
        self.m = bpy.data.materials.new(name)
        self.m.use_nodes = True
        self.t = self.m.node_tree
        self.t.nodes.clear()
        self.out = self.t.nodes.new('ShaderNodeOutputMaterial')

    def new(self, kind, **inputs):
        n = self.t.nodes.new(kind)
        for k, v in inputs.items():
            n.inputs[k].default_value = v
        return n

    def link(self, a, b):
        self.t.links.new(a, b)

    def math(self, op, a, b=0.0, clamp=False):
        n = self.t.nodes.new('ShaderNodeMath')
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if hasattr(v, 'links'):
                self.link(v, n.inputs[i])
            else:
                n.inputs[i].default_value = v
        return n.outputs[0]

    def ramp(self, fac, stops):
        n = self.t.nodes.new('ShaderNodeValToRGB')
        els = n.color_ramp.elements
        while len(els) < len(stops):
            els.new(0.5)
        for e, (pos, col) in zip(els, stops):
            e.position = pos
            e.color = (*col, 1) if len(col) == 3 else col
        self.link(fac, n.inputs['Fac'])
        return n.outputs['Color']

    def mixc(self, fac, a, b):
        n = self.t.nodes.new('ShaderNodeMix')
        n.data_type = 'RGBA'
        self.link(fac, n.inputs['Factor']) if hasattr(fac, 'links') else None
        for sock, v in ((n.inputs[6], a), (n.inputs[7], b)):
            if hasattr(v, 'links'):
                self.link(v, sock)
            else:
                sock.default_value = (*v, 1)
        return n.outputs[2]


def land_material(name, floor=False):
    n = N(name)
    bsdf = n.new('ShaderNodeBsdfPrincipled')
    n.link(bsdf.outputs['BSDF'], n.out.inputs['Surface'])
    tc = n.new('ShaderNodeTexCoord')
    geo = n.new('ShaderNodeNewGeometry')
    sep = n.new('ShaderNodeSeparateXYZ')
    n.link(geo.outputs['Position'], sep.inputs['Vector'])
    z = sep.outputs['Z']
    # slope: 0 flat, 1 a wall
    nz = n.new('ShaderNodeSeparateXYZ')
    n.link(geo.outputs['Normal'], nz.inputs['Vector'])
    steep = n.math('SUBTRACT', 1.0, nz.outputs['Z'])
    steep = n.math('MULTIPLY', steep, 4.0, clamp=True)
    grain = n.new('ShaderNodeTexNoise', Scale=14.0, Detail=12.0, Roughness=0.65)
    n.link(tc.outputs['Object'], grain.inputs['Vector'])
    big = n.new('ShaderNodeTexNoise', Scale=2.5, Detail=6.0, Roughness=0.55)
    n.link(tc.outputs['Object'], big.inputs['Vector'])
    rock = n.ramp(grain.outputs['Fac'], [(0.3, (0.02, 0.018, 0.017)), (0.7, (0.07, 0.06, 0.052))])
    grass = n.ramp(big.outputs['Fac'], [(0.35, (0.03, 0.045, 0.018)), (0.65, (0.07, 0.07, 0.03))])
    sand = n.ramp(grain.outputs['Fac'], [(0.3, (0.17, 0.135, 0.09)), (0.7, (0.24, 0.19, 0.125))])
    wet = n.ramp(grain.outputs['Fac'], [(0.3, (0.17, 0.14, 0.1)), (0.7, (0.25, 0.21, 0.15))])
    # height bands: wet sand at the water line, dry sand a little above, then grass or rock
    above = n.math('SUBTRACT', z, SEA)
    dry = n.ramp(n.math('MULTIPLY', above, 12.0, clamp=True), [(0.0, (0, 0, 0)), (0.25, (1, 1, 1))])
    high = n.ramp(n.math('MULTIPLY', n.math('SUBTRACT', above, 0.04), 25.0, clamp=True),
                  [(0.0, (0, 0, 0)), (1.0, (1, 1, 1))])
    beach = n.mixc(dry, wet, sand)
    top = n.mixc(steep, grass, rock)
    col = n.mixc(high, beach, top)
    if floor:
        # under water: pale sand in the shallows, weed and dark rock in the deep
        deep = n.math('MULTIPLY', n.math('SUBTRACT', SEA - 0.12, z), 2.2, clamp=True)
        shoal = n.ramp(grain.outputs['Fac'], [(0.3, (0.05, 0.05, 0.045)), (0.7, (0.1, 0.095, 0.08))])
        bed = n.mixc(deep, shoal, n.ramp(big.outputs['Fac'], [(0.3, (0.05, 0.07, 0.05)), (0.7, (0.12, 0.13, 0.09))]))
        under = n.math('MULTIPLY', n.math('SUBTRACT', SEA - 0.01, z), 30.0, clamp=True)
        col = n.mixc(under, col, bed)
    # surf: broken white water just at the water line
    streak = n.new('ShaderNodeTexNoise', Scale=30.0, Detail=8.0, Roughness=0.7)
    n.link(tc.outputs['Object'], streak.inputs['Vector'])
    band = n.math('SUBTRACT', 1.0, n.math('MULTIPLY', n.math('ABSOLUTE', n.math('SUBTRACT', z, SEA + 0.006)), 120.0),
                  clamp=True)
    broken = n.new('ShaderNodeMapRange')
    broken.inputs['From Min'].default_value = 0.38
    broken.inputs['From Max'].default_value = 0.6
    n.link(streak.outputs['Fac'], broken.inputs['Value'])
    foam = n.math('MULTIPLY', band, broken.outputs['Result'])
    col = n.mixc(n.math('MULTIPLY', foam, 0.35), col, (0.32, 0.34, 0.34))
    n.link(col, bsdf.inputs['Base Color'])
    rough = n.math('ADD', 0.85, n.math('MULTIPLY', dry, 0.1))
    n.link(rough, bsdf.inputs['Roughness'])
    bsdf.inputs['Specular IOR Level'].default_value = 0.2  # rock and sand hardly shine
    bump = n.new('ShaderNodeBump', Strength=0.5, Distance=0.02)
    n.link(grain.outputs['Fac'], bump.inputs['Height'])
    n.link(bump.outputs['Normal'], bsdf.inputs['Normal'])
    return n.m


def water_material():
    n = N('sea')
    bsdf = n.new('ShaderNodeBsdfPrincipled', Roughness=0.04, IOR=1.333)
    bsdf.inputs['Transmission Weight'].default_value = 1.0
    bsdf.inputs['Base Color'].default_value = (0.25, 0.55, 0.55, 1)
    n.link(bsdf.outputs['BSDF'], n.out.inputs['Surface'])
    # the water itself soaks up light: the shallows show the sand, the deep goes dark
    # the water soaks up red light and scatters blue-green: sand shows through the shallows
    # as turquoise and the deep goes a dark clear blue
    vol = n.new('ShaderNodeVolumePrincipled', Density=5.0)
    vol.inputs['Color'].default_value = (0.004, 0.03, 0.045, 1)
    vol.inputs['Absorption Color'].default_value = (0.03, 0.46, 0.6, 1)
    n.link(vol.outputs['Volume'], n.out.inputs['Volume'])
    return n.m


def world():
    sc = A.scene()
    w = bpy.data.worlds.new('dusk')
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    sky = nt.nodes.new('ShaderNodeTexSky')
    try:
        sky.sky_type = 'MULTIPLE_SCATTERING'
        sky.sun_elevation = math.radians(-1.0)
        sky.sun_rotation = math.radians(220)
        sky.sun_disc = False
        sky.dust_density = 2.0
    except (AttributeError, TypeError):
        pass
    bg = nt.nodes.new('ShaderNodeBackground')
    bg.inputs['Strength'].default_value = 0.35
    nt.links.new(sky.outputs['Color'], bg.inputs['Color'])
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])
    # a low warm key from the south-west as on the tiles, the volcano's glow from the
    # north-west, and a cold moon high in the north glinting on the swell
    for name, energy, colour, (el, az) in (('key', 0.9, (1.0, 0.6, 0.36), (32, 225)),
                                           ('fire', 0.35, (1.0, 0.45, 0.15), (18, 300)),
                                           ('rim', 1.3, (0.6, 0.7, 1.0), (47, 20))):
        d = bpy.data.lights.new(name, 'SUN')
        d.energy = energy
        d.color = colour
        d.angle = math.radians(8 if name == 'rim' else 3)
        o = bpy.data.objects.new(name, d)
        el, az = math.radians(el), math.radians(az)
        src = Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
        o.rotation_euler = src.to_track_quat('Z', 'Y').to_euler()
        A.link(o)


def ocean():
    """One big sheet of water: a long swell from the south-west broken by chop (bump only, so it
    tiles nowhere), over a dark sea floor."""
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 2, SEA))
    sea = bpy.context.object
    sea.scale = (44, 34, 1)
    m = water_material()
    n = m.node_tree
    bsdf = [x for x in n.nodes if x.bl_idname == 'ShaderNodeBsdfPrincipled'][0]
    tc = n.nodes.new('ShaderNodeTexCoord')
    mp = n.nodes.new('ShaderNodeMapping')
    mp.inputs['Rotation'].default_value[2] = math.radians(35)
    mp.inputs['Scale'].default_value = (0.5, 1.8, 1.0)
    n.links.new(tc.outputs['Object'], mp.inputs['Vector'])
    swell = n.nodes.new('ShaderNodeTexNoise')
    swell.inputs['Scale'].default_value = 1.6
    swell.inputs['Detail'].default_value = 3.0
    n.links.new(mp.outputs['Vector'], swell.inputs['Vector'])
    chop = n.nodes.new('ShaderNodeTexNoise')
    chop.inputs['Scale'].default_value = 14.0
    chop.inputs['Detail'].default_value = 8.0
    n.links.new(tc.outputs['Object'], chop.inputs['Vector'])
    add = n.nodes.new('ShaderNodeMath')
    add.operation = 'MULTIPLY_ADD'
    n.links.new(chop.outputs['Fac'], add.inputs[0])
    add.inputs[1].default_value = 0.5
    n.links.new(swell.outputs['Fac'], add.inputs[2])
    bump = n.nodes.new('ShaderNodeBump')
    bump.inputs['Strength'].default_value = 1.0
    bump.inputs['Distance'].default_value = 0.02
    n.links.new(add.outputs[0], bump.inputs['Height'])
    n.links.new(bump.outputs['Normal'], bsdf.inputs['Normal'])
    sea.data.materials.append(m)
    sea.visible_shadow = False  # light the shallows as if through clear water (no caustics in Cycles)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 2, SEA - 0.75))
    floor = bpy.context.object
    floor.scale = (46, 36, 1)
    floor.data.materials.append(land_material('floor', floor=True))
    return sea


def outline_edges():
    """The island's coast: every hex side with no land beyond it, as (a, b, outward normal)."""
    land = set(LAND)
    dirs = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]
    out = []
    for q, r in LAND:
        c = A.hex_center(q, r)
        for dq, dr in dirs:
            if (q + dq, r + dr) in land:
                continue
            m = (A.hex_center(q + dq, r + dr) - c) / 2  # the side's middle, from the centre
            n = m.normalized()
            side = Vector((-n.y, n.x, 0)) * 0.5
            out.append((c + m - side, c + m + side, n))
    return out


def plinth():
    """The island as a board on a rock: a wall of rough-cut basalt blocks, course on course,
    from the tiles down into the sea, with fallen boulders where the surf breaks."""
    rnd = __import__('random').Random(7)
    edges = outline_edges()
    bm = bmesh.new()

    def block(centre, along, n, w, d, h, yaw, tilt):
        b = bmesh.ops.create_cube(bm, size=1.0)['verts']
        side = along.normalized()
        for v in b:
            x, y, z = v.co.x * w, v.co.y * d, v.co.z * h
            # a little uneven: the corners of a hand-cut block wander
            x *= 1 + rnd.uniform(-0.04, 0.04)
            z += rnd.uniform(-0.008, 0.008)
            p = side * x + n * y + Vector((0, 0, z))
            p = p + n * (z * tilt) + side * (y * yaw)
            v.co = centre + p

    for a, b, n in edges:
        along = b - a
        z = TOP - 0.004
        course = 0
        while z > SEA - 0.2:
            h = rnd.uniform(0.085, 0.14)
            t = -0.1 - rnd.uniform(0, 0.12)
            # each course steps out a touch, the wall battered like an old sea-wall
            out = 0.012 * course
            while t < 1.1:
                w = rnd.uniform(0.11, 0.24)
                c = a + along * (t + w / 2) + n * (out + rnd.uniform(-0.01, 0.02)) + Vector((0, 0, z - h / 2))
                block(c, along, n, w - 0.012, 0.18, h - 0.012, rnd.uniform(-0.12, 0.12), rnd.uniform(-0.1, 0.1))
                t += w
            z -= h
            course += 1
    mesh = bpy.data.meshes.new('wall')
    bm.to_mesh(mesh)
    bm.free()
    wall = A.link(bpy.data.objects.new('wall', mesh))
    bev = wall.modifiers.new('bevel', 'BEVEL')
    bev.width = 0.012
    bev.segments = 2
    wall.data.materials.append(A.tex_material('basalt', 'rock_face', 3.0, rough=0.85, bump=0.6, brightness=0.8, sat=0.0))

    # the core behind the blocks, so no gap shows the sea through the wall
    bm = bmesh.new()
    for q, r in LAND:
        c = A.hex_center(q, r)
        top = [bm.verts.new(v) for v in A.hex_corners(1.0, TOP - 0.01, (c.x, c.y))]
        bot = [bm.verts.new(v) for v in A.hex_corners(1.0, SEA - 0.6, (c.x, c.y))]
        bm.faces.new(top)
        for i in range(6):
            bm.faces.new((top[i], top[(i + 1) % 6], bot[(i + 1) % 6], bot[i]))
    mesh = bpy.data.meshes.new('core')
    bm.to_mesh(mesh)
    bm.free()
    core = A.link(bpy.data.objects.new('core', mesh))
    core.data.materials.append(A.flat_material('core', (0.012, 0.011, 0.01), rough=0.95))

    # boulders tumbled at the foot of the wall, wet and dark, where the waves break
    rocks = bmesh.new()
    for a, b, n in edges:
        for _ in range(9):
            t = rnd.uniform(-0.05, 1.05)
            r = rnd.uniform(0.05, 0.15)
            at = a + (b - a) * t + n * rnd.uniform(0.12, 0.42) + Vector((0, 0, SEA + rnd.uniform(-0.06, 0.03)))
            ico = bmesh.ops.create_icosphere(rocks, subdivisions=2, radius=1.0)['verts']
            k = (rnd.uniform(1, 1.6), rnd.uniform(0.8, 1.3), rnd.uniform(0.5, 0.9))
            seed = rnd.uniform(0, 100)
            for v in ico:
                bump = 1 + 0.28 * noise.noise(v.co * 1.7 + Vector((seed, 0, 0)))
                v.co = at + Vector((v.co.x * k[0], v.co.y * k[1], v.co.z * k[2])) * r * bump
    mesh = bpy.data.meshes.new('boulders')
    rocks.to_mesh(mesh)
    rocks.free()
    for poly in mesh.polygons:
        poly.use_smooth = True
    boulders = A.link(bpy.data.objects.new('boulders', mesh))
    boulders.data.materials.append(A.tex_material('wet rock', 'dark_rock', 4.0, rough=0.35, bump=0.7, brightness=0.6))
    return edges


def foam_map(path, x0, x1, y0, y1, step=0.04):
    """A picture of the surf round the coast (white near the rock, broken further out), laid
    on the sea plane through its generated coordinates."""
    import numpy as np
    xs = np.arange(x0, x1, step)
    ys = np.arange(y1, y0, -step)  # image rows run north to south
    X, Y = np.meshgrid(xs, ys)
    d = np.full(X.shape, 1e9)
    for q, r in LAND:
        c = A.hex_center(q, r)
        dx, dy = np.abs(X - c.x), np.abs(Y - c.y)
        d = np.minimum(d, np.maximum(dx, dx * 0.5 + dy * math.sqrt(3) / 2) - math.sqrt(3) / 2)
    def field(sigma, seed):
        # smooth random wandering, so the surf follows no ruler-straight line
        g = np.random.default_rng(seed).normal(0, 1, X.shape)
        k = np.fft.fftfreq(X.shape[0])[:, None] ** 2 + np.fft.fftfreq(X.shape[1])[None, :] ** 2
        g = np.real(np.fft.ifft2(np.fft.fft2(g) * np.exp(-k * (2 * math.pi * sigma) ** 2 / 2)))
        return g / g.std()

    d = d + 0.12 * field(6, 1) + 0.05 * field(2, 2)
    band = np.clip(1 - d / 0.45, 0, 1) ** 1.5 * (d > -0.1)
    ring = np.exp(-((d - 0.7) / 0.1) ** 2) * 0.35 * np.clip(field(10, 3), 0, 1)  # the next wave rolling in
    f = np.clip(band + ring, 0, 1)
    img = bpy.data.images.new('foam', X.shape[1], X.shape[0], alpha=False, float_buffer=True)
    px = np.ones((X.shape[0], X.shape[1], 4), np.float32)
    px[..., 0] = px[..., 1] = px[..., 2] = f[::-1]
    img.pixels.foreach_set(px.ravel())
    img.update()
    img.pack()
    img.colorspace_settings.name = 'Non-Color'
    print('FOAM', float(f.max()), float(f.mean()), X.shape)
    return img


def add_surf(sea):
    """Mixes white broken water into the sea where the waves meet the rock."""
    m = sea.data.materials[0]
    nt = m.node_tree
    out = [x for x in nt.nodes if x.bl_idname == 'ShaderNodeOutputMaterial'][0]
    bsdf = [x for x in nt.nodes if x.bl_idname == 'ShaderNodeBsdfPrincipled'][0]
    lo, hi = sea.location - Vector((sea.scale.x / 2, sea.scale.y / 2, 0)), sea.location + Vector((sea.scale.x / 2, sea.scale.y / 2, 0))
    img = foam_map('foam', lo.x, hi.x, lo.y, hi.y)
    tc = nt.nodes.new('ShaderNodeTexCoord')
    tex = nt.nodes.new('ShaderNodeTexImage')
    tex.image = img
    tex.extension = 'EXTEND'
    nt.links.new(tc.outputs['Generated'], tex.inputs['Vector'])
    streak = nt.nodes.new('ShaderNodeTexNoise')
    streak.inputs['Scale'].default_value = 3.5
    streak.inputs['Detail'].default_value = 10.0
    streak.inputs['Roughness'].default_value = 0.72
    geo = nt.nodes.new('ShaderNodeNewGeometry')
    nt.links.new(geo.outputs['Position'], streak.inputs['Vector'])
    cells = nt.nodes.new('ShaderNodeMapRange')
    cells.inputs['From Min'].default_value = 0.38
    cells.inputs['From Max'].default_value = 0.66
    nt.links.new(streak.outputs['Fac'], cells.inputs['Value'])
    mul = nt.nodes.new('ShaderNodeMath')
    mul.operation = 'MULTIPLY'
    mul.use_clamp = True
    nt.links.new(tex.outputs['Color'], mul.inputs[0])
    nt.links.new(cells.outputs['Result'], mul.inputs[1])
    boost = nt.nodes.new('ShaderNodeMath')
    boost.operation = 'MULTIPLY'
    boost.use_clamp = True
    nt.links.new(mul.outputs[0], boost.inputs[0])
    boost.inputs[1].default_value = 1.9
    white = nt.nodes.new('ShaderNodeBsdfPrincipled')
    white.inputs['Base Color'].default_value = (0.8, 0.85, 0.88, 1)
    white.inputs['Roughness'].default_value = 0.6
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(boost.outputs[0], mix.inputs['Fac'])
    nt.links.new(bsdf.outputs['BSDF'], mix.inputs[1])
    nt.links.new(white.outputs['BSDF'], mix.inputs[2])
    nt.links.new(mix.outputs['Shader'], out.inputs['Surface'])


def main():
    A.reset()
    world()
    sea = ocean()
    plinth()
    add_surf(sea)
    # frame: the island and the water round it, faded out by the game well inside the edges
    width_u, top_u, bottom_u = 20.0, 7.0, 6.0
    el = A.ELEVATION
    up = Vector((0, math.sin(el), math.cos(el)))
    A.camera(target=tuple(up * ((top_u - bottom_u) / 2)), width_units=width_u)
    w, h = round(width_u * PPU), round((top_u + bottom_u) * PPU)
    A.setup_render(w, h, SAMPLES, transparent=False, exposure=0.9)
    sc = A.scene()
    sc.cycles.volume_bounces = 1
    ax, ay = A.project((0, 0, 0))
    out = os.path.join(ROOT, 'build', 'art', 'sea.png')
    webp = os.path.join(ROOT, 'assets', 'isles', 'board', 'sea.webp')
    A.render(out, also_webp=webp, quality=84)
    entry = {'file': 'assets/isles/board/sea.webp', 'w': w, 'h': h, 'ax': round(ax, 2), 'ay': round(ay, 2),
             'ppu': PPU}
    print('SEA', json.dumps(entry))


main()
