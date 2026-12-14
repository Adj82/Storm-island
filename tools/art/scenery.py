"""The match's backdrop: a dark sea at dusk running out to the horizon, and far off across the
water a volcano smouldering under its own plume of smoke. Rendered in Blender (Cycles) with
built-in parts only (Ocean modifier, Nishita sky, procedural rock and lava), so it needs no
downloaded textures.

    blender -b -P tools/art/scenery.py -- out.png [width height samples]
    (or, with the `bpy` module: python tools/art/scenery.py out.png ...)

Writes the picture and prints where the crater lands on it (0..1 across and down), which the
game uses to place the glow and sparks it animates over the crater.
"""
import math
import sys

import bpy
from mathutils import Matrix, Vector


def args():
    a = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
    out = a[0] if a else '/tmp/scenery.png'
    w = int(a[1]) if len(a) > 1 else 1920
    h = int(a[2]) if len(a) > 2 else 1080
    samples = int(a[3]) if len(a) > 3 else 64
    return out, w, h, samples


OUT, W, H, SAMPLES = args()
CRATER = Vector((-820.0, 2400.0, 95.0))  # far off across the water

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

# ---- render ----------------------------------------------------------------------------------
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = SAMPLES
sc.cycles.use_denoising = True
sc.cycles.max_bounces = 6
sc.cycles.volume_bounces = 1
sc.render.resolution_x = W
sc.render.resolution_y = H
sc.render.film_transparent = False
sc.view_settings.view_transform = 'AgX'
sc.view_settings.look = 'AgX - Medium High Contrast'
sc.view_settings.exposure = -0.35


def node(nt, kind, **inputs):
    n = nt.nodes.new(kind)
    for k, v in inputs.items():
        n.inputs[k].default_value = v
    return n


# ---- sky: the sun just above the sea behind the volcano, an evening still light enough to see by ------------------------------
world = bpy.data.worlds.new('dusk')
sc.world = world
world.use_nodes = True
nt = world.node_tree
nt.nodes.clear()
sky = nt.nodes.new('ShaderNodeTexSky')
sky.sky_type = 'NISHITA' if 'NISHITA' in [i.identifier for i in sky.bl_rna.properties['sky_type'].enum_items] else sky.sky_type
try:
    sky.sun_elevation = math.radians(1.8)
    sky.sun_rotation = math.radians(118)
    sky.altitude = 50
    sky.air_density = 1.6
    sky.dust_density = 4.0
    sky.ozone_density = 1.2
    sky.sun_disc = False
except AttributeError:
    pass
bg = node(nt, 'ShaderNodeBackground', Strength=0.5)
out = nt.nodes.new('ShaderNodeOutputWorld')
nt.links.new(sky.outputs['Color'], bg.inputs['Color'])
nt.links.new(bg.outputs['Background'], out.inputs['Surface'])

# a low cold moon from the right, for the glints on the water
bpy.ops.object.light_add(type='SUN', rotation=(math.radians(80), 0, math.radians(-120)))
moon = bpy.context.object
moon.data.energy = 0.5
moon.data.color = (0.62, 0.74, 1.0)
moon.data.angle = math.radians(1.5)

# ---- the sea ---------------------------------------------------------------------------------
bpy.ops.mesh.primitive_plane_add(size=2)
sea = bpy.context.object
sea.name = 'sea'
ocean = sea.modifiers.new('ocean', 'OCEAN')
ocean.geometry_mode = 'GENERATE'
ocean.size = 1.0
ocean.repeat_x = 16
ocean.repeat_y = 13
ocean.spatial_size = 250
ocean.resolution = 18
ocean.wave_scale = 2.6
ocean.choppiness = 1.5
ocean.wind_velocity = 14
ocean.wave_alignment = 0.4
ocean.random_seed = 7
sea.location = (-2000, -300, 0)
bpy.ops.object.shade_smooth()

