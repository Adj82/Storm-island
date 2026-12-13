"""The sea under the board, as one real place: the game's island stands on a rocky landmass
whose cliffs drop to beaches and surf, in a dusk sea you can see the shallows through, and to
the north-west another island holds a smouldering volcano under a plume of smoke.

Seen through the board's own camera (orthographic, looking north, 55 degrees down), so the
tile sprites drawn on top sit exactly on the landmass. Replaces the `sea` sprite (the game
clips each tile to its top face, so the rock here forms the island's sides).

    python tools/art/seascape.py [ppu] [samples]     (with the `bpy` module, Python 3.11)

Built-in parts only (Ocean modifier, Nishita sky, procedural rock, sand and lava), so it
needs no downloaded textures. Prints the new sprite entry and the crater's place on it.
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
SEA = A.SEA_LEVEL
TOP = -0.015  # the landmass just under the tiles' faces
LAND = [(q, r) for q in range(-2, 3) for r in range(-2, 3) if abs(-q - r) <= 2]
VOLCANO = Vector((-6.3, 0.9, 0))  # its island's centre (west, a little north)
PEAK = 2.6
BASE = 1.7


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
    # a grassy lip, a rock cliff down to the shore, a beach, then the sea floor falling away
    h = TOP - 0.03 * smooth(0.02, 0.1, d)
    h -= 0.24 * smooth(0.08, 0.3, d)
    h -= 0.06 * smooth(0.3, 0.55, d)
    # a pale sandy shelf under clear water, then the drop to the deep
    # (the reef wanders much more than the coast does)
    ds = d + 0.55 * noise.noise(Vector((x * 0.35, y * 0.35, 11))) + 0.12 * noise.noise(Vector((x * 1.7, y * 1.7, 13)))
    h -= 0.24 * smooth(0.45, 1.5, max(ds, d * 0.6))
    h -= 0.46 * smooth(1.5, 2.6, ds)
    h += 0.025 * noise.noise(Vector((x * 9, y * 9, 4))) * smooth(0.05, 0.4, d) * (1 - smooth(0.6, 2.6, d))
    return h


def volcano_height(x, y):
    dx, dy = x - VOLCANO.x, y - VOLCANO.y
    r = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    r *= 1 + 0.12 * noise.noise(Vector((math.cos(ang) * 2, math.sin(ang) * 2, 7)))
    base = BASE
    if r > base * 1.65:
        return TOP - 1.035
    t = max(0.0, 1 - r / base)
    h = SEA - 0.25 + (PEAK + 0.25) * t ** 1.9
    # the crater bowl
    if r < 0.22:
        h -= 0.22 * (1 - r / 0.22) ** 2
    # ridges and gullies running down the slopes
    h += 0.08 * noise.noise(Vector((ang * 6, r * 1.5, 3))) * t
    h += 0.03 * noise.noise(Vector((x * 5, y * 5, 9)))
    # the shore around it
    h -= 0.15 * smooth(base * 0.95, base * 1.25, r) + 0.45 * smooth(base * 1.25, base * 1.6, r)
    h = max(h, TOP - 1.035)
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


def land_material(name, lava=False, floor=False):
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
    if lava:  # dark basalt
        rock = n.ramp(grain.outputs['Fac'], [(0.3, (0.012, 0.011, 0.011)), (0.7, (0.04, 0.034, 0.03))])
    grass = n.ramp(big.outputs['Fac'], [(0.35, (0.03, 0.045, 0.018)), (0.65, (0.07, 0.07, 0.03))])
    if lava:  # black volcanic sand
        sand = n.ramp(grain.outputs['Fac'], [(0.3, (0.03, 0.028, 0.026)), (0.7, (0.06, 0.055, 0.05))])
        wet = n.ramp(grain.outputs['Fac'], [(0.3, (0.015, 0.014, 0.013)), (0.7, (0.03, 0.028, 0.026))])
    else:
        sand = n.ramp(grain.outputs['Fac'], [(0.3, (0.17, 0.135, 0.09)), (0.7, (0.24, 0.19, 0.125))])
        wet = n.ramp(grain.outputs['Fac'], [(0.3, (0.17, 0.14, 0.1)), (0.7, (0.25, 0.21, 0.15))])
    # height bands: wet sand at the water line, dry sand a little above, then grass or rock
    above = n.math('SUBTRACT', z, SEA)
    dry = n.ramp(n.math('MULTIPLY', above, 12.0, clamp=True), [(0.0, (0, 0, 0)), (0.25, (1, 1, 1))])
    high = n.ramp(n.math('MULTIPLY', n.math('SUBTRACT', above, 0.04), 25.0, clamp=True),
                  [(0.0, (0, 0, 0)), (1.0, (1, 1, 1))])
    beach = n.mixc(dry, wet, sand)
    top = n.mixc(steep, grass, rock)
    if lava:
        top = rock
    col = n.mixc(high, beach, top)
    if floor:
        # under water: pale sand in the shallows, weed and dark rock in the deep
        deep = n.math('MULTIPLY', n.math('SUBTRACT', SEA - 0.12, z), 2.2, clamp=True)
        shoal = n.ramp(grain.outputs['Fac'], [(0.3, (0.42, 0.38, 0.28)), (0.7, (0.55, 0.5, 0.38))])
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
    col = n.mixc(foam, col, (0.5, 0.54, 0.54))
    n.link(col, bsdf.inputs['Base Color'])
    rough = n.math('ADD', 0.85, n.math('MULTIPLY', dry, 0.1))
    n.link(rough, bsdf.inputs['Roughness'])
    bsdf.inputs['Specular IOR Level'].default_value = 0.2  # rock and sand hardly shine
    bump = n.new('ShaderNodeBump', Strength=0.5, Distance=0.02)
    n.link(grain.outputs['Fac'], bump.inputs['Height'])
    n.link(bump.outputs['Normal'], bsdf.inputs['Normal'])
    if lava:
        # thin runs of lava down the upper slopes and the crater's fire
        dx = n.math('SUBTRACT', sep.outputs['X'], VOLCANO.x)
        dy = n.math('SUBTRACT', sep.outputs['Y'], VOLCANO.y)
        ang = n.math('ARCTAN2', dy, dx)
        comb = n.new('ShaderNodeCombineXYZ')
        n.link(n.math('MULTIPLY', ang, 4.0), comb.inputs['X'])
        n.link(n.math('MULTIPLY', z, 1.2), comb.inputs['Y'])
        runs = n.new('ShaderNodeTexNoise', Scale=1.0, Detail=4.0, Roughness=0.5)
        n.link(comb.outputs['Vector'], runs.inputs['Vector'])
        line = n.math('SUBTRACT', 1.0, n.math('MULTIPLY', n.math('ABSOLUTE', n.math('SUBTRACT', runs.outputs['Fac'], 0.5)),
                                                    70.0), clamp=True)
        upper = n.math('POWER', n.math('DIVIDE', n.math('MAXIMUM', z, 0.0), PEAK), 2.0)
        crater = n.math('POWER', n.math('DIVIDE', n.math('MAXIMUM', z, 0.0), PEAK - 0.25), 40.0)
        glow = n.math('ADD', n.math('MULTIPLY', line, upper), crater)
        bsdf.inputs['Emission Color'].default_value = (1.0, 0.3, 0.05, 1)
        n.link(n.math('MULTIPLY', glow, 14.0), bsdf.inputs['Emission Strength'])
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


def smoke(at):
    bpy.ops.mesh.primitive_cube_add(size=1, location=(at.x - 0.9, at.y + 0.8, at.z + 1.5))
    plume = bpy.context.object
    plume.scale = (3.4, 2.6, 3.2)
    n = N('smoke')
    vol = n.new('ShaderNodeVolumePrincipled', Anisotropy=0.3)
    vol.inputs['Color'].default_value = (0.22, 0.2, 0.19, 1)
    tc = n.new('ShaderNodeTexCoord')
    sep = n.new('ShaderNodeSeparateXYZ')
    n.link(tc.outputs['Object'], sep.inputs['Vector'])
    up = n.math('ADD', sep.outputs['Z'], 0.5)  # 0 at the box's floor, 1 at its top
    x = n.math('ADD', sep.outputs['X'], n.math('SUBTRACT', n.math('MULTIPLY', up, 0.36), 0.2))
    comb = n.new('ShaderNodeCombineXYZ')
    n.link(x, comb.inputs['X'])
    n.link(sep.outputs['Y'], comb.inputs['Y'])
    length = n.new('ShaderNodeVectorMath')
    length.operation = 'LENGTH'
    n.link(comb.outputs['Vector'], length.inputs[0])
    width = n.math('ADD', 0.04, n.math('MULTIPLY', up, 0.26))
    inside = n.math('SUBTRACT', 1.0, n.math('DIVIDE', length.outputs['Value'], width), clamp=True)
    billows = n.new('ShaderNodeTexNoise', Scale=3.0, Detail=12.0, Roughness=0.62, Distortion=1.4)
    n.link(tc.outputs['Object'], billows.inputs['Vector'])
    puff = n.new('ShaderNodeMapRange')
    puff.inputs['From Min'].default_value = 0.35
    puff.inputs['From Max'].default_value = 0.7
    n.link(billows.outputs['Fac'], puff.inputs['Value'])
    dens = n.math('MULTIPLY', n.math('MULTIPLY', inside, puff.outputs['Result']),
                  n.math('SUBTRACT', 1.0, n.math('POWER', up, 1.5)))
    n.link(n.math('MULTIPLY', dens, 14.0), vol.inputs['Density'])
    n.link(vol.outputs['Volume'], n.out.inputs['Volume'])
    plume.data.materials.append(n.m)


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
        sky.sun_elevation = math.radians(10.0)
        sky.sun_rotation = math.radians(220)
        sky.sun_disc = False
        sky.dust_density = 2.0
    except (AttributeError, TypeError):
        pass
    bg = nt.nodes.new('ShaderNodeBackground')
    bg.inputs['Strength'].default_value = 1.0
    nt.links.new(sky.outputs['Color'], bg.inputs['Color'])
    nt.links.new(bg.outputs['Background'], out.inputs['Surface'])
    # a low warm key from the south-west and a cold moon from the north-east, as on the tiles
    for name, energy, colour, (el, az) in (('key', 2.6, (1.0, 0.66, 0.42), (32, 225)),
                                           ('rim', 1.3, (0.75, 0.8, 1.0), (47, 0))):
        d = bpy.data.lights.new(name, 'SUN')
        d.energy = energy
        d.color = colour
        d.angle = math.radians(3 if name == 'key' else 8)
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
    bump.inputs['Strength'].default_value = 0.9
    bump.inputs['Distance'].default_value = 0.02
    n.links.new(add.outputs[0], bump.inputs['Height'])
    n.links.new(bump.outputs['Normal'], bsdf.inputs['Normal'])
    sea.data.materials.append(m)
    sea.visible_shadow = False  # light the shallows as if through clear water (no caustics in Cycles)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 2, TOP - 1.04))
    floor = bpy.context.object
    floor.scale = (46, 36, 1)
    floor.data.materials.append(land_material('floor', floor=True))


def main():
    A.reset()
    world()
    ocean()
    # one ground for the whole frame: the game's island, the volcano's island and the sea floor
    heightfield('island', -7.5, 7.5, -7.0, 7.0, 0.04, island_height, land_material('land', floor=True))
    heightfield('volcano', VOLCANO.x - 2.6, VOLCANO.x + 2.6, VOLCANO.y - 2.6, VOLCANO.y + 2.6, 0.04, volcano_height,
                land_material('basalt', lava=True, floor=True))
    crater = Vector((VOLCANO.x, VOLCANO.y, PEAK - 0.1))
    # frame: wide enough for any screen the board fills, the volcano at the top left
    width_u, top_u, bottom_u = 26.0, 9.0, 7.0
    el = A.ELEVATION
    up = Vector((0, math.sin(el), math.cos(el)))
    A.camera(target=tuple(up * ((top_u - bottom_u) / 2)), width_units=width_u)
    w, h = round(width_u * PPU), round((top_u + bottom_u) * PPU)
    A.setup_render(w, h, SAMPLES, transparent=False, exposure=0.0)
    sc = A.scene()
    sc.cycles.volume_bounces = 1
    ax, ay = A.project((0, 0, 0))
    cx, cy = A.project(crater)
    out = os.path.join(ROOT, 'build', 'art', 'sea.png')
    webp = os.path.join(ROOT, 'assets', 'isles', 'board', 'sea.webp')
    A.render(out, also_webp=webp, quality=84)
    entry = {'file': 'assets/isles/board/sea.webp', 'w': w, 'h': h, 'ax': round(ax, 2), 'ay': round(ay, 2),
             'ppu': PPU}
    print('SEA', json.dumps(entry))
    print('CRATER', round((cx - ax) / PPU, 4), round((cy - ay) / PPU, 4))


main()
