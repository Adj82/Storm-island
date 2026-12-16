"""Shared pieces for the real-time 3D board (tiles that the game loads as glTF and shows with a
free camera). Run inside Blender, either the live session (via MCP) or headless.

Rules every tile follows so it exports cleanly and fits the board:
- A tile is a pointy-top hexagon with circumradius 1 (the game's hex size), centred on the
  origin, its ground at z = 0 near the rim. Neighbouring tiles sit sqrt(3) apart.
- Materials are plain Principled BSDFs: image textures on the mesh's UV map, optionally
  multiplied by the vertex colour 'Col'. glTF exports exactly that (three.js multiplies
  COLOR_0 too), so what Blender shows is what the game shows. No procedural nodes.
- Nothing tall stands within the outer strip (hexdist > RIM_CLEAR): corners and edges are
  where Inns, Guildhalls and Passages go, and they must stay visible.
"""
import math
import os
import random

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

HERE = os.path.dirname(os.path.abspath(__file__))
ART = os.path.normpath(os.path.join(HERE, '..'))
TEX = os.path.join(ART, 'cache', 'tex')
OUT = os.path.join(ART, 'out', 'board3d')

SQ3 = math.sqrt(3)
INR = SQ3 / 2
TOP_R = 0.975        # the ground's corner radius (a thin seam shows between tiles)
SIDE_R = 0.99        # the cliff's corner radius
BOTTOM = -0.62       # how far the block goes down (well under the sea)
SEA = -0.30          # sea level: 0.3 of cliff shows above the water
RIM_CLEAR = 0.80     # hexdist beyond which only low things (grass, pebbles) may stand
# The worn cart tracks along every edge and the crossroads at every corner (painted on the ground in
# the viewer, track.js, which uses the same numbers): nothing is scattered on them.
TRACK_W = 0.085      # a track's half: from the true hex edge inwards (the seam's half included)
CROSS_R = 0.17       # a crossroads: the worn patch round each corner

_NORMALS = [Vector((math.cos(math.radians(a)), math.sin(math.radians(a)), 0)) for a in (0, 60, 120)]


# ---- Geometry helpers ------------------------------------------------------------------------

def hexdist(x, y):
    """0 at the centre, 1 on the rim of a circumradius-1 pointy-top hex."""
    return max(abs(x * n.x + y * n.y) for n in _NORMALS) / INR


def corners(r=1.0, z=0.0):
    return [Vector((r * math.cos(math.radians(30 + 60 * i)), r * math.sin(math.radians(30 + 60 * i)), z))
            for i in range(6)]


def smoothstep(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def fbm(x, y, scale=1.0, octaves=4, seed=0.0):
    total, amp, freq = 0.0, 1.0, scale
    for i in range(octaves):
        total += amp * noise.noise(Vector((x * freq, y * freq, seed + i * 7.3)))
        amp *= 0.5
        freq *= 2.0
    return total


def seg_dist(p, a, b):
    p, a, b = Vector(p), Vector(a), Vector(b)
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))
    return (p - (a + ab * t)).length


# ---- Scene housekeeping ----------------------------------------------------------------------

def clear():
    """Empty the open file without resetting Blender (a factory reset would stop the MCP add-on)."""
    RESERVED.clear()
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for c in list(bpy.data.collections):
        bpy.data.collections.remove(c)
    for blocks in (bpy.data.meshes, bpy.data.materials, bpy.data.lights, bpy.data.cameras,
                   bpy.data.worlds, bpy.data.node_groups, bpy.data.textures):
        for b in list(blocks):
            if b.users == 0:
                blocks.remove(b)


def collection(name, hidden=False):
    c = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if c.name not in bpy.context.scene.collection.children:
        bpy.context.scene.collection.children.link(c)
    c.hide_viewport = hidden
    c.hide_render = hidden
    return c


# ---- Materials (glTF-safe) -------------------------------------------------------------------

def tex_files(tid):
    d = os.path.join(TEX, tid)
    return {os.path.splitext(f)[0]: os.path.join(d, f) for f in os.listdir(d)} if os.path.isdir(d) else {}


def _img(path, colour=True):
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = 'sRGB' if colour else 'Non-Color'
    return img


