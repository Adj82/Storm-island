"""Shared Blender toolkit for Stormbound Isles' art: scene, camera, light, materials and models.

Everything is built from code so any asset can be rebuilt, relit or recoloured consistently.
World units: a hex tile's circumradius is 1. Pointy-top hexes, axial (q, r) like the game:
x = sqrt(3) * (q + r / 2), y = -1.5 * r (Blender's +Y is the north / top of the board).
The camera looks north and down at a fixed elevation, orthographically, so a sprite rendered
once can be placed anywhere on the board by moving it in 2D.
"""
import json
import math
import os
import random

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, 'cache')
SQ3 = math.sqrt(3)
INR = SQ3 / 2
ELEVATION = math.radians(33)  # camera height angle above the horizon (low: the scenery shows behind)
SKIRT = -0.32                  # how far a tile's cliff sides go down
SEA_LEVEL = -0.3

PLAYER_COLOURS = {            # linear-ish RGB for cloth and lights
    'red': (0.62, 0.06, 0.03),
    'blue': (0.06, 0.24, 0.62),
    'gold': (0.78, 0.50, 0.04),
    'ivory': (0.80, 0.76, 0.66),
}

HEX_NORMALS = [Vector((math.cos(math.radians(a)), math.sin(math.radians(a)), 0)) for a in (0, 60, 120)]


def hex_center(q, r):
    return Vector((SQ3 * (q + r / 2), -1.5 * r, 0))


def hexdist(x, y):
    """0 at a tile's centre, 1 on its rim (hex metric, pointy-top, circumradius 1)."""
    return max(abs(x * n.x + y * n.y) for n in HEX_NORMALS) / INR


def hex_corners(radius=1.0, z=0.0, centre=(0, 0)):
    return [Vector((centre[0] + radius * math.cos(math.radians(30 + 60 * i)),
                    centre[1] + radius * math.sin(math.radians(30 + 60 * i)), z)) for i in range(6)]


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def fbm(x, y, scale=1.0, octaves=5, seed=0.0):
    return noise.fractal(Vector((x * scale + seed * 17.3, y * scale - seed * 9.1, seed)), 0.55, 2.0, octaves)


# ---- Scene -----------------------------------------------------------------------------------

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for c in list(bpy.data.collections):
        bpy.data.collections.remove(c)


def scene():
    return bpy.context.scene


def link(obj, coll=None):
    (coll or scene().collection).objects.link(obj)
    return obj


def use_gpu():
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for kind in ('HIP', 'OPTIX', 'CUDA', 'ONEAPI'):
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


def setup_render(width, height, samples=128, transparent=True, exposure=0.0):
    sc = scene()
    r = sc.render
    r.engine = 'CYCLES'
    r.resolution_x, r.resolution_y = int(width), int(height)
    r.resolution_percentage = 100
    r.film_transparent = transparent
    r.image_settings.file_format = 'PNG'
    r.image_settings.color_mode = 'RGBA' if transparent else 'RGB'
    sc.cycles.samples = samples
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.cycles.transparent_max_bounces = 8
    sc.cycles.caustics_reflective = False
    sc.cycles.caustics_refractive = False
    sc.view_settings.view_transform = 'AgX'
    try:
        sc.view_settings.look = 'AgX - Medium High Contrast'
    except TypeError:
        pass
    sc.view_settings.exposure = exposure
    use_gpu()


def camera(target=(0, 0, 0), width_units=2.0, el=ELEVATION):
    """Orthographic camera looking north and down at [target]; [width_units] across the frame."""
    data = bpy.data.cameras.new('cam')
    data.type = 'ORTHO'
    data.sensor_fit = 'HORIZONTAL'
    data.ortho_scale = width_units
    data.clip_start = 0.01
    data.clip_end = 200
    cam = bpy.data.objects.new('cam', data)
    fwd = Vector((0, math.cos(el), -math.sin(el)))
    cam.location = Vector(target) - fwd * 40
    cam.rotation_euler = (math.pi / 2 - el, 0, 0)
    link(cam)
    scene().camera = cam
    return cam


def project(point):
    """Pixel position of a world point in the current camera's render (y down)."""
    from bpy_extras.object_utils import world_to_camera_view
    bpy.context.view_layer.update()
    sc = scene()
    v = world_to_camera_view(sc, sc.camera, Vector(point))
    return (v.x * sc.render.resolution_x, (1 - v.y) * sc.render.resolution_y)


