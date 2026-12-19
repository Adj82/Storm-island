# Number plaques: a weathered slate tablet in a hammered, riveted bronze rim, the roll number
# carved in and filled with worn bone-white paint (6 and 8: larger, inlaid in bronze), and the
# number's odds as a row of dots under it, filled the same way (2 and 12: one dot ... 6 and 8: five).
# Three conditions, from the tile's current output:
#   1 normal, 0 exhausted (darker slate, cracked through, tarnished grey rim, faded numeral, x0),
#   2 rich (the rim glows amber as if heated, x2; embers are added live in the viewer).
# Rendered straight on (the viewer shows them facing the camera) to transparent PNGs:
#   "<blender.exe>" -b --factory-startup --python tools/art/board3d/plaque.py [-- 9 1]
#   -> tools/art/out/board3d/plaques/p_<num>_<state>.png   (no args: all 2-12 x 0/1/2)
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', 'out', 'board3d', 'plaques'))
FONT = os.path.join(HERE, 'fonts', 'LibreBaskerville-Bold.ttf')
PX = 384

HALF = 0.5          # the plaque's half width (rim outside)
RIM = 0.085         # rim width
CORNER = 0.17       # corner radius (outer)
TOP = 0.06          # the slate's top face
RIM_TOP = 0.078     # the rim stands proud of the slate
CARVE = 0.024       # how deep the numerals are cut
LIFT = 0.06         # the numeral sits a little above the middle, the odds dots under it
DOT_Y = -0.272      # the odds dots' row
DOT_R = 0.032       # a dot's radius
DOT_GAP = 0.083     # from one dot's centre to the next


def scene():
    return bpy.context.scene


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def use_gpu():
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for kind in ('OPTIX', 'CUDA', 'HIP', 'ONEAPI'):
        try:
            prefs.compute_device_type = kind
        except TypeError:
            continue
        prefs.get_devices()
        if any(d.type == kind for d in prefs.devices):
            for d in prefs.devices:
                d.use = d.type == kind
            scene().cycles.device = 'GPU'
            return kind
    scene().cycles.device = 'CPU'
    return 'CPU'