water = bpy.data.materials.new('water')
water.use_nodes = True
wn = water.node_tree
wn.nodes.clear()
bsdf = node(
    wn,
    'ShaderNodeBsdfPrincipled',
    **{'Base Color': (0.02, 0.075, 0.13, 1), 'Roughness': 0.14, 'IOR': 1.33, 'Specular IOR Level': 0.3},
)
wo = wn.nodes.new('ShaderNodeOutputMaterial')
wn.links.new(bsdf.outputs['BSDF'], wo.inputs['Surface'])
# broad swells laid over the ocean's repeating waves, so no grid of tiles shows far out
wgeo = wn.nodes.new('ShaderNodeNewGeometry')
wmap = wn.nodes.new('ShaderNodeMapping')
wmap.inputs['Scale'].default_value = (0.012, 0.03, 0.02)
wn.links.new(wgeo.outputs['Position'], wmap.inputs['Vector'])
wnoise = node(wn, 'ShaderNodeTexNoise', Scale=1.0, Detail=8.0, Roughness=0.6)
wn.links.new(wmap.outputs['Vector'], wnoise.inputs['Vector'])
wbump = node(wn, 'ShaderNodeBump', Strength=0.35, Distance=2.0)
wn.links.new(wnoise.outputs['Fac'], wbump.inputs['Height'])
wn.links.new(wbump.outputs['Normal'], bsdf.inputs['Normal'])
sea.data.materials.append(water)
# past the swell, still water out to the horizon
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 6000, -1.0))
far = bpy.context.object
far.scale = (16000, 12000, 1)
far.location.z = -1.0
calm = water.copy()
cn = calm.node_tree
cb = [n for n in cn.nodes if n.bl_idname == 'ShaderNodeBsdfPrincipled'][0]
cg = cn.nodes.new('ShaderNodeNewGeometry')
cmap = cn.nodes.new('ShaderNodeMapping')
cmap.inputs['Scale'].default_value = (0.09, 0.2, 0.1)  # long low swells, stretched across the view
cn.links.new(cg.outputs['Position'], cmap.inputs['Vector'])
cw = node(cn, 'ShaderNodeTexNoise', Scale=1.0, Detail=12.0, Roughness=0.62)
cn.links.new(cmap.outputs['Vector'], cw.inputs['Vector'])
cbump = node(cn, 'ShaderNodeBump', Strength=0.55, Distance=1.0)
cn.links.new(cw.outputs['Fac'], cbump.inputs['Height'])
cn.links.new(cbump.outputs['Normal'], cb.inputs['Normal'])
far.data.materials.append(calm)

# ---- the volcano -----------------------------------------------------------------------------
import bmesh  # noqa: E402

# a stratovolcano's profile: steep near the top, spreading in long concave slopes to the sea,
# with a shallow crater bowl at the summit
BASE, TOP, PEAK = 210.0, 11.0, CRATER.z + 4
bm = bmesh.new()
rings, around = 90, 180
grid = []
for i in range(rings + 1):
    t = i / rings
    r = TOP + (BASE - TOP) * (1 - t) ** 2.2
    z = PEAK * t - 0.5
    grid.append([bm.verts.new((CRATER.x + r * math.cos(2 * math.pi * k / around),
                               CRATER.y + r * math.sin(2 * math.pi * k / around), z)) for k in range(around)])
bowl = bm.verts.new((CRATER.x, CRATER.y, PEAK - 7))
for i in range(rings):
    for k in range(around):
        k2 = (k + 1) % around
        bm.faces.new((grid[i][k], grid[i][k2], grid[i + 1][k2], grid[i + 1][k]))
for k in range(around):
    bm.faces.new((grid[rings][k], grid[rings][(k + 1) % around], bowl))