def lighting(sky='wasteland_clouds_puresky', sky_strength=0.42, sky_rotation=200,
             key=4.0, key_colour=(1.0, 0.60, 0.36), key_dir=(32, 225), rim=1.2,
             rim_colour=(0.50, 0.62, 1.0), rim_dir=(22, 40), background=(0.008, 0.010, 0.016)):
    """Stormy dusk: a low warm key light from the south-west, a cold rim from the north-east,
    and a cloudy evening sky for ambient light and reflections. key_dir/rim_dir are
    (elevation, azimuth) in degrees; azimuth is where the light comes FROM (0 = north, 90 = east)."""
    sc = scene()
    world = bpy.data.worlds.new('sky')
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputWorld')
    path = os.path.join(CACHE, 'hdri', f'{sky}.hdr')
    bg_sky = nt.nodes.new('ShaderNodeBackground')
    bg_sky.inputs['Strength'].default_value = sky_strength
    if os.path.exists(path):
        env = nt.nodes.new('ShaderNodeTexEnvironment')
        env.image = bpy.data.images.load(path, check_existing=True)
        tc = nt.nodes.new('ShaderNodeTexCoord')
        mp = nt.nodes.new('ShaderNodeMapping')
        mp.inputs['Rotation'].default_value[2] = math.radians(sky_rotation)
        nt.links.new(tc.outputs['Generated'], mp.inputs['Vector'])
        nt.links.new(mp.outputs['Vector'], env.inputs['Vector'])
        nt.links.new(env.outputs['Color'], bg_sky.inputs['Color'])
    else:
        bg_sky.inputs['Color'].default_value = (0.05, 0.05, 0.07, 1)
    # The camera itself sees a near-black backdrop; everything else sees the sky.
    bg_cam = nt.nodes.new('ShaderNodeBackground')
    bg_cam.inputs['Color'].default_value = (*background, 1)
    lp = nt.nodes.new('ShaderNodeLightPath')
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(lp.outputs['Is Camera Ray'], mix.inputs['Fac'])
    nt.links.new(bg_sky.outputs['Background'], mix.inputs[1])
    nt.links.new(bg_cam.outputs['Background'], mix.inputs[2])
    nt.links.new(mix.outputs['Shader'], out.inputs['Surface'])

    def sun(name, energy, colour, el_az, angle):
        d = bpy.data.lights.new(name, 'SUN')
        d.energy = energy
        d.color = colour
        d.angle = math.radians(angle)
        o = bpy.data.objects.new(name, d)
        el, az = map(math.radians, el_az)
        # direction the light travels: from (az) towards the opposite side, downwards
        src = Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
        o.rotation_euler = src.to_track_quat('Z', 'Y').to_euler()
        link(o)
        return o

    sun('key', key, key_colour, key_dir, 2.5)
    if rim:
        sun('rim', rim, rim_colour, rim_dir, 4.0)


def point_light(at, energy=0.4, colour=(1.0, 0.55, 0.2), radius=0.02):
    d = bpy.data.lights.new('pl', 'POINT')
    d.energy = energy
    d.color = colour
    d.shadow_soft_size = radius
    o = bpy.data.objects.new('pl', d)
    o.location = Vector(at)
    link(o)
    return o


def render(path, also_webp=None, quality=90):
    sc = scene()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    if also_webp:
        os.makedirs(os.path.dirname(also_webp), exist_ok=True)
        s = sc.render.image_settings
        fmt, mode = s.file_format, s.color_mode
        s.file_format = 'WEBP'
        s.quality = quality
        bpy.data.images['Render Result'].save_render(also_webp)
        s.file_format, s.color_mode = fmt, mode


# ---- Materials -------------------------------------------------------------------------------

_mat_cache = {}


def _img(path, colour=True):
    img = bpy.data.images.load(path, check_existing=True)
    if not colour:
        img.colorspace_settings.name = 'Non-Color'
    return img


def _tex_files(tid):
    d = os.path.join(CACHE, 'tex', tid)
    files = {}
    if os.path.isdir(d):
        for f in os.listdir(d):
            files[os.path.splitext(f)[0]] = os.path.join(d, f)
    return files