def brightened(path, mean=0.7, grey=False):
    """A copy of a colour texture scaled so its average is [mean], saved beside it once.
    glTF can only darken a texture (base colour factor <= 1), so a dark photo texture that
    has to carry a bright vertex colour (straw, sand) is lifted here and kept as detail.
    [grey]: drop the photo's own hue too (every cached rock is warm brown), so the vertex
    colour alone decides it (cool slate grey)."""
    out = os.path.join(os.path.dirname(path), 'diff_m%02d%s.jpg' % (round(mean * 100), 'g' if grey else ''))
    if not os.path.exists(out):
        import numpy as np
        src = bpy.data.images.load(path, check_existing=True)
        w, h = src.size
        px = np.empty(w * h * 4, dtype=np.float32)
        src.pixels.foreach_get(px)
        px = px.reshape(-1, 4)
        if grey:
            px[:, :3] = (px[:, :3] @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32))[:, None]
        px[:, :3] = np.clip(px[:, :3] * (mean / max(1e-3, float(px[:, :3].mean()))), 0, 1)
        dst = bpy.data.images.new('_bright', w, h)
        dst.pixels.foreach_set(px.ravel())
        dst.filepath_raw, dst.file_format = out, 'JPEG'
        dst.save()
        bpy.data.images.remove(dst)
    return out


def material(name, tex=None, colour=(0.8, 0.8, 0.8), rough=0.7, normal=0.8, vcol=True,
             emission=None, strength=0.0, metallic=0.0, gain=None, grey=False):
    """A Principled material: [tex]'s colour (or [colour]) times the vertex colour 'Col',
    constant roughness (rain makes most things wetter than their texture says) and the
    texture's normal map. [gain]: lift the texture to this average first, [grey]: and drop its
    hue (see brightened)."""
    m = bpy.data.materials.get(name)
    if m is not None:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, link = m.node_tree.nodes, m.node_tree.links.new
    bsdf = next(x for x in n if x.type == 'BSDF_PRINCIPLED')
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metallic
    base = None
    files = tex_files(tex) if tex else {}
    if 'diff' in files:
        t = n.new('ShaderNodeTexImage')
        t.image = _img(brightened(files['diff'], gain, grey) if gain else files['diff'])
        base = t.outputs['Color']
    if 'nor_gl' in files and normal > 0:
        t = n.new('ShaderNodeTexImage')
        t.image = _img(files['nor_gl'], False)
        nm = n.new('ShaderNodeNormalMap')
        nm.inputs['Strength'].default_value = normal
        link(t.outputs['Color'], nm.inputs['Color'])
        link(nm.outputs['Normal'], bsdf.inputs['Normal'])
    if vcol:
        ca = n.new('ShaderNodeVertexColor')
        ca.layer_name = 'Col'
        if base is None:
            base = ca.outputs['Color']
        else:
            # The glTF exporter only keeps vertex colours it recognises: a Mix node in RGBA
            # multiply mode (what its own importer builds), not the legacy MixRGB node.
            mix = n.new('ShaderNodeMix')
            mix.data_type = 'RGBA'
            mix.blend_type = 'MULTIPLY'
            mix.inputs[0].default_value = 1.0
            link(base, mix.inputs[6])
            link(ca.outputs['Color'], mix.inputs[7])
            base = mix.outputs[2]
    if base is not None:
        link(base, bsdf.inputs['Base Color'])
    else:
        bsdf.inputs['Base Color'].default_value = (*colour, 1)
    if emission is not None:
        bsdf.inputs['Emission Color'].default_value = (*emission, 1)
        bsdf.inputs['Emission Strength'].default_value = strength
    return m


# ---- Mesh helpers ----------------------------------------------------------------------------

def box_uv(bm, scale=1.0, faces=None):
    """Box-project UVs (each face takes the two axes its normal is not facing)."""
    uv = bm.loops.layers.uv.verify()
    for f in faces or bm.faces:
        nx, ny, nz = (abs(c) for c in f.normal)
        for lp in f.loops:
            co = lp.vert.co
            if nz >= nx and nz >= ny:
                lp[uv].uv = (co.x * scale, co.y * scale)
            elif nx >= ny:
                lp[uv].uv = (co.y * scale, co.z * scale)
            else:
                lp[uv].uv = (co.x * scale, co.z * scale)


def paint(bm, fn):
    """Vertex colour 'Col' per face corner: fn(co, normal, face) -> (r, g, b) linear."""
    layer = bm.loops.layers.float_color.get('Col') or bm.loops.layers.float_color.new('Col')
    for f in bm.faces:
        for lp in f.loops:
            c = fn(lp.vert.co, f.normal, f)
            lp[layer] = (*c, 1.0)