mesh = bpy.data.meshes.new('volcano')
bm.to_mesh(mesh)
bm.free()
volcano = bpy.data.objects.new('volcano', mesh)
sc.collection.objects.link(volcano)
bpy.context.view_layer.objects.active = volcano
volcano.select_set(True)
sub = volcano.modifiers.new('sub', 'SUBSURF')
sub.levels = 1
sub.render_levels = 2
ridges = bpy.data.textures.new('ridges', 'CLOUDS')
ridges.noise_scale = 0.35
ridges.noise_depth = 4
disp = volcano.modifiers.new('rough', 'DISPLACE')
disp.texture = ridges
disp.strength = 16
disp.mid_level = 0.55
gullies = bpy.data.textures.new('gullies', 'MUSGRAVE') if hasattr(bpy.types, 'MusgraveTexture') else bpy.data.textures.new('gullies', 'VORONOI')
try:
    gullies.noise_scale = 6
except AttributeError:
    pass
disp2 = volcano.modifiers.new('gullies', 'DISPLACE')
disp2.texture = gullies
disp2.strength = 3.0
for poly in volcano.data.polygons:
    poly.use_smooth = True

rock = bpy.data.materials.new('basalt')
rock.use_nodes = True
rn = rock.node_tree
rn.nodes.clear()
ro = rn.nodes.new('ShaderNodeOutputMaterial')
rb = node(rn, 'ShaderNodeBsdfPrincipled', Roughness=0.92)
coords = rn.nodes.new('ShaderNodeTexCoord')
noise = node(rn, 'ShaderNodeTexNoise', Scale=0.25, Detail=14.0, Roughness=0.7)
rn.links.new(coords.outputs['Object'], noise.inputs['Vector'])
ramp = rn.nodes.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].position = 0.35
ramp.color_ramp.elements[0].color = (0.045, 0.03, 0.025, 1)
ramp.color_ramp.elements[1].position = 0.7
ramp.color_ramp.elements[1].color = (0.17, 0.1, 0.075, 1)
rn.links.new(noise.outputs['Fac'], ramp.inputs['Fac'])
rn.links.new(ramp.outputs['Color'], rb.inputs['Base Color'])
bump = node(rn, 'ShaderNodeBump', Strength=0.6, Distance=1.0)
rn.links.new(noise.outputs['Fac'], bump.inputs['Height'])
rn.links.new(bump.outputs['Normal'], rb.inputs['Normal'])