class Nodes:
    """Small helper around a material's node tree."""

    def __init__(self, mat):
        self.nt = mat.node_tree
        self.n = self.nt.nodes
        self.l = self.nt.links

    def new(self, kind, **inputs):
        node = self.n.new(kind)
        for k, v in inputs.items():
            if k.startswith('_'):
                setattr(node, k[1:], v)
            else:
                node.inputs[k].default_value = v
        return node

    def link(self, a, b):
        self.l.new(a, b)

    def ramp(self, stops, src=None):
        r = self.n.new('ShaderNodeValToRGB')
        els = r.color_ramp.elements
        els[0].position, els[0].color = stops[0][0], _rgba(stops[0][1])
        els[1].position, els[1].color = stops[-1][0], _rgba(stops[-1][1])
        for pos, col in stops[1:-1]:
            e = els.new(pos)
            e.color = _rgba(col)
        if src is not None:
            self.link(src, r.inputs['Fac'])
        return r

    def mix(self, fac, a, b):
        m = self.n.new('ShaderNodeMixRGB')
        _set_or_link(self, fac, m.inputs['Fac'])
        _set_or_link(self, a, m.inputs['Color1'])
        _set_or_link(self, b, m.inputs['Color2'])
        return m.outputs['Color']

    def math(self, op, a, b=None, clamp=False):
        m = self.n.new('ShaderNodeMath')
        m.operation = op
        m.use_clamp = clamp
        _set_or_link(self, a, m.inputs[0])
        if b is not None:
            _set_or_link(self, b, m.inputs[1])
        return m.outputs['Value']


def _rgba(c):
    return (*c, 1) if len(c) == 3 else tuple(c)


def _set_or_link(nodes, value, socket):
    if hasattr(value, 'is_output') or hasattr(value, 'links'):
        nodes.link(value, socket)
    elif isinstance(value, (tuple, list)):
        socket.default_value = _rgba(value) if len(socket.default_value) == 4 else value
    else:
        socket.default_value = value