def mesh_object(name, bm, mats, coll=None, smooth=True, flat=()):
    """[flat]: material indices drawn faceted (leaf clumps, rock) whatever [smooth] says."""
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    for p in me.polygons:
        p.use_smooth = smooth and p.material_index not in flat
    if 'Col' in me.color_attributes:
        me.color_attributes.active_color = me.color_attributes['Col']
        me.color_attributes.render_color_index = me.color_attributes.find('Col')
    obj = bpy.data.objects.new(name, me)
    (coll or bpy.context.scene.collection).objects.link(obj)
    return obj


def place(proto, coll, at, rot=0.0, scale=1.0, name=None):
    """A copy of [proto] sharing its mesh (exported once, drawn many times)."""
    o = bpy.data.objects.new(name or proto.name, proto.data)
    o.location = Vector(at)
    o.rotation_euler = (0, 0, rot)
    o.scale = (scale, scale, scale)
    coll.objects.link(o)
    return o


def cone_into(bm, r1, r2, depth, segs, at=(0, 0, 0), rot=None, cap=True):
    """Add a cone/cylinder to [bm]; returns its new faces."""
    before = set(bm.faces)
    mat = Matrix.Translation(Vector(at))
    if rot is not None:
        mat = mat @ rot
    mat = mat @ Matrix.Translation((0, 0, depth / 2))
    ret = bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=True, segments=segs, radius1=r1, radius2=r2,
                                depth=depth, matrix=mat)
    if r2 == 0 or r1 == 0:   # the pointed end is a ring of identical verts: merge it into a tip
        bmesh.ops.remove_doubles(bm, verts=ret['verts'], dist=1e-6)
    return [f for f in bm.faces if f not in before and f.is_valid]


def blob_into(bm, radius, at, seed, squash=0.8, rough=0.3, subdiv=2):
    before = set(bm.faces)
    ret = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    off = Vector((seed * 3.1, seed * 1.7, seed * 0.3))
    for v in ret['verts']:
        d = noise.noise(v.co * 1.5 + off) * rough + noise.noise(v.co * 3.5 + off) * rough * 0.4
        v.co *= radius * (1 + d)
        v.co.z *= squash
        v.co += Vector(at)
    return [f for f in bm.faces if f not in before]


# ---- The tile block --------------------------------------------------------------------------