# lava: thin glowing runs down the flanks from the crater, and the crater's own glow
height = rn.nodes.new('ShaderNodeSeparateXYZ')
rn.links.new(coords.outputs['Object'], height.inputs['Vector'])
near_top = rn.nodes.new('ShaderNodeMapRange')
near_top.inputs['From Min'].default_value = PEAK * 0.45
near_top.inputs['From Max'].default_value = PEAK - 1
rn.links.new(height.outputs['Z'], near_top.inputs['Value'])
# streaks: iso-lines of a noise laid out by angle round the cone and (stretched) height,
# so they wander down the slopes like runs of lava
ang = rn.nodes.new('ShaderNodeMath')
ang.operation = 'ARCTAN2'
cx = rn.nodes.new('ShaderNodeMath')
cx.operation = 'SUBTRACT'
cy = rn.nodes.new('ShaderNodeMath')
cy.operation = 'SUBTRACT'
wpos = rn.nodes.new('ShaderNodeSeparateXYZ')
rn.links.new(coords.outputs['Object'], wpos.inputs['Vector'])
rn.links.new(wpos.outputs['X'], cx.inputs[0])
cx.inputs[1].default_value = CRATER.x
rn.links.new(wpos.outputs['Y'], cy.inputs[0])
cy.inputs[1].default_value = CRATER.y
rn.links.new(cy.outputs[0], ang.inputs[0])
rn.links.new(cx.outputs[0], ang.inputs[1])
polar = rn.nodes.new('ShaderNodeCombineXYZ')
a6 = rn.nodes.new('ShaderNodeMath')
a6.operation = 'MULTIPLY'
a6.inputs[1].default_value = 5.0
rn.links.new(ang.outputs[0], a6.inputs[0])
z4 = rn.nodes.new('ShaderNodeMath')
z4.operation = 'MULTIPLY'
z4.inputs[1].default_value = 0.035
rn.links.new(wpos.outputs['Z'], z4.inputs[0])
rn.links.new(a6.outputs[0], polar.inputs['X'])
rn.links.new(z4.outputs[0], polar.inputs['Y'])
streaks = node(rn, 'ShaderNodeTexNoise', Scale=1.0, Detail=5.0, Roughness=0.55)
rn.links.new(polar.outputs['Vector'], streaks.inputs['Vector'])
thin = rn.nodes.new('ShaderNodeMapRange')  # a thin bright line where the noise crosses 0.5
thin.inputs['From Min'].default_value = 0.0
thin.inputs['From Max'].default_value = 0.012
thin.inputs['To Min'].default_value = 1.0
thin.inputs['To Max'].default_value = 0.0
off = rn.nodes.new('ShaderNodeMath')
off.operation = 'SUBTRACT'
off.inputs[1].default_value = 0.5
rn.links.new(streaks.outputs['Fac'], off.inputs[0])
absn = rn.nodes.new('ShaderNodeMath')
absn.operation = 'ABSOLUTE'
rn.links.new(off.outputs[0], absn.inputs[0])
rn.links.new(absn.outputs[0], thin.inputs['Value'])
mask = rn.nodes.new('ShaderNodeMath')
mask.operation = 'MULTIPLY'
rn.links.new(thin.outputs['Result'], mask.inputs[0])
rn.links.new(near_top.outputs['Result'], mask.inputs[1])
glow = rn.nodes.new('ShaderNodeMath')
glow.operation = 'POWER'
rn.links.new(near_top.outputs['Result'], glow.inputs[0])
glow.inputs[1].default_value = 60.0
both = rn.nodes.new('ShaderNodeMath')
both.operation = 'ADD'
rn.links.new(mask.outputs[0], both.inputs[0])
rn.links.new(glow.outputs[0], both.inputs[1])
strength = rn.nodes.new('ShaderNodeMath')
strength.operation = 'MULTIPLY'
strength.inputs[1].default_value = 9.0
rn.links.new(both.outputs[0], strength.inputs[0])
rb.inputs['Emission Color'].default_value = (1.0, 0.28, 0.04, 1)
rn.links.new(strength.outputs[0], rb.inputs['Emission Strength'])
rn.links.new(rb.outputs['BSDF'], ro.inputs['Surface'])
volcano.data.materials.append(rock)

# the fire in the crater lights the smoke from below
bpy.ops.object.light_add(type='POINT', location=(CRATER.x, CRATER.y, CRATER.z + 4))
fire = bpy.context.object
fire.data.energy = 8.0e6
fire.data.color = (1.0, 0.36, 0.08)
fire.data.shadow_soft_size = 6