def new_material(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    return m, Nodes(m)


def pbr_set(nd, tid, scale=1.0, coords=None, tint=None, brightness=1.0, blend=0.25, sat=None):
    """Colour, roughness and height outputs for a Poly Haven texture, box-projected (no UVs).
    Returns dict(color=, rough=, height=)."""
    files = _tex_files(tid)
    if coords is None:
        tc = nd.new('ShaderNodeTexCoord')
        coords = tc.outputs['Object']
    mp = nd.new('ShaderNodeMapping')
    mp.inputs['Scale'].default_value = (scale, scale, scale)
    nd.link(coords, mp.inputs['Vector'])
    out = {}

    def image(key, colour):
        if key not in files:
            return None
        t = nd.new('ShaderNodeTexImage', _projection='BOX', _projection_blend=blend)
        t.image = _img(files[key], colour)
        nd.link(mp.outputs['Vector'], t.inputs['Vector'])
        return t

    c = image('diff', True)
    if c is not None:
        col = c.outputs['Color']
        if sat is not None:
            hs = nd.new('ShaderNodeHueSaturation')
            hs.inputs['Saturation'].default_value = sat
            nd.link(col, hs.inputs['Color'])
            col = hs.outputs['Color']
        if tint is not None:
            # multiply by the tint, then lift back so the texture keeps its brightness
            mm = nd.n.new('ShaderNodeMixRGB')
            mm.blend_type = 'MULTIPLY'
            mm.inputs['Fac'].default_value = 1.0
            nd.link(col, mm.inputs['Color1'])
            mm.inputs['Color2'].default_value = _rgba(tint)
            col = mm.outputs['Color']
            brightness *= 1.0 / max(0.05, sum(tint[:3]) / 3)
        if brightness != 1.0:
            hsv = nd.new('ShaderNodeHueSaturation')
            hsv.inputs['Value'].default_value = brightness
            nd.link(col, hsv.inputs['Color'])
            col = hsv.outputs['Color']
        out['color'] = col
    r = image('rough', False)
    if r is not None:
        out['rough'] = r.outputs['Color']
    h = image('disp', False)
    if h is not None:
        out['height'] = h.outputs['Color']
    return out


def finish(nd, color, rough=0.8, height=None, bump=0.3, bump_distance=0.02, normal=None, extra=None):
    bsdf = nd.n.get('Principled BSDF')
    _set_or_link(nd, color, bsdf.inputs['Base Color'])
    _set_or_link(nd, rough, bsdf.inputs['Roughness'])
    if height is not None and bump > 0:
        b = nd.new('ShaderNodeBump', Strength=bump, Distance=bump_distance)
        nd.link(height, b.inputs['Height'])
        if normal is not None:
            nd.link(normal, b.inputs['Normal'])
        nd.link(b.outputs['Normal'], bsdf.inputs['Normal'])
    for k, v in (extra or {}).items():
        _set_or_link(nd, v, bsdf.inputs[k])
    return bsdf


def tex_material(name, tid, scale=1.0, rough=None, bump=0.35, tint=None, brightness=1.0, sat=None):
    key = (name, tid, scale)
    if key in _mat_cache:
        return _mat_cache[key]
    m, nd = new_material(name)
    s = pbr_set(nd, tid, scale, tint=tint, brightness=brightness, sat=sat)
    finish(nd, s.get('color', (0.2, 0.2, 0.2)), rough if rough is not None else s.get('rough', 0.8),
           s.get('height'), bump)
    _mat_cache[key] = m
    return m


def flat_material(name, colour, rough=0.6, metallic=0.0, emission=None, strength=0.0):
    m, nd = new_material(name)
    extra = {'Metallic': metallic}
    if emission is not None:
        extra['Emission Color'] = emission
        extra['Emission Strength'] = strength
    finish(nd, colour, rough, extra=extra)
    return m


def emissive(name, colour, strength=6.0):
    m, nd = new_material(name)
    nd.n.remove(nd.n['Principled BSDF'])
    em = nd.new('ShaderNodeEmission', Strength=strength)
    em.inputs['Color'].default_value = _rgba(colour)
    nd.link(em.outputs['Emission'], nd.n['Material Output'].inputs['Surface'])
    return m


def cloth_material(name, colour):
    m, nd = new_material(name)
    tc = nd.new('ShaderNodeTexCoord')
    wave = nd.new('ShaderNodeTexNoise', Scale=60.0, Detail=4.0)
    nd.link(tc.outputs['Object'], wave.inputs['Vector'])
    shade = nd.ramp([(0.3, tuple(c * 0.75 for c in colour)), (0.7, colour)], wave.outputs['Fac'])
    finish(nd, shade.outputs['Color'], 0.85, extra={'Sheen Weight': 0.4})
    return m


def water_material(name='water', deep=(0.004, 0.012, 0.016), rough=0.05, wave_scale=10.0, bump=0.25, murky=None,
                   clear=False, absorb=(0.10, 0.32, 0.30), density=9.0, scatter=None):
    """Opaque dark water, or with clear=True see-through water whose colour deepens with depth
    (give the water object real thickness down past the ground so depth reads)."""
    m, nd = new_material(name)
    tc = nd.new('ShaderNodeTexCoord')
    n1 = nd.new('ShaderNodeTexNoise', Scale=wave_scale, Detail=8.0, Roughness=0.55)
    nd.link(tc.outputs['Object'], n1.inputs['Vector'])
    col = murky or deep
    extra = {'Specular IOR Level': 0.6}
    if clear:
        extra.update({'Transmission Weight': 1.0, 'IOR': 1.333})
        col = (1, 1, 1)
        vol = nd.new('ShaderNodeVolumeAbsorption', Density=density)
        vol.inputs['Color'].default_value = _rgba(absorb)
        out = vol.outputs['Volume']
        if scatter is not None:
            sc = nd.new('ShaderNodeVolumeScatter', Density=density * 0.15)
            sc.inputs['Color'].default_value = _rgba(scatter)
            add = nd.new('ShaderNodeAddShader')
            nd.link(vol.outputs['Volume'], add.inputs[0])
            nd.link(sc.outputs['Volume'], add.inputs[1])
            out = add.outputs['Shader']
        nd.link(out, nd.n['Material Output'].inputs['Volume'])
    bsdf = finish(nd, col, rough, n1.outputs['Fac'], bump, 0.02, extra=extra)
    if clear:
        # Cycles treats refractive surfaces as opaque for shadow rays (no caustics), which would
        # leave everything under the water black: let shadow rays pass straight through the
        # surface (the volume still tints them on the way down).
        lp = nd.new('ShaderNodeLightPath')
        tr = nd.new('ShaderNodeBsdfTransparent')
        mix = nd.new('ShaderNodeMixShader')
        nd.link(lp.outputs['Is Shadow Ray'], mix.inputs['Fac'])
        nd.link(bsdf.outputs['BSDF'], mix.inputs[1])
        nd.link(tr.outputs['BSDF'], mix.inputs[2])
        nd.link(mix.outputs['Shader'], nd.n['Material Output'].inputs['Surface'])
    return m


def lava_material(name='lava'):
    m, nd = new_material(name)
    tc = nd.new('ShaderNodeTexCoord')
    vor = nd.new('ShaderNodeTexVoronoi', Scale=14.0)
    nd.link(tc.outputs['Object'], vor.inputs['Vector'])
    cracks = nd.ramp([(0.0, (1, 1, 1)), (0.06, (0, 0, 0))], vor.outputs['Distance'])
    hot = nd.mix(cracks.outputs['Color'], (0.02, 0.018, 0.016), (1.0, 0.25, 0.02))
    em = nd.math('MULTIPLY', cracks.outputs['Color'], 25.0)
    finish(nd, hot, 0.7, extra={'Emission Color': (1.0, 0.22, 0.02), 'Emission Strength': 0.0})
    bsdf = nd.n['Principled BSDF']
    nd.link(em, bsdf.inputs['Emission Strength'])
    return m


def terrain_material(name, layers, mask_fn=None, fissures=None):
    """A ground material mixing up to 3 texture layers by slope/height/noise masks.
    layers: list of dict(tid=, scale=, tint=, brightness=, bump=) — base first.
    Each further layer has a 'mask' recipe: ('slope', lo, hi) | ('height', lo, hi) | ('noise', scale, lo, hi).
    fissures: dict(scale=, width=, strength=, colour=, patch=(scale, lo, hi)) adds glowing cracks (lava
    under ash) along the edges of a cell pattern, only where a noise patch mask allows."""
    m, nd = new_material(name)
    tc = nd.new('ShaderNodeTexCoord')
    coords = tc.outputs['Object']
    base = pbr_set(nd, layers[0]['tid'], layers[0].get('scale', 1.0), coords,
                   layers[0].get('tint'), layers[0].get('brightness', 1.0), sat=layers[0].get('sat'))
    color, rough, height = base.get('color'), base.get('rough', 0.8), base.get('height')
    geo = nd.new('ShaderNodeNewGeometry')
    sep = nd.new('ShaderNodeSeparateXYZ')
    nd.link(geo.outputs['Normal'], sep.inputs['Vector'])
    pos = nd.new('ShaderNodeSeparateXYZ')
    nd.link(coords, pos.inputs['Vector'])
    for layer in layers[1:]:
        s = pbr_set(nd, layer['tid'], layer.get('scale', 1.0), coords, layer.get('tint'), layer.get('brightness', 1.0),
                    sat=layer.get('sat'))
        kind = layer['mask'][0]
        if kind == 'slope':
            fac = nd.ramp([(layer['mask'][1], (1, 1, 1)), (layer['mask'][2], (0, 0, 0))], sep.outputs['Z']).outputs['Color']
        elif kind == 'height':
            fac = nd.ramp([(layer['mask'][1], (0, 0, 0)), (layer['mask'][2], (1, 1, 1))], pos.outputs['Z']).outputs['Color']
        elif kind == 'lowheight':
            fac = nd.ramp([(layer['mask'][1], (1, 1, 1)), (layer['mask'][2], (0, 0, 0))], pos.outputs['Z']).outputs['Color']
        else:
            nz = nd.new('ShaderNodeTexNoise', Scale=layer['mask'][1], Detail=6.0)
            nd.link(coords, nz.inputs['Vector'])
            fac = nd.ramp([(layer['mask'][2], (0, 0, 0)), (layer['mask'][3], (1, 1, 1))], nz.outputs['Fac']).outputs['Color']
        if 'color' in s:
            color = nd.mix(fac, color, s['color'])
        if 'rough' in s:
            rough = nd.mix(fac, rough, s['rough'])
        if 'height' in s and height is not None:
            height = nd.mix(fac, height, s['height'])
    if fissures:
        vor = nd.new('ShaderNodeTexVoronoi', Scale=fissures.get('scale', 6.0), _feature='DISTANCE_TO_EDGE')
        warp = nd.new('ShaderNodeTexNoise', Scale=3.0, Detail=4.0)
        nd.link(coords, warp.inputs['Vector'])
        wv = nd.new('ShaderNodeVectorMath', _operation='MULTIPLY_ADD')
        nd.link(warp.outputs['Color'], wv.inputs[0])
        wv.inputs[1].default_value = (0.12, 0.12, 0.12)
        shift = nd.new('ShaderNodeVectorMath', _operation='ADD')
        nd.link(coords, shift.inputs[0])
        shift.inputs[1].default_value = fissures.get('offset', (0.0, 0.0, 0.0))
        nd.link(shift.outputs['Vector'], wv.inputs[2])
        nd.link(wv.outputs['Vector'], vor.inputs['Vector'])
        crack = nd.ramp([(0.0, (1, 1, 1)), (fissures.get('width', 0.035), (0, 0, 0))], vor.outputs['Distance'])
        ps, plo, phi = fissures.get('patch', (2.0, 0.45, 0.6))
        pn = nd.new('ShaderNodeTexNoise', Scale=ps, Detail=3.0)
        nd.link(coords, pn.inputs['Vector'])
        patch = nd.ramp([(plo, (0, 0, 0)), (phi, (1, 1, 1))], pn.outputs['Fac'])
        glow = nd.math('MULTIPLY', crack.outputs['Color'], patch.outputs['Color'], clamp=True)
        # the crack itself is dark rock round a bright seam
        color = nd.mix(glow, color, (0.05, 0.012, 0.004))
        bsdf = finish(nd, color, rough, height, layers[0].get('bump', 0.35),
                      extra={'Emission Color': fissures.get('colour', (1.0, 0.28, 0.03))})
        nd.link(nd.math('MULTIPLY', glow, fissures.get('strength', 12.0)), bsdf.inputs['Emission Strength'])
        return m
    finish(nd, color, rough, height, layers[0].get('bump', 0.35))
    return m


# ---- Mesh helpers ----------------------------------------------------------------------------

def mesh_object(name, bm, materials=(), smooth=True, coll=None):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for mat in materials:
        me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = smooth
    obj = bpy.data.objects.new(name, me)
    return link(obj, coll)


def hex_tile(name, height_fn, top_mat, side_mat, cuts=72, skirt=SKIRT, wobble=0.012, seed=0, coll=None,
             extra_mats=(), classify=None):
    """A hex tile: a subdivided top shaped by height_fn(x, y) and cliff sides down to [skirt].
    The rim (hexdist > ~0.85) should stay near z = 0 so buildings and passages sit level."""
    bm = bmesh.new()
    centre = bm.verts.new((0, 0, 0))
    rim = [bm.verts.new(c) for c in hex_corners()]
    for i in range(6):
        bm.faces.new((centre, rim[i], rim[(i + 1) % 6]))
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
    for v in bm.verts:
        v.co.z = height_fn(v.co.x, v.co.y)
    for f in bm.faces:
        f.material_index = 0
        f.smooth = True
    boundary = [e for e in bm.edges if e.is_boundary]
    ext = bmesh.ops.extrude_edge_only(bm, edges=boundary)
    new_verts = [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]
    rng = random.Random(seed)
    for v in new_verts:
        v.co.z = skirt
    for f in [g for g in ext['geom'] if isinstance(g, bmesh.types.BMFace)]:
        f.material_index = 1
        f.smooth = False
    # rough up the cliff face with a few intermediate rows
    side_faces = [f for f in bm.faces if f.material_index == 1]
    side_edges = list({e for f in side_faces for e in f.edges
                       if abs(e.verts[0].co.z - e.verts[1].co.z) > 0.05})
    res = bmesh.ops.subdivide_edges(bm, edges=side_edges, cuts=5, use_grid_fill=True)
    for v in [g for g in res['geom_inner'] if isinstance(g, bmesh.types.BMVert)]:
        n = Vector((v.co.x, v.co.y, 0)).normalized()
        v.co += n * (noise.noise(v.co * 9 + Vector((seed, 0, 0))) * wobble)
    if classify is not None:
        bm.normal_update()
        for f in bm.faces:
            if f.material_index == 0:
                c = f.calc_center_median()
                k = classify(c.x, c.y, c.z, f.normal.z)
                if k is not None:
                    f.material_index = 2 + k
    me_obj = mesh_object(name, bm, [top_mat, side_mat, *extra_mats], True, coll)
    for p in me_obj.data.polygons:
        p.use_smooth = p.material_index != 1
    return me_obj


def displace(obj, tid, strength=0.03, scale=1.0, group=None):
    files = _tex_files(tid)
    if 'disp' not in files:
        return
    tex = bpy.data.textures.new(f'disp_{tid}', 'IMAGE')
    tex.image = _img(files['disp'], False)
    tex.extension = 'REPEAT'
    tex.repeat_x = tex.repeat_y = 1
    mod = obj.modifiers.new('disp', 'DISPLACE')
    mod.texture = tex
    mod.texture_coords = 'LOCAL'
    mod.strength = strength
    mod.mid_level = 0.5
    if group:
        mod.vertex_group = group
    return mod


def weight_group(obj, name, fn):
    g = obj.vertex_groups.new(name=name)
    for v in obj.data.vertices:
        w = max(0.0, min(1.0, fn(v.co.x, v.co.y, v.co.z)))
        if w > 0:
            g.add([v.index], w, 'REPLACE')
    return g


def scatter(obj, name, instance, count, group=None, size=1.0, size_random=0.4, seed=0,
            rotate=True, tilt=0.0, collection=False):
    """Instance [instance] (object or collection) over [obj]'s top faces, density by vertex group."""
    mod = obj.modifiers.new(name, 'PARTICLE_SYSTEM')
    psys = obj.particle_systems[-1]
    psys.seed = seed
    s = psys.settings
    s.name = name
    s.type = 'HAIR'
    s.use_advanced_hair = True
    s.count = count
    s.hair_length = 1.0
    s.emit_from = 'FACE'
    s.use_emit_random = True
    s.userjit = 0
    s.distribution = 'RAND'
    if collection:
        s.render_type = 'COLLECTION'
        s.instance_collection = instance
        s.use_collection_pick_random = True
    else:
        s.render_type = 'OBJECT'
        s.instance_object = instance
    s.particle_size = size
    s.size_random = size_random
    s.use_rotations = True
    s.rotation_mode = 'GLOB_Z'
    s.phase_factor_random = 2.0 if rotate else 0.0
    s.rotation_factor_random = tilt
    s.use_rotation_instance = True
    s.use_scale_instance = True
    if group:
        psys.vertex_group_density = group
    return psys


def hide_source(obj):
    obj.hide_render = True
    obj.hide_viewport = True


def instance_collection(name):
    c = bpy.data.collections.new(name)
    return c


# ---- Primitive builders (return bmesh-built objects) ------------------------------------------

def box(name, size, at=(0, 0, 0), mat=None, bevel=0.0, rot=0.0, coll=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, affect='EDGES')
    obj = mesh_object(name, bm, [mat] if mat else [], smooth=False, coll=coll)
    obj.location = Vector(at)
    obj.rotation_euler.z = rot
    return obj


def cylinder(name, radius, depth, at=(0, 0, 0), mat=None, segments=16, cap=True, coll=None, radius2=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segments,
                          radius1=radius, radius2=radius if radius2 is None else radius2, depth=depth)
    obj = mesh_object(name, bm, [mat] if mat else [], smooth=True, coll=coll)
    obj.location = Vector(at)
    return obj


def cone(name, r1, r2, depth, at=(0, 0, 0), mat=None, segments=12, coll=None):
    return cylinder(name, r1, depth, at, mat, segments, True, coll, radius2=r2)


def rock(name, size, seed, mat, at=(0, 0, 0), squash=0.7, rough=0.35, coll=None):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    off = Vector((seed * 3.1, seed * 1.7, seed * 0.3))
    for v in bm.verts:
        d = noise.noise(v.co * 1.6 + off) * rough + noise.noise(v.co * 4.0 + off) * rough * 0.35
        v.co *= (1 + d)
        v.co.z *= squash
    bmesh.ops.scale(bm, vec=Vector((size, size, size)), verts=bm.verts)
    obj = mesh_object(name, bm, [mat], smooth=True, coll=coll)
    obj.location = Vector(at)
    obj.rotation_euler.z = seed * 1.3
    return obj


def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def apply_transforms(obj):
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)


def save_manifest(path, data):
    old = {}
    if os.path.exists(path):
        with open(path, encoding='utf-8') as f:
            old = json.load(f)
    old.update(data)
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(old, f, indent=1, sort_keys=True)