def rounded_rect(half, r, n=12):
    """Points round a rounded square, counter-clockwise."""
    pts = []
    for cx, cy, a0 in ((half - r, half - r, 0), (-half + r, half - r, 90), (-half + r, -half + r, 180), (half - r, -half + r, 270)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def jagged(pts, step=0.018, amp=0.022, seed=11):
    """Resample a closed outline and chip it inwards at random: a hand-split slate edge."""
    import random
    rnd = random.Random(seed)
    out = []
    n = len(pts)
    for i in range(n):
        (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % n]
        seg = math.hypot(x1 - x0, y1 - y0)
        k = max(1, int(seg / step))
        for j in range(k):
            u = j / k
            x, y = x0 + (x1 - x0) * u, y0 + (y1 - y0) * u
            r = math.hypot(x, y) or 1
            d = rnd.uniform(0, amp) * (1 if rnd.random() < 0.75 else 0.3)
            out.append((x - x / r * d, y - y / r * d))
    return out


def poly_curve(name, loops, extrude, z, bevel=0.0):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '2D'
    cu.fill_mode = 'BOTH'
    cu.extrude = extrude
    cu.bevel_depth = bevel
    cu.bevel_resolution = 3
    for pts in loops:
        sp = cu.splines.new('POLY')
        sp.points.add(len(pts) - 1)
        for p, (x, y) in zip(sp.points, pts):
            p.co = (x, y, 0, 1)
        sp.use_cyclic_u = True
    ob = bpy.data.objects.new(name, cu)
    ob.location.z = z
    scene().collection.objects.link(ob)
    return to_mesh(ob)


def to_mesh(ob):
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.convert(target='MESH')
    return bpy.context.view_layer.objects.active


def text(body, size, x=0.0, y=0.0, z=0.0, extrude=0.02, bevel=0.0):
    cu = bpy.data.curves.new('txt', 'FONT')
    cu.body = body
    cu.font = bpy.data.fonts.load(FONT, check_existing=True)
    cu.size = size
    cu.align_x = 'CENTER'
    cu.align_y = 'CENTER'
    cu.extrude = extrude
    cu.bevel_depth = bevel
    cu.bevel_resolution = 3
    cu.resolution_u = 24
    ob = bpy.data.objects.new('txt', cu)
    ob.location = (x, y, z)
    scene().collection.objects.link(ob)
    return to_mesh(ob)


def carve(target, cutter):
    m = target.modifiers.new('cut', 'BOOLEAN')
    m.operation = 'DIFFERENCE'
    m.solver = 'EXACT'
    m.object = cutter
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.modifier_apply(modifier=m.name)
    bpy.data.objects.remove(cutter)


def crack_decal(seed=3):
    """A jagged crack across the face (and through the numeral), with a branch: a dark hairline
    lying on the slate."""
    import random
    rnd = random.Random(seed)
    paths = [[(0.4, 0.44), (0.18, 0.2), (0.07, 0.08), (-0.02, -0.04), (-0.16, -0.12), (-0.3, -0.3), (-0.44, -0.38)],
             [(-0.02, -0.04), (0.04, -0.2), (0.0, -0.44)]]
    verts, faces = [], []
    for path in paths:
        fine = []
        for (x0, y0), (x1, y1) in zip(path, path[1:]):
            for i in range(7):
                u = i / 7
                fine.append((x0 + (x1 - x0) * u + rnd.uniform(-0.01, 0.01), y0 + (y1 - y0) * u + rnd.uniform(-0.01, 0.01)))
        fine.append(path[-1])
        for i, (x, y) in enumerate(fine):
            if i + 1 < len(fine):
                dx, dy = fine[i + 1][0] - x, fine[i + 1][1] - y
            l = math.hypot(dx, dy) or 1
            w = 0.008 * (1.25 - 0.8 * i / len(fine)) * rnd.uniform(0.7, 1.3)
            b = len(verts)
            verts += [(x - dy / l * w, y + dx / l * w, TOP + 0.0015), (x + dy / l * w, y - dx / l * w, TOP + 0.0015)]
            if i:
                faces.append((b - 2, b - 1, b + 1, b))
    me = bpy.data.meshes.new('crack')
    me.from_pydata(verts, [], faces)
    me.update()
    ob = bpy.data.objects.new('crack', me)
    scene().collection.objects.link(ob)
    m, nt, bsdf = nodes_mat('crack')
    bsdf.inputs['Base Color'].default_value = (0.004, 0.004, 0.005, 1)
    bsdf.inputs['Roughness'].default_value = 0.95
    assign(ob, m)
    return ob


# ---- materials --------------------------------------------------------------------------------
def nodes_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    return m, nt, bsdf


def noise(nt, scale, detail=6.0, rough=0.6, stretch=None):
    tc = nt.nodes.new('ShaderNodeTexCoord')
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = scale
    n.inputs['Detail'].default_value = detail
    n.inputs['Roughness'].default_value = rough
    if stretch:
        mp = nt.nodes.new('ShaderNodeMapping')
        mp.inputs['Scale'].default_value = stretch
        nt.links.new(tc.outputs['Object'], mp.inputs['Vector'])
        nt.links.new(mp.outputs['Vector'], n.inputs['Vector'])
    else:
        nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
    return n


def ramp(nt, src, a, b, lo=0.35, hi=0.65):
    r = nt.nodes.new('ShaderNodeValToRGB')
    r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = lo, hi
    r.color_ramp.elements[0].color, r.color_ramp.elements[1].color = (*a, 1), (*b, 1)
    nt.links.new(src, r.inputs['Fac'])
    return r


def bump(nt, bsdf, heights, strength):
    prev = None
    for h, dist in heights:
        bp = nt.nodes.new('ShaderNodeBump')
        bp.inputs['Strength'].default_value = strength
        bp.inputs['Distance'].default_value = dist
        nt.links.new(h, bp.inputs['Height'])
        if prev:
            nt.links.new(prev.outputs['Normal'], bp.inputs['Normal'])
        prev = bp
    nt.links.new(prev.outputs['Normal'], bsdf.inputs['Normal'])


def slate_mat(state):
    m, nt, b = nodes_mat('slate')
    dark = state == 0
    grain = noise(nt, 9.0, 8, 0.62)
    cleave = noise(nt, 5.0, 10, 0.72, stretch=(1.0, 2.5, 1.0))        # the layered, flaky surface of slate
    lo, hi = ((0.008, 0.009, 0.011), (0.022, 0.024, 0.028)) if dark else ((0.011, 0.014, 0.019), (0.034, 0.040, 0.052))
    col = ramp(nt, grain.outputs['Fac'], lo, hi, 0.3, 0.75)
    nt.links.new(col.outputs['Color'], b.inputs['Base Color'])
    rr = ramp(nt, cleave.outputs['Fac'], (0.72, 0.72, 0.72), (0.92, 0.92, 0.92), 0.4, 0.7)
    nt.links.new(rr.outputs['Color'], b.inputs['Roughness'])
    bump(nt, b, [(cleave.outputs['Fac'], 0.03), (grain.outputs['Fac'], 0.012)], 0.55)
    return m


def paint_mat(state):
    m, nt, b = nodes_mat('paint')
    wear = noise(nt, 14.0, 8, 0.7)
    base = (0.40, 0.38, 0.34) if state == 0 else (0.78, 0.72, 0.58)
    gone = (0.05, 0.06, 0.07) if state != 0 else (0.03, 0.035, 0.04)
    lo, hi = (0.58, 0.66) if state == 0 else (0.66, 0.74)
    col = ramp(nt, wear.outputs['Fac'], base, gone, lo, hi)                # paint flaked off in places
    nt.links.new(col.outputs['Color'], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value = 0.82
    bump(nt, b, [(wear.outputs['Fac'], 0.01)], 0.4)
    return m


def bronze_mat(state, polished=False):
    m, nt, b = nodes_mat('bronze')
    tc = nt.nodes.new('ShaderNodeTexCoord')
    vor = nt.nodes.new('ShaderNodeTexVoronoi')                           # hammer marks
    vor.inputs['Scale'].default_value = 75.0
    nt.links.new(tc.outputs['Object'], vor.inputs['Vector'])
    pat = noise(nt, 7.0, 6, 0.6)
    if state == 0:                                                       # tarnished to grey
        col = ramp(nt, pat.outputs['Fac'], (0.16, 0.155, 0.145), (0.05, 0.05, 0.048), 0.4, 0.7)
        b.inputs['Metallic'].default_value = 0.55
        b.inputs['Roughness'].default_value = 0.68
    else:
        bright = (0.30, 0.17, 0.075) if not polished else (0.9, 0.48, 0.18)
        col = ramp(nt, pat.outputs['Fac'], bright, (0.07, 0.065, 0.04), 0.45, 0.85)    # patina in patches
        b.inputs['Metallic'].default_value = 0.8 if polished else 1.0
        b.inputs['Roughness'].default_value = 0.3 if polished else 0.42
        if polished:                                                     # 6 and 8 must pop even under a dark sky
            b.inputs['Emission Color'].default_value = (1.0, 0.55, 0.22, 1)
            b.inputs['Emission Strength'].default_value = 0.22
    nt.links.new(col.outputs['Color'], b.inputs['Base Color'])
    if state == 2:                                                       # heated from within
        heat = noise(nt, 11.0, 4, 0.55)                                  # glowing in patches, like heated metal
        glow = ramp(nt, heat.outputs['Fac'], (0.0, 0.0, 0.0), (1.0, 0.25, 0.02), 0.42, 0.62)
        nt.links.new(glow.outputs['Color'], b.inputs['Emission Color'])
        b.inputs['Emission Strength'].default_value = 2.2
    if not polished:
        bump(nt, b, [(vor.outputs['Distance'], 0.02)], 0.1)
    return m


def mark_mat(state):
    m, nt, b = nodes_mat('mark')
    if state == 2:
        b.inputs['Base Color'].default_value = (1.0, 0.62, 0.25, 1)
        b.inputs['Emission Color'].default_value = (1.0, 0.55, 0.18, 1)
        b.inputs['Emission Strength'].default_value = 1.2
    else:
        b.inputs['Base Color'].default_value = (0.5, 0.47, 0.42, 1)
    b.inputs['Roughness'].default_value = 0.7
    return m


def assign(ob, mat):
    ob.data.materials.clear()
    ob.data.materials.append(mat)


# ---- one plaque ---------------------------------------------------------------------------------
def build(num, state):
    clear()
    sc = scene()
    hot = num in (6, 8)
    inner = HALF - RIM
    # the slate (its edge hides under the rim)
    slate = poly_curve('slate', [jagged(rounded_rect(HALF + 0.06, CORNER + 0.05, 6), seed=num * 7 + state)], TOP, 0.0, bevel=0.008)
    assign(slate, slate_mat(state))
    # the numeral: cut in, then filled (paint, or bronze for 6 and 8) a hair below the face
    size = 0.72 if hot else (0.62 if num < 10 else 0.47)        # 6 and 8 the biggest; two digits must fit
    bev = 0.006 if hot else 0.0                       # 6 and 8: polished metal with bevelled edges
    carve(slate, text(str(num), size, 0, LIFT, TOP, CARVE))    # (a bevelled cutter breaks the boolean)
    fill = text(str(num), size, 0, LIFT, TOP - CARVE * 0.5 - 0.004, CARVE * 0.5, bev)
    fill_mat = bronze_mat(state if state == 0 else 1, polished=True) if hot else paint_mat(state)
    assign(fill, fill_mat)
    # the odds: one dot for each way two dice make the number (2: 1 ... 7: 6), cut and filled alike
    dots = 6 - abs(7 - num)
    for i in range(dots):
        x = (i - (dots - 1) / 2) * DOT_GAP
        bpy.ops.mesh.primitive_cylinder_add(radius=DOT_R, depth=CARVE * 2, vertices=24, location=(x, DOT_Y, TOP))
        carve(slate, bpy.context.active_object)
        bpy.ops.mesh.primitive_cylinder_add(radius=DOT_R, depth=CARVE, vertices=24, location=(x, DOT_Y, TOP - CARVE * 0.5 - 0.004))
        assign(bpy.context.active_object, fill_mat)
    if state == 0:
        crack_decal()
    if state != 1:                                    # the output mark, lower right
        mk = '×0' if state == 0 else '×2'
        carve(slate, text(mk, 0.15, 0.285, -0.305, TOP, 0.012))     # clear of the odds dots
        mf = text(mk, 0.15, 0.285, -0.305, TOP - 0.009, 0.006)
        assign(mf, mark_mat(state))
    # the rim, with rivets
    rim = poly_curve('rim', [rounded_rect(HALF, CORNER), rounded_rect(inner, CORNER - RIM)[::-1]], (RIM_TOP + 0.02) / 2,
                     (RIM_TOP - 0.02) / 2 - 0.01, bevel=0.01)
    bm = bronze_mat(state)
    assign(rim, bm)
    c = HALF - RIM / 2
    for x, y in ((c - 0.03, c - 0.03), (-c + 0.03, c - 0.03), (c - 0.03, -c + 0.03), (-c + 0.03, -c + 0.03), (0, c), (0, -c), (c, 0), (-c, 0)):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.017, segments=12, ring_count=8, location=(x, y, RIM_TOP + 0.002))
        rv = bpy.context.active_object
        rv.scale.z = 0.55
        assign(rv, bm)
    for ob in sc.objects:
        if ob.type == 'MESH':
            for p in ob.data.polygons:
                p.use_smooth = False
    # a floor that only catches the plaque's shadow (it floats a little above the tile)
    bpy.ops.mesh.primitive_plane_add(size=6, location=(0, 0, -0.12))
    bpy.context.active_object.is_shadow_catcher = True
    # light: cool moonlight from the upper left, a warm lantern edge from the lower right
    world = bpy.data.worlds.new('w')
    world.use_nodes = True
    world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.045, 0.055, 0.08, 1)
    world.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.0
    sc.world = world
    for name, loc, energy, color, size_ in (('key', (-1.6, 2.2, 3.2), 520, (0.86, 0.9, 1.0), 2.2),
                                            ('warm', (2.6, -2.4, 1.2), 120, (1.0, 0.72, 0.45), 1.2)):
        ld = bpy.data.lights.new(name, 'AREA')
        ld.energy, ld.color, ld.size = energy * 0.62, color, size_
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        sc.collection.objects.link(lo)
    # camera: straight on, orthographic
    cd = bpy.data.cameras.new('cam')
    cd.type = 'ORTHO'
    cd.ortho_scale = 1.55
    cam = bpy.data.objects.new('cam', cd)
    cam.location = (0, 0, 4)
    sc.collection.objects.link(cam)
    sc.camera = cam
    r = sc.render
    r.engine = 'CYCLES'
    r.resolution_x = r.resolution_y = PX
    r.film_transparent = True
    r.image_settings.file_format = 'PNG'
    r.image_settings.color_mode = 'RGBA'
    sc.cycles.samples = 96
    sc.cycles.use_denoising = True
    sc.view_settings.view_transform = 'AgX'
    sc.view_settings.exposure = -0.45
    use_gpu()


def main():
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    jobs = [(int(args[0]), int(args[1]))] if len(args) >= 2 else [(n, s) for n in range(2, 13) if n != 7 for s in (0, 1, 2)]
    os.makedirs(OUT, exist_ok=True)
    for num, state in jobs:
        build(num, state)
        out = os.path.join(OUT, f'p_{num}_{state}.png')
        scene().render.filepath = out
        bpy.ops.render.render(write_still=True)
        print('PLAQUE', num, state, out)


main()