# the plume: a column of smoke leaning with the wind
bpy.ops.mesh.primitive_cube_add(size=1, location=(CRATER.x + 70, CRATER.y + 10, CRATER.z + 110))
plume = bpy.context.object
plume.scale = (220, 120, 230)
smoke = bpy.data.materials.new('smoke')
smoke.use_nodes = True
sn = smoke.node_tree
sn.nodes.clear()
so = sn.nodes.new('ShaderNodeOutputMaterial')
vol = node(sn, 'ShaderNodeVolumePrincipled', Color=(0.05, 0.045, 0.045, 1), Anisotropy=0.3)
tc = sn.nodes.new('ShaderNodeTexCoord')
# density: a noisy column, thick at the vent and spreading and thinning as it climbs
sep = sn.nodes.new('ShaderNodeSeparateXYZ')
sn.links.new(tc.outputs['Object'], sep.inputs['Vector'])
up = sn.nodes.new('ShaderNodeMapRange')  # 0 at the bottom of the box, 1 at its top
up.inputs['From Min'].default_value = -0.5
up.inputs['From Max'].default_value = 0.5
sn.links.new(sep.outputs['Z'], up.inputs['Value'])
lean = sn.nodes.new('ShaderNodeMath')  # the column drifts east (+x) as it climbs
lean.operation = 'MULTIPLY_ADD'
sn.links.new(up.outputs['Result'], lean.inputs[0])
lean.inputs[1].default_value = 0.55
lean.inputs[2].default_value = -0.3
dx = sn.nodes.new('ShaderNodeMath')
dx.operation = 'SUBTRACT'
sn.links.new(sep.outputs['X'], dx.inputs[0])
sn.links.new(lean.outputs[0], dx.inputs[1])
comb = sn.nodes.new('ShaderNodeCombineXYZ')
sn.links.new(dx.outputs[0], comb.inputs['X'])
sn.links.new(sep.outputs['Y'], comb.inputs['Y'])
dist = sn.nodes.new('ShaderNodeVectorMath')
dist.operation = 'LENGTH'
sn.links.new(comb.outputs['Vector'], dist.inputs[0])
width = sn.nodes.new('ShaderNodeMath')  # the column's radius grows with height
width.operation = 'MULTIPLY_ADD'
sn.links.new(up.outputs['Result'], width.inputs[0])
width.inputs[1].default_value = 0.42
width.inputs[2].default_value = 0.1
inside = sn.nodes.new('ShaderNodeMath')
inside.operation = 'DIVIDE'
sn.links.new(dist.outputs['Value'], inside.inputs[0])
sn.links.new(width.outputs[0], inside.inputs[1])
falloff = sn.nodes.new('ShaderNodeMapRange')
falloff.inputs['From Min'].default_value = 1.0
falloff.inputs['From Max'].default_value = 0.2
sn.links.new(inside.outputs[0], falloff.inputs['Value'])
billows = node(sn, 'ShaderNodeTexNoise', Scale=3.5, Detail=10.0, Roughness=0.6, Distortion=0.4)
sn.links.new(tc.outputs['Object'], billows.inputs['Vector'])
puffs = sn.nodes.new('ShaderNodeMapRange')
puffs.inputs['From Min'].default_value = 0.36
puffs.inputs['From Max'].default_value = 0.7
sn.links.new(billows.outputs['Fac'], puffs.inputs['Value'])
dens = sn.nodes.new('ShaderNodeMath')
dens.operation = 'MULTIPLY'
sn.links.new(falloff.outputs['Result'], dens.inputs[0])
sn.links.new(puffs.outputs['Result'], dens.inputs[1])
thinning = sn.nodes.new('ShaderNodeMath')  # thinner high up
thinning.operation = 'MULTIPLY_ADD'
sn.links.new(up.outputs['Result'], thinning.inputs[0])
thinning.inputs[1].default_value = -0.75
thinning.inputs[2].default_value = 1.0
dens2 = sn.nodes.new('ShaderNodeMath')
dens2.operation = 'MULTIPLY'
sn.links.new(dens.outputs[0], dens2.inputs[0])
sn.links.new(thinning.outputs[0], dens2.inputs[1])
scale = sn.nodes.new('ShaderNodeMath')
scale.operation = 'MULTIPLY'
scale.inputs[1].default_value = 0.35
sn.links.new(dens2.outputs[0], scale.inputs[0])
sn.links.new(scale.outputs[0], vol.inputs['Density'])
sn.links.new(vol.outputs['Volume'], so.inputs['Volume'])
plume.data.materials.append(smoke)

# the volcano, its fire and plume, all VOLCANO_SCALE times as big, grown from its foot on the sea
VOLCANO_SCALE = 1.6
foot = bpy.data.objects.new('volcano foot', None)
sc.collection.objects.link(foot)
foot.location = (CRATER.x, CRATER.y, 0)
foot.scale = (VOLCANO_SCALE,) * 3
for o in (volcano, plume, fire):
    o.parent = foot
    o.matrix_parent_inverse = Matrix.Translation(-foot.location)