def plinth(name, height_fn, mats, coll, classify=None, colour_top=None, colour_side=None,
           cuts=28, seed=0, top_uv=2.5, side_uv=1.4, side_rows=5):
    """The tile: a ground surface shaped by height_fn(x, y) (keep it ~0 near the rim) on a
    rocky block. mats = [ground, cliff, *extra]; classify(x, y) may return an extra index
    (2, 3...) for ground faces. colour_top/side(co, normal) give the vertex colour."""
    bm = bmesh.new()
    centre = bm.verts.new((0, 0, 0))
    rim = [bm.verts.new(c) for c in corners(TOP_R)]
    for i in range(6):
        bm.faces.new((centre, rim[i], rim[(i + 1) % 6]))
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=cuts, use_grid_fill=True)
    for v in bm.verts:
        v.co.z = height_fn(v.co.x, v.co.y)
    for f in bm.faces:
        c = f.calc_center_median()
        f.material_index = (classify(c.x, c.y) if classify else None) or 0
    top_faces = set(bm.faces)

    # a crumbly lip, then the cliff straight down
    boundary = [e for e in bm.edges if e.is_boundary]
    ext = bmesh.ops.extrude_edge_only(bm, edges=boundary)
    lip = [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]
    for v in lip:
        v.co.x *= SIDE_R / TOP_R
        v.co.y *= SIDE_R / TOP_R
        v.co.z = -0.035
    lip_edges = [e for e in bm.edges if e.is_boundary]
    ext = bmesh.ops.extrude_edge_only(bm, edges=lip_edges)
    for v in [g for g in ext['geom'] if isinstance(g, bmesh.types.BMVert)]:
        v.co.z = BOTTOM
    side_faces = [f for f in bm.faces if f not in top_faces]
    tall = list({e for f in side_faces for e in f.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > 0.2})
    res = bmesh.ops.subdivide_edges(bm, edges=tall, cuts=side_rows, use_grid_fill=True)
    for v in [g for g in res['geom_inner'] if isinstance(g, bmesh.types.BMVert)]:
        out = Vector((v.co.x, v.co.y, 0)).normalized()
        n = noise.noise(v.co * 6 + Vector((seed, 0, 0))) * 0.5 + noise.noise(v.co * 17) * 0.25
        v.co -= out * (abs(n) * 0.03)    # only inwards: blocks must never overlap their neighbours
    side_faces = [f for f in bm.faces if f not in top_faces]
    for f in side_faces:
        f.material_index = 1

    # UVs: ground straight down; cliff unrolled around each side
    uv = bm.loops.layers.uv.verify()
    for f in top_faces:
        for lp in f.loops:
            lp[uv].uv = (lp.vert.co.x * top_uv, lp.vert.co.y * top_uv)
    for f in side_faces:
        c = f.calc_center_median()
        k = int(((math.degrees(math.atan2(c.y, c.x)) % 360) // 60))   # side between corners k and k+1
        a0, a1 = corners(1.0)[k], corners(1.0)[(k + 1) % 6]
        tangent = (a1 - a0).normalized()
        for lp in f.loops:
            lp[uv].uv = ((k + (lp.vert.co - a0).dot(tangent)) * side_uv, lp.vert.co.z * side_uv)

    bm.normal_update()

    def colour(co, nrm, f):
        fn = colour_top if f in top_faces else colour_side
        return fn(co, nrm) if fn else (1.0, 1.0, 1.0)

    paint(bm, colour)
    obj = mesh_object(name, bm, mats, coll)
    for p in obj.data.polygons:
        p.use_smooth = p.material_index != 1
    return obj


# ---- Preview: the night storm from the art direction -----------------------------------------

def night_storm(sea=True):
    """Moonlight from the upper right, a dark sky and a black sea (design_refs/board/00_base)."""
    sc = bpy.context.scene
    try:
        sc.render.engine = 'BLENDER_EEVEE'
    except TypeError:
        pass
    ee = sc.eevee
    for attr, val in (('use_gtao', True), ('gtao_distance', 0.25), ('use_bloom', True),
                      ('bloom_intensity', 0.03), ('bloom_threshold', 1.2), ('use_ssr', True),
                      ('use_soft_shadows', True), ('shadow_cube_size', '1024'),
                      ('shadow_cascade_size', '2048'), ('taa_render_samples', 64)):
        if hasattr(ee, attr):
            setattr(ee, attr, val)
    sc.view_settings.view_transform = 'AgX'
    try:
        sc.view_settings.look = 'AgX - Medium High Contrast'
    except TypeError:
        pass
    sc.view_settings.exposure = 0.3

    world = bpy.data.worlds.get('night') or bpy.data.worlds.new('night')
    sc.world = world
    world.use_nodes = True
    bg = next(x for x in world.node_tree.nodes if x.type == 'BACKGROUND')
    bg.inputs['Color'].default_value = (0.030, 0.038, 0.060, 1)
    bg.inputs['Strength'].default_value = 1.0

    stage = collection('stage')
    moon = bpy.data.lights.new('moon', 'SUN')
    moon.energy = 3.6
    moon.color = (0.62, 0.72, 1.0)
    moon.angle = math.radians(3)
    o = bpy.data.objects.new('moon', moon)
    el, az = math.radians(38), math.radians(40)      # from the north-east: top right on screen
    src = Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
    o.rotation_euler = src.to_track_quat('Z', 'Y').to_euler()
    stage.objects.link(o)

    fill = bpy.data.lights.new('skyfill', 'SUN')     # the storm clouds' blue glow, from behind the viewer
    fill.energy = 1.1
    fill.color = (0.42, 0.52, 0.85)
    fill.angle = math.radians(30)
    o = bpy.data.objects.new('skyfill', fill)
    o.rotation_euler = Vector((-0.25, -0.75, 0.62)).normalized().to_track_quat('Z', 'Y').to_euler()
    stage.objects.link(o)

    if sea:
        bm = bmesh.new()
        bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=30)
        m = material('sea', colour=(0.006, 0.010, 0.016), rough=0.08, vcol=False)
        s = mesh_object('sea', bm, [m], stage)
        s.location.z = SEA
    return stage


def cameras(target=(0, 0, 0.08), lens=50):
    """The three views the game's camera moves between: top, a 40° three-quarter, a low 20°."""
    stage = collection('stage')
    made = {}
    for name, el, dist in (('cam_top', 89.9, 6.0), ('cam_34', 40.0, 4.8), ('cam_low', 20.0, 4.6)):
        data = bpy.data.cameras.new(name)
        data.lens = lens
        data.clip_start = 0.05
        data.clip_end = 100
        cam = bpy.data.objects.new(name, data)
        e = math.radians(el)
        cam.location = Vector(target) + Vector((0, -math.cos(e), math.sin(e))) * dist
        cam.rotation_euler = (math.pi / 2 - e, 0, 0)
        stage.objects.link(cam)
        made[name] = cam
    bpy.context.scene.camera = made['cam_34']
    r = bpy.context.scene.render
    r.resolution_x, r.resolution_y, r.resolution_percentage = 1600, 900, 100
    return made


RESERVED = []        # (x, y, r): spots a tile keeps for its everyday-life props (lived_tiles.py)


def reserve(spots):
    RESERVED.extend(spots)


def on_track(x, y, r=0.0):
    """Whether something of radius r at (x, y) would stand on a track or a crossroads, or on a
    reserved spot."""
    if any((x - sx) ** 2 + (y - sy) ** 2 < (sr + r) ** 2 for sx, sy, sr in RESERVED):
        return True
    if INR * (1 - hexdist(x, y)) < TRACK_W + 0.012 + r * 0.5:
        return True
    return any((x - c.x) ** 2 + (y - c.y) ** 2 < (CROSS_R + 0.015 + r * 0.5) ** 2 for c in corners(1.0))


def scatter_points(rng, wanted, radius_fn, ok, taken=(), tries=6000, extent=1.0):
    """Random points that don't crowd each other: each gets a radius from radius_fn(rng) and
    keeps that far (plus the other's radius) from the rest. ok(x, y, r) filters positions;
    nothing lands on the tracks (on_track)."""
    pts = list(taken)
    out = []
    for _ in range(tries):
        if len(out) >= wanted:
            break
        x, y = rng.uniform(-extent, extent), rng.uniform(-extent, extent)
        r = radius_fn(rng)
        if not ok(x, y, r) or on_track(x, y, r):
            continue
        if any((x - px) ** 2 + (y - py) ** 2 < (r + pr) ** 2 for px, py, pr in pts):
            continue
        pts.append((x, y, r))
        out.append((x, y, r))
    return out


def rng_for(seed):
    return random.Random(seed)


def merge(name, items, coll):
    """Copies of prototypes joined into ONE mesh (one draw call in the game), e.g. a field of
    wheat clumps. items: (proto, (x, y, z), rot_z, scale)."""
    objs = [place(p, coll, at, rot, s) for p, at, rot, s in items]
    first = objs[0]
    first.data = first.data.copy()
    first.name = first.data.name = name
    with bpy.context.temp_override(active_object=first, object=first, selected_objects=objs,
                                   selected_editable_objects=objs):
        bpy.ops.object.join()
    first.data.transform(first.matrix_basis)
    first.matrix_basis = Matrix.Identity(4)
    return first


def jitter_grid(rng, spacing, ok, jitter=0.4, extent=1.0):
    """Points on a jittered grid (even cover, no clumping), kept where ok(x, y)."""
    pts = []
    n = int(extent * 2 / spacing) + 1
    for i in range(n):
        for j in range(n):
            x = -extent + i * spacing + rng.uniform(-jitter, jitter) * spacing
            y = -extent + j * spacing + rng.uniform(-jitter, jitter) * spacing
            if ok(x, y) and not on_track(x, y):
                pts.append((x, y))
    return pts


def box_into(bm, size, at, mi=0, rot=None):
    """A box into [bm]; returns its faces."""
    before = set(bm.faces)
    mat = Matrix.Translation(Vector(at))
    if rot is not None:
        mat = mat @ rot
    bmesh.ops.create_cube(bm, size=1.0, matrix=mat @ Matrix.Diagonal((*size, 1)))
    new = [f for f in bm.faces if f not in before]
    for f in new:
        f.material_index = mi
    return new


def finish(name, bm, mats_, coll, at, rot, z, colour, uv=5.0, smooth=False, flat=(), scale=1.0):
    """Move a part built around the origin to its spot, give it UVs and colours, make the object."""
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector((*at, z))) @ Matrix.Rotation(rot, 4, 'Z')
                        @ Matrix.Scale(scale, 4), verts=bm.verts[:])
    box_uv(bm, uv)
    bm.normal_update()
    paint(bm, colour)
    return mesh_object(name, bm, mats_, coll, smooth=smooth, flat=flat)