fire.data.energy *= VOLCANO_SCALE ** 2
CRATER = Vector((CRATER.x, CRATER.y, CRATER.z * VOLCANO_SCALE))

# ---- clouds: long streaks high over the sea, lit pink and gold from below by the low sun ----------
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 4000, 1400))
clouds = bpy.context.object
clouds.scale = (16000, 9000, 1)
cm = bpy.data.materials.new('clouds')
cm.use_nodes = True
cn = cm.node_tree
cn.nodes.clear()
co = cn.nodes.new('ShaderNodeOutputMaterial')
cgeo = cn.nodes.new('ShaderNodeNewGeometry')
cmap = cn.nodes.new('ShaderNodeMapping')
cmap.inputs['Scale'].default_value = (0.00045, 0.0016, 0.001)  # stretched across the view
cn.links.new(cgeo.outputs['Position'], cmap.inputs['Vector'])
cnoise = node(cn, 'ShaderNodeTexNoise', Scale=1.0, Detail=12.0, Roughness=0.62, Distortion=0.3)
cn.links.new(cmap.outputs['Vector'], cnoise.inputs['Vector'])
cover = cn.nodes.new('ShaderNodeMapRange')
cover.inputs['From Min'].default_value = 0.4
cover.inputs['From Max'].default_value = 0.72
cn.links.new(cnoise.outputs['Fac'], cover.inputs['Value'])
cdens = cn.nodes.new('ShaderNodeMath')
cdens.operation = 'MULTIPLY'
cdens.inputs[1].default_value = 0.85
cn.links.new(cover.outputs['Result'], cdens.inputs[0])
lit = node(cn, 'ShaderNodeEmission', Strength=1.0)
glowc = cn.nodes.new('ShaderNodeValToRGB')  # darker greyish tops, pink and gold where thick
glowc.color_ramp.elements[0].position = 0.0
glowc.color_ramp.elements[0].color = (0.32, 0.22, 0.28, 1)
glowc.color_ramp.elements[1].position = 1.0
glowc.color_ramp.elements[1].color = (1.4, 0.62, 0.4, 1)
cn.links.new(cnoise.outputs['Fac'], glowc.inputs['Fac'])
cn.links.new(glowc.outputs['Color'], lit.inputs['Color'])
clear = cn.nodes.new('ShaderNodeBsdfTransparent')
cmix = cn.nodes.new('ShaderNodeMixShader')
cn.links.new(cdens.outputs[0], cmix.inputs['Fac'])
cn.links.new(clear.outputs['BSDF'], cmix.inputs[1])
cn.links.new(lit.outputs['Emission'], cmix.inputs[2])
cn.links.new(cmix.outputs['Shader'], co.inputs['Surface'])
clouds.data.materials.append(cm)
clouds.visible_shadow = False

# the low sun itself, gold, behind and left: it lights the volcano's flank and paints a path on the sea
bpy.ops.object.light_add(type='SUN')
sun = bpy.context.object
sun.data.energy = 1.2
sun.data.color = (1.0, 0.42, 0.18)
sun.data.angle = math.radians(2)
sun_dir = Vector((-0.4, 1.0, 0.05)).normalized()  # towards the sun
sun.rotation_euler = sun_dir.to_track_quat('Z', 'Y').to_euler()

# ---- the camera: high over the water and looking down into it, so the sea fills the screen
# below a high horizon (the board's island stands in it) and the volcano smoulders far off
bpy.ops.object.camera_add(location=(0, -60, 60))
cam = bpy.context.object
cam.data.lens = 20
cam.data.clip_end = 6000
direction = Vector((95, 360, -84))
cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
sc.camera = cam

from bpy_extras.object_utils import world_to_camera_view  # noqa: E402

bpy.context.view_layer.update()

p = world_to_camera_view(sc, cam, CRATER)
print(f'CRATER {p.x:.4f} {1 - p.y:.4f}')
sc.render.filepath = OUT
bpy.ops.render.render(write_still=True)
