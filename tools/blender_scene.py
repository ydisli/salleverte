"""
Builds the casino room around the roulette table and renders:
  calib : direction markers (equirect orientation check) + key-light calibration
  env   : equirectangular HDR reflection/lighting probe at the wheel
  table : background plate for the 'table' camera (path traced, real depth of field)
  wheel : background plate for the 'wheel' camera

Run headless:
  Blender -b --factory-startup -P tools/blender_scene.py -- <mode> <out_dir> [samples]

The live wheel is NOT in these renders: a camera-invisible stand-in only casts its shadow
onto the felt. Coordinates in scene_spec.json are app space (Y up); Blender is (x, -z, y).
"""
import bpy, bmesh, math, json, os, sys, struct
import numpy as np
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
MODE = argv[0] if argv else "table"
OUT = argv[1] if len(argv) > 1 else "/tmp"
SAMPLES = int(argv[2]) if len(argv) > 2 else 512
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SPEC = json.load(open(os.path.join(ROOT, "Assets", "scene_spec.json")))
FLOOR = -0.78


def B(p):  # app (x, y, z) -> blender (x, -z, y)
    return Vector((p[0], -p[2], p[1]))


# ---------------------------------------------------------------- scene setup
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for d in prefs.devices:
    d.use = True
scene.cycles.device = "GPU"
scene.cycles.samples = SAMPLES
scene.cycles.use_adaptive_sampling = True
scene.cycles.adaptive_threshold = 0.01
scene.cycles.use_denoising = True
scene.cycles.denoiser = "OPENIMAGEDENOISE"
scene.cycles.max_bounces = 8
scene.cycles.sample_clamp_indirect = 8.0
scene.cycles.use_light_tree = True
scene.view_settings.view_transform = "Standard"
scene.render.film_transparent = False
scene.render.image_settings.file_format = "OPEN_EXR"
scene.render.image_settings.color_depth = "16"
scene.render.image_settings.exr_codec = "ZIP"

world = bpy.data.worlds.new("World")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.006, 0.0045, 0.0032, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 1.0

# ---------------------------------------------------------------- helpers
MATS = {}


def principled(name, color, rough=0.5, metal=0.0, coat=0.0, emission=None, strength=0.0, sheen=0.0, alpha_img=None):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.04
    p.inputs["Sheen Weight"].default_value = sheen
    if emission is not None:
        p.inputs["Emission Color"].default_value = (*emission, 1)
        p.inputs["Emission Strength"].default_value = strength
    MATS[name] = m
    return m


def obj_from_mesh(name, mesh, mat):
    o = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(o)
    if mat:
        o.data.materials.append(mat)
    return o


def box(name, center, size, mat, bevel=0.0):
    """center/size in BLENDER coordinates."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = obj_from_mesh(name, me, mat)
    o.location = center
    if bevel > 0:
        mod = o.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    for poly in o.data.polygons:
        poly.use_smooth = bevel > 0
    return o


def cyl(name, center, radius, depth, mat, verts=48, smooth=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=verts, radius1=radius, radius2=radius, depth=depth)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = obj_from_mesh(name, me, mat)
    o.location = center
    for poly in o.data.polygons:
        poly.use_smooth = smooth and abs(poly.normal.z) < 0.5
    return o


def sphere(name, center, radius, mat):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=8, radius=radius)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = obj_from_mesh(name, me, mat)
    o.location = center
    for poly in o.data.polygons:
        poly.use_smooth = True
    return o


def point_light(name, pos, power, color=(1.0, 0.75, 0.5), radius=0.05):
    ld = bpy.data.lights.new(name, "POINT")
    ld.energy = power
    ld.color = color
    ld.shadow_soft_size = radius
    o = bpy.data.objects.new(name, ld)
    o.location = pos
    scene.collection.objects.link(o)
    return o


def area_light(name, pos, size, power, color=(1.0, 0.8, 0.6), rot=(0, 0, 0)):
    ld = bpy.data.lights.new(name, "AREA")
    ld.energy = power
    ld.color = color
    ld.size = size
    o = bpy.data.objects.new(name, ld)
    o.location = pos
    o.rotation_euler = rot
    scene.collection.objects.link(o)
    return o


def aim(o, target):
    d = Vector(target) - o.location
    o.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


# ---------------------------------------------------------------- materials
WARM = (1.0, 0.72, 0.45)
felt = principled("felt", (0.010, 0.072, 0.040), rough=0.95, sheen=0.08)
felt.node_tree.nodes["Principled BSDF"].inputs["Sheen Tint"].default_value = (0.25, 0.55, 0.40, 1)


def felt_relief(m, colour=True):
    """Wool felt is never one flat colour: faint blotches where it's been brushed differently, darker
    where hands rest, and a fibre surface that catches light at grazing angles."""
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    p = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord")
    fib = N.new("ShaderNodeTexNoise"); fib.inputs["Scale"].default_value = 1800.0; fib.inputs["Detail"].default_value = 3.0
    L.new(tc.outputs["Object"], fib.inputs["Vector"])
    bump = N.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.35; bump.inputs["Distance"].default_value = 0.0002
    L.new(fib.outputs["Fac"], bump.inputs["Height"])
    L.new(bump.outputs["Normal"], p.inputs["Normal"])
    if colour:
        blot = N.new("ShaderNodeTexNoise"); blot.inputs["Scale"].default_value = 4.0; blot.inputs["Detail"].default_value = 4.0
        L.new(tc.outputs["Object"], blot.inputs["Vector"])
        mr = N.new("ShaderNodeMapRange"); mr.inputs["To Min"].default_value = 0.86; mr.inputs["To Max"].default_value = 1.12
        L.new(blot.outputs["Fac"], mr.inputs["Value"])
        base = p.inputs["Base Color"].default_value[:]
        mul = N.new("ShaderNodeMix"); mul.data_type = "RGBA"; mul.blend_type = "MULTIPLY"; mul.inputs[0].default_value = 1.0
        mul.inputs[6].default_value = base
        cr = N.new("ShaderNodeCombineColor")
        for k in ("Red", "Green", "Blue"): L.new(mr.outputs["Result"], cr.inputs[k])
        L.new(cr.outputs["Color"], mul.inputs[7])
        L.new(mul.outputs[2], p.inputs["Base Color"])
felt_relief(felt)


def real_wood(name, tint, coat=0.5, gloss=0.10, scale=1.6, bevel=0.004, image="walnut_straight.jpg"):
    """Lacquered hardwood as it really looks: photo grain (box-projected so edges don't smear), gloss
    that varies across the surface (handling, wax, wear), pores and a slightly wavy lacquer, rounded
    edges (bevel normals) whose finish is duller and a touch lighter where hands rub."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    p = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord")
    mp = N.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (scale, scale, scale)
    L.new(tc.outputs["Object"], mp.inputs["Vector"])
    img = N.new("ShaderNodeTexImage")
    img.image = bpy.data.images.load(os.path.join(ROOT, "Assets", "textures", image), check_existing=True)
    img.projection = "BOX"; img.projection_blend = 0.35; img.extension = "MIRROR"      # no seam where the photo repeats
    L.new(mp.outputs["Vector"], img.inputs["Vector"])
    tintn = N.new("ShaderNodeMix"); tintn.data_type = "RGBA"; tintn.blend_type = "MULTIPLY"
    tintn.inputs[0].default_value = 1.0
    tintn.inputs[7].default_value = (*tint, 1)
    L.new(img.outputs["Color"], tintn.inputs[6])
    # wear: convex edges (pointiness) a little lighter and duller
    geo = N.new("ShaderNodeNewGeometry")
    ramp = N.new("ShaderNodeMapRange"); ramp.inputs["From Min"].default_value = 0.52; ramp.inputs["From Max"].default_value = 0.62
    L.new(geo.outputs["Pointiness"], ramp.inputs["Value"])
    wear = N.new("ShaderNodeMix"); wear.data_type = "RGBA"; wear.blend_type = "SCREEN"
    L.new(ramp.outputs["Result"], wear.inputs[0])
    L.new(tintn.outputs[2], wear.inputs[6])
    wear.inputs[7].default_value = (0.05, 0.03, 0.018, 1)
    L.new(wear.outputs[2], p.inputs["Base Color"])
    # gloss variation: low-frequency smudges + the grain's own pores
    nz = N.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 9.0; nz.inputs["Detail"].default_value = 6.0
    L.new(tc.outputs["Object"], nz.inputs["Vector"])
    cr = N.new("ShaderNodeMapRange"); cr.inputs["To Min"].default_value = gloss * 0.6; cr.inputs["To Max"].default_value = gloss * 2.2
    L.new(nz.outputs["Fac"], cr.inputs["Value"])
    crw = N.new("ShaderNodeMath"); crw.operation = "ADD"
    L.new(cr.outputs["Result"], crw.inputs[0])
    edgeR = N.new("ShaderNodeMath"); edgeR.operation = "MULTIPLY"; edgeR.inputs[1].default_value = 0.25
    L.new(ramp.outputs["Result"], edgeR.inputs[0])
    L.new(edgeR.outputs[0], crw.inputs[1])
    L.new(crw.outputs[0], p.inputs["Coat Roughness"])
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Roughness"].default_value = 0.42
    # relief: pores from the photo, a slow wave in the lacquer, rounded edges
    bw = N.new("ShaderNodeRGBToBW"); L.new(img.outputs["Color"], bw.inputs["Color"])
    pores = N.new("ShaderNodeBump"); pores.inputs["Strength"].default_value = 0.12; pores.inputs["Distance"].default_value = 0.0002
    L.new(bw.outputs["Val"], pores.inputs["Height"])
    bev = N.new("ShaderNodeBevel"); bev.samples = 8; bev.inputs["Radius"].default_value = bevel
    L.new(bev.outputs["Normal"], pores.inputs["Normal"])
    L.new(pores.outputs["Normal"], p.inputs["Normal"])
    wave = N.new("ShaderNodeTexNoise"); wave.inputs["Scale"].default_value = 3.0; wave.inputs["Detail"].default_value = 2.0
    L.new(tc.outputs["Object"], wave.inputs["Vector"])
    peel = N.new("ShaderNodeBump"); peel.inputs["Strength"].default_value = 0.035; peel.inputs["Distance"].default_value = 0.001
    L.new(wave.outputs["Fac"], peel.inputs["Height"])
    L.new(bev.outputs["Normal"], peel.inputs["Normal"])
    L.new(peel.outputs["Normal"], p.inputs["Coat Normal"])
    MATS[name] = m
    return m


def real_leather(name, color, rough=0.48):
    """Padded rail leather: pebbled grain, sheen that wears smoother along the top where arms rest."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    p = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord")
    vor = N.new("ShaderNodeTexVoronoi"); vor.inputs["Scale"].default_value = 900.0
    L.new(tc.outputs["Object"], vor.inputs["Vector"])
    bump = N.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.25; bump.inputs["Distance"].default_value = 0.0003
    L.new(vor.outputs["Distance"], bump.inputs["Height"])
    L.new(bump.outputs["Normal"], p.inputs["Normal"])
    nz = N.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 6.0; nz.inputs["Detail"].default_value = 5.0
    L.new(tc.outputs["Object"], nz.inputs["Vector"])
    col = N.new("ShaderNodeMix"); col.data_type = "RGBA"
    col.inputs[6].default_value = (*color, 1)
    col.inputs[7].default_value = (color[0] * 1.6, color[1] * 1.5, color[2] * 1.4, 1)
    L.new(nz.outputs["Fac"], col.inputs[0])
    L.new(col.outputs[2], p.inputs["Base Color"])
    rr = N.new("ShaderNodeMapRange"); rr.inputs["To Min"].default_value = rough * 0.75; rr.inputs["To Max"].default_value = rough * 1.2
    L.new(nz.outputs["Fac"], rr.inputs["Value"])
    L.new(rr.outputs["Result"], p.inputs["Roughness"])
    p.inputs["Sheen Weight"].default_value = 0.15
    MATS[name] = m
    return m


mahogany = real_wood("mahogany", (0.36, 0.15, 0.09), coat=0.45, gloss=0.09)
dark_wood = real_wood("dark_wood", (0.30, 0.20, 0.15), coat=0.3, gloss=0.14)
leather = real_leather("leather", (0.022, 0.012, 0.008))
leather_green = real_leather("leather_green", (0.01, 0.025, 0.018))
brass = principled("brass", (0.80, 0.58, 0.30), rough=0.22, metal=1.0)
_bn = N_brass = brass.node_tree.nodes
_bt = _bn.new("ShaderNodeTexNoise"); _bt.inputs["Scale"].default_value = 40.0; _bt.inputs["Detail"].default_value = 8.0
_br = _bn.new("ShaderNodeMapRange"); _br.inputs["To Min"].default_value = 0.16; _br.inputs["To Max"].default_value = 0.34
brass.node_tree.links.new(_bt.outputs["Fac"], _br.inputs["Value"])
brass.node_tree.links.new(_br.outputs["Result"], _bn["Principled BSDF"].inputs["Roughness"])
black_marble = principled("black_marble", (0.012, 0.011, 0.010), rough=0.08, coat=0.5)
# upper walls: deep bottle-green silk (the beige plaster read as CG in the wide lobby shot)
cream = principled("silk_wall", (0.030, 0.045, 0.034), rough=0.55, sheen=0.6)
ceiling = principled("ceiling", (0.11, 0.085, 0.06), rough=0.9)
cabinet = principled("slot_cabinet", (0.03, 0.025, 0.02), rough=0.3, metal=0.4)
standin = principled("wheel_standin", (0.10, 0.045, 0.02), rough=0.25, coat=0.8)
# ---- END OF MATERIALS: tools/lookdev.py execs this file up to here
# chairs, stools and banquettes: modelled furniture, built once and instanced (tools/furniture.py)
exec(open(os.path.join(ROOT, "tools", "furniture.py")).read())


def emissive(name, color, strength):
    return principled(name, (0.0, 0.0, 0.0), rough=0.5, emission=color, strength=strength)


lamp_glow = emissive("lamp_glow", WARM, 30.0)
sconce_glow = emissive("sconce_glow", (1.0, 0.70, 0.42), 22.0)
reel_glow = emissive("reel_glow", (1.0, 0.78, 0.50), 0.55)
downlight = emissive("downlight", (1.0, 0.85, 0.65), 25.0)

# Carpet: burgundy with a soft gold pattern
carpet = bpy.data.materials.new("carpet")
carpet.use_nodes = True
nt = carpet.node_tree
p = nt.nodes["Principled BSDF"]
p.inputs["Roughness"].default_value = 0.95
tc = nt.nodes.new("ShaderNodeTexCoord")
mp = nt.nodes.new("ShaderNodeMapping")
mp.inputs["Scale"].default_value = (3.2, 3.2, 3.2)
vor = nt.nodes.new("ShaderNodeTexVoronoi")
vor.feature = "DISTANCE_TO_EDGE"
ramp = nt.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].position = 0.0
ramp.color_ramp.elements[0].color = (0.15, 0.085, 0.03, 1)   # muted gold thread, not a graphic print
ramp.color_ramp.elements[1].position = 0.06
ramp.color_ramp.elements[1].color = (0.060, 0.012, 0.011, 1)
nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
nt.links.new(mp.outputs["Vector"], vor.inputs["Vector"])
nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])


def chip_material(name, color):
    """Chip with white edge spots, procedural from object-space angle."""
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    p.inputs["Roughness"].default_value = 0.35
    p.inputs["Coat Weight"].default_value = 0.3
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    at = nt.nodes.new("ShaderNodeMath"); at.operation = "ARCTAN2"
    mul = nt.nodes.new("ShaderNodeMath"); mul.operation = "MULTIPLY"; mul.inputs[1].default_value = 3.0
    sn = nt.nodes.new("ShaderNodeMath"); sn.operation = "SINE"
    gt = nt.nodes.new("ShaderNodeMath"); gt.operation = "GREATER_THAN"; gt.inputs[1].default_value = 0.55
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"
    mix.inputs[6].default_value = (*color, 1)
    mix.inputs[7].default_value = (0.75, 0.72, 0.66, 1)
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    nt.links.new(sep.outputs["Y"], at.inputs[0])
    nt.links.new(sep.outputs["X"], at.inputs[1])
    nt.links.new(at.outputs[0], mul.inputs[0])
    nt.links.new(mul.outputs[0], sn.inputs[0])
    nt.links.new(sn.outputs[0], gt.inputs[0])
    nt.links.new(gt.outputs[0], mix.inputs[0])
    nt.links.new(mix.outputs[2], p.inputs["Base Color"])
    MATS[name] = m
    return m


# Chips use the app's own chip faces (build_assets/chips.png, exported by the app with
# ROULETTE_EXPORT_CHIPS): 8 tiles of 1024 px, clay body, edge inserts that run through the rim, printed inlay.
CHIP_TILE = {"white": 0, "red": 1, "green": 2, "black": 3, "purple": 4, "blue": 4, "gold": 5}
_chip_img = os.path.join(ROOT, "build_assets", "chips.png")
def _chip_atlas_material():
    m = bpy.data.materials.new("chip_clay")
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    p.inputs["Roughness"].default_value = 0.58
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(_chip_img)
    tex.interpolation = "Cubic"
    nt.links.new(tex.outputs["Color"], p.inputs["Base Color"])
    # clay grain
    nz = nt.nodes.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 2500.0; nz.inputs["Detail"].default_value = 4.0
    bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.08; bump.inputs["Distance"].default_value = 0.00005
    nt.links.new(nz.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m
CHIP_MAT = _chip_atlas_material() if os.path.exists(_chip_img) else None
CHIPS = {k: k for k in CHIP_TILE}   # names only; chip meshes carry their tile in their UVs

_chip_meshes = {}
def _chip_mesh(tile):
    """A chip with rounded edges; top and bottom map to the tile's face, the rim to the face's outer edge."""
    if tile in _chip_meshes:
        return _chip_meshes[tile]
    R, H, b, n = 0.0195, 0.0033, 0.0005, 96
    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new()
    def face_uv(x, y):
        return ((tile + 0.5 + x / (2 * R) * 0.992) / 8.0, 0.5 + y / (2 * R) * 0.992)
    rings = [(R - b, -H / 2), (R, -H / 2 + b), (R, H / 2 - b), (R - b, H / 2)]
    verts = [[bm.verts.new((math.cos(2 * math.pi * k / n) * r, math.sin(2 * math.pi * k / n) * r, z)) for k in range(n)] for r, z in rings]
    top = bm.verts.new((0, 0, H / 2)); bot = bm.verts.new((0, 0, -H / 2))
    for k in range(n):
        j = (k + 1) % n
        for a in range(3):
            f = bm.faces.new([verts[a][k], verts[a][j], verts[a + 1][j], verts[a + 1][k]])
            for l in f.loops:
                ang = math.atan2(l.vert.co.y, l.vert.co.x)
                if l.vert in (verts[a][j], verts[a + 1][j]) and j == 0: ang = 2 * math.pi
                l[uvl].uv = face_uv(math.cos(ang) * R * 0.99, math.sin(ang) * R * 0.99)
        ft = bm.faces.new([verts[3][k], verts[3][j], top])
        fb = bm.faces.new([verts[0][j], verts[0][k], bot])
        for f in (ft, fb):
            for l in f.loops:
                l[uvl].uv = face_uv(l.vert.co.x, l.vert.co.y)
    me = bpy.data.meshes.new(f"chipmesh_{tile}")
    bm.to_mesh(me); bm.free()
    for poly in me.polygons:
        poly.use_smooth = abs(poly.normal.z) < 0.9
    me.materials.append(CHIP_MAT)
    _chip_meshes[tile] = me
    return me


def chip_roll(name, center, length, color, scale=1.0, axis="y"):
    """Chips standing on edge in a row (a float or tray roll), each a little off, like real stacks."""
    tile = CHIP_TILE.get(color, 1)
    pitch = 0.0034 * scale
    n = int(length / pitch)
    for i in range(n):
        h = math.sin(i * 12.9898 + len(name) * 78.233 + sum(map(ord, name)) % 1000) * 43758.5453; h -= math.floor(h)
        off = -length / 2 + (i + 0.5) * pitch
        o = bpy.data.objects.new(f"{name}_{i}", _chip_mesh(tile))
        if axis == "y":
            o.location = (center[0] + (h - 0.5) * 0.0006, center[1] + off, center[2] + (h - 0.5) * 0.0004)
            o.rotation_euler = (math.pi / 2 + (h - 0.5) * 0.04, 0, 0)
            o.rotation_mode = "XYZ"
            o.rotation_euler[2] = 0
            o.rotation_euler[1] = h * 6.28
        else:
            o.location = (center[0] + off, center[1] + (h - 0.5) * 0.0006, center[2] + (h - 0.5) * 0.0004)
            o.rotation_euler = (0, math.pi / 2 + (h - 0.5) * 0.04, h * 6.28)
        o.scale = (scale, scale, scale)
        scene.collection.objects.link(o)


def chip_stack(x, y, n, color, z0=0.0):
    tile = CHIP_TILE.get(color, 1)
    for i in range(n):
        jitter = ((i * 7919) % 13 - 6) * 0.00025
        o = bpy.data.objects.new(f"chip_{x:.2f}_{y:.2f}_{i}", _chip_mesh(tile))
        o.location = (x + jitter, y - jitter, z0 + 0.0017 + i * 0.0034)
        hh = math.sin(i * 12.9898 + x * 78.233 + y * 37.719) * 43758.5453
        o.rotation_euler = (0, 0, (hh - math.floor(hh)) * 6.283)
        scene.collection.objects.link(o)


# ---------------------------------------------------------------- our roulette table
FELT_X, FELT_Y0, FELT_Y1 = 0.62, -0.55, 2.45
felt_obj = box("felt", (0, (FELT_Y0 + FELT_Y1) / 2, -0.01), (2 * FELT_X, FELT_Y1 - FELT_Y0, 0.02), felt)
box("table_body", (0, (FELT_Y0 + FELT_Y1) / 2, -0.40), (2 * FELT_X + 0.1, FELT_Y1 - FELT_Y0 + 0.1, 0.74), dark_wood)
R = 0.13  # rail depth
box("rail_l", (-FELT_X - R / 2, (FELT_Y0 + FELT_Y1) / 2, 0.02), (R, FELT_Y1 - FELT_Y0 + 2 * R, 0.09), leather, bevel=0.03)
box("rail_r", (FELT_X + R / 2, (FELT_Y0 + FELT_Y1) / 2, 0.02), (R, FELT_Y1 - FELT_Y0 + 2 * R, 0.09), leather, bevel=0.03)
box("rail_far", (0, FELT_Y1 + R / 2, 0.02), (2 * FELT_X + 2 * R, R, 0.09), leather, bevel=0.03)
box("rail_wood_l", (-FELT_X - 0.005, (FELT_Y0 + FELT_Y1) / 2, 0.012), (0.03, FELT_Y1 - FELT_Y0, 0.03), mahogany, bevel=0.006)
box("rail_wood_r", (FELT_X + 0.005, (FELT_Y0 + FELT_Y1) / 2, 0.012), (0.03, FELT_Y1 - FELT_Y0, 0.03), mahogany, bevel=0.006)

# Betting layout overlay
layout_img = bpy.data.images.load(os.path.join(ROOT, "build_assets", "layout.png"))
lm = bpy.data.materials.new("layout")
lm.use_nodes = True
lnt = lm.node_tree
lp = lnt.nodes["Principled BSDF"]
lp.inputs["Roughness"].default_value = 0.9
tex = lnt.nodes.new("ShaderNodeTexImage")
tex.image = layout_img
lnt.links.new(tex.outputs["Color"], lp.inputs["Base Color"])
lnt.links.new(tex.outputs["Alpha"], lp.inputs["Alpha"])
me = bpy.data.meshes.new("layout")
LW, LY0 = SPEC["layout"]["halfWidth"], -SPEC["layout"]["nearZ"]
LY1 = LY0 + SPEC["layout"]["length"]
me.from_pydata([(-LW, LY0, 0.0008), (LW, LY0, 0.0008), (LW, LY1, 0.0008), (-LW, LY1, 0.0008)], [], [(0, 1, 2, 3)])
uv = me.uv_layers.new()
# u along the table (zero end at the wheel), v across it; not mirrored when seen from above
for i, (u, v) in enumerate([(0, 1), (0, 0), (1, 0), (1, 1)]):
    uv.data[i].uv = (u, v)
obj_from_mesh("layout", me, lm)

# The racetrack for the call bets, printed between the layout and the player: the picture the app draws
# (CabinetArt.racetrack) covers layout units y 1500...2200, so it continues the layout quad towards +x
tm = lm.copy()
tm.name = "layout_track"
[n for n in tm.node_tree.nodes if n.type == "TEX_IMAGE"][0].image = bpy.data.images.load(os.path.join(ROOT, "build_assets", "racetrack.png"))
me = bpy.data.meshes.new("layout_track")
TX1 = LW + 700 / 1500 * 2 * LW
me.from_pydata([(LW, LY0, 0.0008), (TX1, LY0, 0.0008), (TX1, LY1, 0.0008), (LW, LY1, 0.0008)], [], [(0, 1, 2, 3)])
uv = me.uv_layers.new()
for i, (u, v) in enumerate([(0, 1), (0, 0), (1, 0), (1, 1)]):
    uv.data[i].uv = (u, v)
obj_from_mesh("layout_track", me, tm)

# Chip stacks on the layout (bets) and a float rack on the dealer side
# (bets are live 3D chips in the app now, so none are baked into the plate)
box("chip_tray", (0.50, 0.22, 0.010), (0.15, 0.34, 0.022), mahogany, bevel=0.004)
for i, c in enumerate(["gold", "purple", "black", "green", "red"]):
    chip_roll(f"roll_{i}", (0.44 + i * 0.03, 0.22, 0.024), 0.30, c, scale=0.7)

# The live wheel's stand-in: invisible to the camera, but casts shadows / occludes bounce light
hr, hh = SPEC["wheel"]["housingRadius"], SPEC["wheel"]["housingHeight"]
stand = cyl("wheel_standin", (0, 0, hh / 2), hr, hh, standin, verts=96)

# Pendant over our table (outside frame; gives the warm pool of light)
key = SPEC["keyLight"]
kd = bpy.data.lights.new("key", "SPOT")
kd.energy = key["blenderPowerW"]
kd.color = key["color"]
kd.shadow_soft_size = key["radius"]
kd.spot_size = math.radians(key["spotAngleDeg"])
kd.spot_blend = key["spotBlend"]
key_obj = bpy.data.objects.new("key", kd)
key_obj.location = B(key["position"])
scene.collection.objects.link(key_obj)
aim(key_obj, B(key["target"]))
area_light("table_fill", (0, 1.4, 1.6), 1.6, 15, WARM, rot=(0, 0, 0))
# two shaded lamps over the betting layout: pools of light the live chips are lit by too (same numbers in the app)
for i, L in enumerate(SPEC["layoutLights"]):
    ld = bpy.data.lights.new(f"layout_lamp_{i}", "SPOT")
    ld.energy = L["blenderPowerW"]
    ld.color = WARM
    ld.shadow_soft_size = L["radius"]
    ld.spot_size = math.radians(L["spotAngleDeg"])
    ld.spot_blend = 0.6
    lo = bpy.data.objects.new(f"layout_lamp_{i}", ld)
    lo.location = B(L["position"])
    scene.collection.objects.link(lo)

# ---------------------------------------------------------------- the room
# the floor, walls, ceiling and lights round the pit: tools/floor.py, run at the end of the build


def gaming_table(name, cx, cy, w, d, oval=True, lamp=True, chairs=6):
    if oval:
        t = cyl(name + "_felt", (cx, cy, 0.0), 1.0, 0.03, felt, verts=64)
        t.scale = (w / 2, d / 2, 1)
        r = cyl(name + "_rail", (cx, cy, 0.0), 1.0, 0.07, leather, verts=64)
        r.scale = (w / 2 + 0.12, d / 2 + 0.12, 1)
        r.location.z = -0.01
        b = cyl(name + "_body", (cx, cy, -0.4), 1.0, 0.74, dark_wood, verts=48)
        b.scale = (w / 2 - 0.1, d / 2 - 0.1, 1)
        t.location.z = 0.005
    else:
        box(name + "_felt", (cx, cy, 0.0), (w, d, 0.03), felt)
        box(name + "_rail", (cx, cy, -0.01), (w + 0.24, d + 0.24, 0.07), leather, bevel=0.03)
        box(name + "_body", (cx, cy, -0.4), (w - 0.2, d - 0.2, 0.74), dark_wood)
    for i in range(chairs):
        a = math.pi * (0.15 + 0.7 * i / max(1, chairs - 1)) + math.pi
        px, py = cx + math.cos(a) * (w / 2 + 0.45), cy + math.sin(a) * (d / 2 + 0.45)
        seat_facing(CHAIR, (px, py), (cx, cy), f"{name}_chair_{i}")
    if lamp:
        pendant_shade(name, (cx, cy, 0.55), 0.32)
        point_light(name + "_lamp", (cx, cy, 0.42), 70, WARM, 0.15)
        cyl(name + "_rod", (cx, cy, 1.6), 0.01, 2.0, brass, verts=8)
    chip_stack(cx + 0.2, cy - 0.1, 6, "red")
    chip_stack(cx - 0.3, cy + 0.05, 9, "black")


# ---------------------------------------------------------------- the playable blackjack table
# Table-local frame: x across, z towards the players (app axes). Dealer edge at z=-0.40, felt arc
# radius 1.0 around (0, -0.40). Must match tools/gen_bj_felt.swift and BlackjackTable in the app.
BJ = SPEC["blackjack"]
BJO = BJ["origin"]
def bjB(x, z, h):
    return B((BJO[0] + x, BJO[1] + h, BJO[2] + z))

def bj_outline(r, n=72, inset=0.0):
    pts = [(-r, -0.40 + inset)]
    for k in range(n + 1):
        a = -math.pi / 2 + math.pi * k / n
        pts.append((math.sin(a) * r, -0.40 + math.cos(a) * r))
    pts.append((r, -0.40 + inset))
    return pts

def bj_slab(name, outline, h0, h1, mat, uv=False):
    bm = bmesh.new()
    bot = [bm.verts.new(bjB(x, z, h0)) for x, z in outline]
    top = [bm.verts.new(bjB(x, z, h1)) for x, z in outline]
    ftop = bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    bm.normal_update()
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if uv:
        lay = me.uv_layers.new()
        for poly in me.polygons:
            for li in poly.loop_indices:
                v = me.vertices[me.loops[li].vertex_index].co
                # back to table-local x, z (blender: x = O.x + x, y = -(O.z + z))
                lx, lz = v.x - BJO[0], -v.y - BJO[2]
                lay.data[li].uv = ((lx + 1.0) / 2.0, 1.0 - (lz + 0.40) / 1.0)
    o = obj_from_mesh(name, me, mat)
    return o

def half_table(tag, O, print_png, L):
    """A half-moon card table (blackjack, baccarat, three card poker): same furniture, own print."""
    global BJO
    BJO = O
    bj_slab(f"{tag}_body", bj_outline(0.98), -0.74, -0.03, dark_wood)
    bj_slab(f"{tag}_felt", bj_outline(1.0), -0.03, 0.0, felt)
    # the printed felt: same outline, a hair above, alpha from the print
    bjp = bpy.data.materials.new(f"{tag}_print")
    bjp.use_nodes = True
    bnt = bjp.node_tree
    bpp = bnt.nodes["Principled BSDF"]
    bpp.inputs["Roughness"].default_value = 0.85
    btex = bnt.nodes.new("ShaderNodeTexImage")
    btex.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", print_png))
    bnt.links.new(btex.outputs["Color"], bpp.inputs["Base Color"])
    bnt.links.new(btex.outputs["Alpha"], bpp.inputs["Alpha"])
    bj_slab(f"{tag}_print", bj_outline(1.0), 0.0004, 0.0008, bjp, uv=True)
    # padded leather bolster round the players' side, with a mahogany strip inside it
    cu = bpy.data.curves.new(f"{tag}_rail", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = 0.058
    cu.bevel_resolution = 6
    sp = cu.splines.new("POLY")
    arc = [(math.sin(-math.pi / 2 + math.pi * k / 96) * 1.055, -0.40 + math.cos(-math.pi / 2 + math.pi * k / 96) * 1.055) for k in range(97)]
    sp.points.add(len(arc) - 1)
    for k, (x, z) in enumerate(arc):
        sp.points[k].co = (*bjB(x, z, 0.035), 1)
    rail = bpy.data.objects.new(f"{tag}_rail", cu)
    rail.data.materials.append(leather)
    scene.collection.objects.link(rail)
    cu2 = bpy.data.curves.new(f"{tag}_trim", "CURVE")
    cu2.dimensions = "3D"
    cu2.bevel_depth = 0.012
    cu2.bevel_resolution = 3
    sp2 = cu2.splines.new("POLY")
    arc2 = [(math.sin(-math.pi / 2 + math.pi * k / 96) * 0.995, -0.40 + math.cos(-math.pi / 2 + math.pi * k / 96) * 0.995) for k in range(97)]
    sp2.points.add(len(arc2) - 1)
    for k, (x, z) in enumerate(arc2):
        sp2.points[k].co = (*bjB(x, z, 0.006), 1)
    trim = bpy.data.objects.new(f"{tag}_trim", cu2)
    trim.data.materials.append(mahogany)
    scene.collection.objects.link(trim)
    # dealer side: a mahogany lip, the chip float, the shoe and the discard holder
    box(f"{tag}_lip", bjB(0, -0.43, 0.01), (2.04, 0.07, 0.05), mahogany, bevel=0.01)
    box(f"{tag}_tray", bjB(0, -0.335, 0.008), (0.56, 0.13, 0.022), mahogany, bevel=0.004)
    for s in (-1, 1):       # the float's end walls
        box(f"{tag}_tray_end_{s}", bjB(s * 0.271, -0.335, 0.024), (0.018, 0.13, 0.034), mahogany, bevel=0.004)
    tray_cols = ["gold", "purple", "black", "green", "red", "white"] if "white" in CHIPS else ["gold", "purple", "black", "green", "red", "blue"]
    for k, col in enumerate(tray_cols):
        for row in range(2):
            x0 = -0.231 + k * 0.084 + row * 0.042
            chip_roll(f"{tag}_roll_{k}_{row}", bjB(x0, -0.335, 0.03), 0.11, col)
    acrylic = principled("acrylic", (0.02, 0.02, 0.025), rough=0.08, coat=1.0)
    shoe = box(f"{tag}_shoe", bjB(0.64, -0.27, 0.05), (0.13, 0.21, 0.10), acrylic, bevel=0.01)
    shoe.rotation_euler = (0, 0, math.radians(-18))
    cardstock = principled("cardstock", (0.80, 0.78, 0.74), rough=0.55)
    deckback = principled("deck_back", (0.32, 0.03, 0.03), rough=0.4)
    cards_in = box(f"{tag}_shoe_cards", bjB(0.64, -0.26, 0.055), (0.066, 0.17, 0.09), cardstock)
    cards_in.rotation_euler = (0, 0, math.radians(-18))
    face = box(f"{tag}_shoe_face", bjB(0.66, -0.17, 0.05), (0.068, 0.004, 0.09), deckback)
    face.rotation_euler = (0, 0, math.radians(-18))
    box(f"{tag}_discard", bjB(-0.66, -0.29, 0.03), (0.10, 0.13, 0.06), acrylic, bevel=0.006)
    box(f"{tag}_discard_cards", bjB(-0.66, -0.29, 0.02), (0.066, 0.09, 0.03), cardstock)
    # seats on the players' side (the centre one is ours: the camera sits there)
    for k, a in enumerate([-56, -28, 28, 56]):
        ar = math.radians(a)
        x, z = math.sin(ar) * 1.42, -0.40 + math.cos(ar) * 1.42
        seat_facing(CHAIR, bjB(x, z, 0.0), bjB(0.0, -0.40, 0.0), f"{tag}_chair_{k}")
    # a low brass pendant over the table (its pool of light is what lights the live cards too)
    lp_ = L["position"]
    pendant_shade(tag, tuple(B((lp_[0], lp_[1] + 0.10, lp_[2]))), 0.30)
    cyl(f"{tag}_rod", B((lp_[0], lp_[1] + 1.0, lp_[2])), 0.01, 1.8, brass, verts=8)
    point_light(f"{tag}_lamp", B(tuple(lp_)), L["blenderPowerW"], WARM, L["radius"])


half_table("bj", BJ["origin"], "bj_felt.png", BJ["lamp"])
for _k, _t in SPEC.get("cardTables", {}).items():
    _tag, _png = {"baccarat": ("bacc", "bacc_felt.png"), "threecard": ("tcp", "tcp_felt.png"), "uth": ("uth", "uth_felt.png"),
                  "caribbean": ("csp", "csp_felt.png"), "letitride": ("lir", "lir_felt.png"), "dragontiger": ("dt", "dt_felt.png"),
                  "war": ("war", "war_felt.png"), "mississippi": ("ms", "ms_felt.png")}[_k]
    half_table(_tag, _t["origin"], _png, _t["lamp"])


def ellipse_curve(name, cx, cy, rx, ry, z, bevel, mat, n=160):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = bevel
    cu.bevel_resolution = 6
    sp = cu.splines.new("POLY")
    sp.points.add(n - 1)
    for k in range(n):
        t = 2 * math.pi * k / n
        sp.points[k].co = (cx + math.cos(t) * rx, cy + math.sin(t) * ry, z, 1)
    sp.use_cyclic_u = True
    ob = bpy.data.objects.new(name, cu)
    ob.data.materials.append(mat)
    scene.collection.objects.link(ob)
    return ob


def poker_table(tag, C, a, b, L, print_png):
    """The oval Texas Hold'em table: speed-cloth felt with its print, a mahogany racetrack, a padded
    leather rail, five chairs (the sixth seat is the camera's) and a long brass poker lamp."""
    cx, cy = C[0], -C[2]
    body = cyl(f"{tag}_body", (cx, cy, -0.40), 1.0, 0.70, dark_wood, verts=96)
    body.scale = (a - 0.08, b - 0.08, 1)
    base = cyl(f"{tag}_base", (cx, cy, -0.765), 1.0, 0.03, dark_wood, verts=96)
    base.scale = (a * 0.55, b * 0.55, 1)
    fo = cyl(f"{tag}_felt", (cx, cy, -0.016), 1.0, 0.03, felt, verts=160)
    fo.scale = (a + 0.04, b + 0.04, 1)
    pm = bpy.data.materials.new(f"{tag}_print")
    pm.use_nodes = True
    nt = pm.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.85
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", print_png))
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(cx, cy, 0.0005))
    pl = bpy.context.active_object
    pl.name = f"{tag}_print"
    pl.scale = (2 * a, 2 * b, 1)
    pl.data.materials.append(pm)
    # the racetrack (a flat mahogany band) and the padded rail
    ellipse_curve(f"{tag}_track", cx, cy, a + 0.05, b + 0.05, 0.004, 0.032, mahogany)
    ellipse_curve(f"{tag}_rail", cx, cy, a + 0.135, b + 0.135, 0.032, 0.066, leather)
    # chairs round the other five seats
    for k, deg in enumerate([-60, -120, 180, 120, 60]):
        ar = math.radians(deg)
        x, z = C[0] + math.sin(ar) * (a + 0.62), C[2] + math.cos(ar) * (b + 0.62)
        seat_facing(CHAIR, B((x, 0.0, z)), B((C[0], 0.0, C[2])), f"{tag}_chair_{k}")
    # the long poker lamp: a brass frame round a green glass shade, two bulbs inside
    lp_ = L["position"]
    box(f"{tag}_lamp_frame", B((lp_[0], lp_[1] + 0.10, lp_[2])), (1.7, 0.44, 0.06), brass, bevel=0.01)
    glass = principled(f"{tag}_lamp_glass", (0.03, 0.16, 0.08), rough=0.25, coat=1.0)
    box(f"{tag}_lamp_shade", B((lp_[0], lp_[1] + 0.05, lp_[2])), (1.64, 0.40, 0.08), glass, bevel=0.02)
    box(f"{tag}_lamp_glow", B((lp_[0], lp_[1] + 0.005, lp_[2])), (1.56, 0.34, 0.004), lamp_glow)
    for dx in (-0.62, 0.62):
        cyl(f"{tag}_lamp_rod_{dx}", B((lp_[0] + dx, lp_[1] + 1.0, lp_[2])), 0.008, 1.8, brass, verts=8)
    for dx in (-0.45, 0.0, 0.45):
        point_light(f"{tag}_lamp_{dx}", B((lp_[0] + dx, lp_[1], lp_[2])), L["blenderPowerW"] / 3, WARM, L["radius"])


if "holdem" in SPEC:
    _h = SPEC["holdem"]
    poker_table("holdem", _h["center"], _h["a"], _h["b"], _h["lamp"], "holdem_felt.png")


# ---------------------------------------------------------------- the playable craps table
# Table-local frame: x along the table (the player's right), z towards the player, h up from the felt.
# The player stands on the wall side and looks into the room. Must match CrapsTable in the app and
# tools/gen_craps_felt.swift (felt x -1.30...1.30, z -0.525...0.525).
CR = SPEC["craps"]
CRO = CR["origin"]
def cB(x, z, h):
    return B((CRO[0] - z, CRO[1] + h, CRO[2] + x))

def rrect(hx, hz, r, n=10):
    pts = []
    for (cx, cz, a0) in [(hx - r, hz - r, 0), (-(hx - r), hz - r, 90), (-(hx - r), -(hz - r), 180), (hx - r, -(hz - r), 270)]:
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n)
            pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return pts

def cr_mesh(name, verts, faces, mat, uv=None):
    bm = bmesh.new()
    vs = [bm.verts.new(cB(*v)) for v in verts]
    for f in faces:
        try:
            bm.faces.new([vs[i] for i in f])
        except ValueError:
            pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if uv:
        lay = me.uv_layers.new()
        for poly in me.polygons:
            for li in poly.loop_indices:
                lay.data[li].uv = uv(verts[me.loops[li].vertex_index])
    return obj_from_mesh(name, me, mat)

def cr_slab(name, outline, h0, h1, mat, uv=None):
    n = len(outline)
    verts = [(x, z, h0) for x, z in outline] + [(x, z, h1) for x, z in outline]
    faces = [list(range(n)), list(range(n, 2 * n))] + [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
    return cr_mesh(name, verts, faces, mat, uv)

def cr_ring(name, inner, outer, h0, h1, mat):
    n = len(inner)
    verts = [(x, z, h0) for x, z in inner] + [(x, z, h1) for x, z in inner] + [(x, z, h0) for x, z in outer] + [(x, z, h1) for x, z in outer]
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces += [[i, j, n + j, n + i], [n + i, n + j, 3 * n + j, 3 * n + i], [2 * n + i, 2 * n + j, 3 * n + j, 3 * n + i], [i, j, 2 * n + j, 2 * n + i]]
    return cr_mesh(name, verts, faces, mat)

cr_slab("craps_body", rrect(1.40, 0.625, 0.25), -0.74, -0.03, dark_wood)
cr_slab("craps_felt", rrect(1.30, 0.525, 0.15), -0.03, 0.0, felt)
crp = bpy.data.materials.new("craps_print")
crp.use_nodes = True
cnt = crp.node_tree
cpp = cnt.nodes["Principled BSDF"]
cpp.inputs["Roughness"].default_value = 0.85
ctex = cnt.nodes.new("ShaderNodeTexImage")
ctex.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", "craps_felt.png"))
cnt.links.new(ctex.outputs["Color"], cpp.inputs["Base Color"])
cnt.links.new(ctex.outputs["Alpha"], cpp.inputs["Alpha"])
cr_slab("craps_print", rrect(1.30, 0.525, 0.15), 0.0004, 0.0008, crp, uv=lambda v: ((v[0] + 1.30) / 2.60, 1.0 - (v[1] + 0.525) / 1.05))
# the tub walls, a mahogany cap with the players' chip groove, and the padded rail
cr_ring("craps_wall", rrect(1.30, 0.525, 0.15), rrect(1.44, 0.665, 0.29), -0.03, 0.20, leather_green)
cr_ring("craps_cap", rrect(1.30, 0.525, 0.15), rrect(1.45, 0.675, 0.30), 0.20, 0.212, mahogany)
cr_ring("craps_groove", rrect(1.33, 0.555, 0.18), rrect(1.40, 0.625, 0.25), 0.212, 0.214, principled("tray_dark", (0.01, 0.01, 0.01), rough=0.6))
cu = bpy.data.curves.new("craps_rail", "CURVE")
cu.dimensions = "3D"
cu.bevel_depth = 0.062
cu.bevel_resolution = 6
sp = cu.splines.new("POLY")
rail_pts = rrect(1.51, 0.735, 0.36, n=16)
sp.points.add(len(rail_pts) - 1)
for k, (x, z) in enumerate(rail_pts):
    sp.points[k].co = (*cB(x, z, 0.23), 1)
sp.use_cyclic_u = True
rail_o = bpy.data.objects.new("craps_rail", cu)
rail_o.data.materials.append(leather)
scene.collection.objects.link(rail_o)
cr_ring("craps_skirt", rrect(1.44, 0.665, 0.29), rrect(1.55, 0.775, 0.40), -0.12, 0.17, mahogany)
# black rubber pyramids lining both end walls: the dice must hit them
rubber = principled("rubber", (0.012, 0.011, 0.011), rough=0.55)
pv, pf = [], []
for sgn in (-1, 1):
    nz, nh = 30, 7
    for i in range(nz):
        for j in range(nh):
            z0 = -0.37 + 0.74 * i / nz; z1 = -0.37 + 0.74 * (i + 1) / nz
            h0 = 0.01 + 0.18 * j / nh; h1 = 0.01 + 0.18 * (j + 1) / nh
            xw, xa = sgn * 1.299, sgn * 1.287
            b = len(pv)
            pv += [(xw, z0, h0), (xw, z1, h0), (xw, z1, h1), (xw, z0, h1), (xa, (z0 + z1) / 2, (h0 + h1) / 2)]
            pf += [[b, b + 1, b + 4], [b + 1, b + 2, b + 4], [b + 2, b + 3, b + 4], [b + 3, b, b + 4]]
cr_mesh("craps_pyramids", pv, pf, rubber)
# the dealers' bank on the near side, in a mahogany tray
cr_slab("craps_bank", [(-0.30, 0.40), (0.30, 0.40), (0.30, 0.52), (-0.30, 0.52)], 0.0, 0.012, mahogany)
for k, col in enumerate(["gold", "purple", "black", "green", "red", "blue", "red", "green"]):
    c = cB(-0.25 + k * 0.07, 0.46, 0.012)
    chip_stack(c.x, c.y, 10 + (k * 5) % 7, col, z0=c.z)
for k, L in enumerate(CR["lamps"]):
    lp_ = L["position"]
    pendant_shade(f"craps_{k}", tuple(B((lp_[0], lp_[1] + 0.10, lp_[2]))), 0.26)
    cyl(f"craps_rod_{k}", B((lp_[0], lp_[1] + 0.85, lp_[2])), 0.01, 1.5, brass, verts=8)
    point_light(f"craps_lamp_{k}", B(tuple(lp_)), L["blenderPowerW"], WARM, L["radius"])

lacquer = principled("slot_lacquer", (0.045, 0.011, 0.009), rough=0.28, coat=1.0)
chrome = principled("chrome", (0.86, 0.86, 0.87), rough=0.07, metal=1.0)
cavity = principled("slot_cavity", (0.006, 0.005, 0.005), rough=0.9)
knob_red = principled("knob_red", (0.45, 0.02, 0.02), rough=0.15, coat=1.0)
tray_dark = principled("tray_dark", (0.01, 0.01, 0.01), rough=0.6)


def sB(O, u, v, w):
    """machine local -> blender. u across (player's right), v up from the window centre, w towards the player."""
    return Vector((O[0] - w, -(O[2] + u), O[1] + v))


def sbox(name, O, u0, u1, v0, v1, w0, w1, mat, bevel=0.0):
    return box(name, sB(O, (u0 + u1) / 2, (v0 + v1) / 2, (w0 + w1) / 2), (abs(w1 - w0), abs(u1 - u0), abs(v1 - v0)), mat, bevel)


def image_material(name, path, strength, rough=0.12):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Coat Weight"].default_value = 1.0
    p.inputs["Emission Strength"].default_value = strength
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(path)
    nt.links.new(t.outputs["Color"], p.inputs["Emission Color"])
    # the print is also the albedo: the denoiser keeps detail that is in its albedo pass, and smears emission-only texture
    nt.links.new(t.outputs["Color"], p.inputs["Base Color"])
    MATS[name] = m
    return m


def image_panel(name, O, u0, u1, v0, v1, w, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata([sB(O, u0, v0, w), sB(O, u1, v0, w), sB(O, u1, v1, w), sB(O, u0, v1, w)], [], [(0, 1, 2, 3)])
    uv = me.uv_layers.new()
    for i, c in enumerate([(0, 0), (1, 0), (1, 1), (0, 1)]):
        uv.data[i].uv = c
    return obj_from_mesh(name, me, mat)


def frame(name, O, u0, u1, v0, v1, w, t, mat):
    sbox(name + "_t", O, u0 - t, u1 + t, v1, v1 + t, w - 0.004, w + 0.010, mat, 0.003)
    sbox(name + "_b", O, u0 - t, u1 + t, v0 - t, v0, w - 0.004, w + 0.010, mat, 0.003)
    sbox(name + "_l", O, u0 - t, u0, v0, v1, w - 0.004, w + 0.010, mat, 0.003)
    sbox(name + "_r", O, u1, u1 + t, v0, v1, w - 0.004, w + 0.010, mat, 0.003)




# the back-wall filler cabinets wear the same printed reel window and belly glass as the playable classic
def wall_quad(name, cx, cy, cz, hw, hh, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(cx - hw, cy, cz - hh), (cx + hw, cy, cz - hh), (cx + hw, cy, cz + hh), (cx - hw, cy, cz + hh)], [], [(0, 3, 2, 1)])
    uv = me.uv_layers.new()
    for i, c in enumerate([(0, 0), (0, 1), (1, 1), (1, 0)]):
        uv.data[i].uv = c
    return obj_from_mesh(name, me, mat)


def worn(name, color, rough_lo, rough_hi, metal=1.0, coat=0.0, scale=60.0):
    """A metal or painted finish whose gloss varies over the surface: handled areas, polish swirls,
    dust. Perfectly even roughness is what makes CG chrome and paint read as fake."""
    m = principled(name, color, rough=(rough_lo + rough_hi) / 2, metal=metal, coat=coat)
    nt = m.node_tree
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = 10.0
    n.inputs["Roughness"].default_value = 0.62
    r = nt.nodes.new("ShaderNodeMapRange"); r.inputs["To Min"].default_value = rough_lo; r.inputs["To Max"].default_value = rough_hi
    r.inputs["From Min"].default_value = 0.3; r.inputs["From Max"].default_value = 0.75
    nt.links.new(n.outputs["Fac"], r.inputs["Value"])
    nt.links.new(r.outputs["Result"], nt.nodes["Principled BSDF"].inputs["Roughness"])
    # fine polish scratches in the bump
    w = nt.nodes.new("ShaderNodeTexWave"); w.wave_type = "RINGS"; w.inputs["Scale"].default_value = 900.0
    w.inputs["Distortion"].default_value = 18.0; w.inputs["Detail"].default_value = 4.0
    b = nt.nodes.new("ShaderNodeBump"); b.inputs["Strength"].default_value = 0.025; b.inputs["Distance"].default_value = 0.0004
    nt.links.new(w.outputs["Fac"], b.inputs["Height"])
    nt.links.new(b.outputs["Normal"], nt.nodes["Principled BSDF"].inputs["Normal"])
    return m


chrome_worn = worn("chrome_worn", (0.80, 0.80, 0.81), 0.05, 0.19)
gunmetal = worn("gunmetal", (0.035, 0.037, 0.042), 0.28, 0.48, metal=0.6, coat=0.35, scale=25.0)
piano_black = worn("piano_black", (0.006, 0.006, 0.007), 0.10, 0.30, metal=0.0, coat=1.0, scale=18.0)
grille = principled("speaker_grille", (0.012, 0.012, 0.013), rough=0.75)
red_lacquer = worn("red_lacquer", (0.20, 0.008, 0.010), 0.14, 0.34, metal=0.0, coat=1.0, scale=14.0)
cream_enamel = worn("cream_enamel", (0.62, 0.55, 0.42), 0.18, 0.36, metal=0.0, coat=0.8, scale=20.0)


def art(name, png, strength, rough=0.12):
    return image_material(name, os.path.join(ROOT, "build_assets", png), strength, rough=rough)


def flush_frame(name, O, u0, u1, v0, v1, t, mat, w0=-0.006, w1=0.004):
    sbox(name + "_t", O, u0 - t, u1 + t, v1, v1 + t, w0, w1, mat, 0.002)
    sbox(name + "_b", O, u0 - t, u1 + t, v0 - t, v0, w0, w1, mat, 0.002)
    sbox(name + "_l", O, u0 - t, u0, v0, v1, w0, w1, mat, 0.002)
    sbox(name + "_r", O, u1, u1 + t, v0, v1, w0, w1, mat, 0.002)


# the machines themselves: tools/cabinets.py, from Assets/machines.json
exec(open(os.path.join(ROOT, "tools", "cabinets.py")).read())
ON_STAGE = MODE in MBYID
if ON_STAGE:
    stage(MODE)
    bpy.context.view_layer.update()

# ---------------------------------------------------------------- rectangular rail tables (sic bo, big six)
def rr_outline(x0, x1, z0, z1, r, n=10):
    pts = []
    for (cx, cz, a0) in [(x1 - r, z1 - r, 0), (x0 + r, z1 - r, 90), (x0 + r, z0 + r, 180), (x1 - r, z0 + r, 270)]:
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n)
            pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return list(reversed(pts))


def rect_table(tag, O, x0, x1, z0, z1, print_png, L, chairs=3):
    global BJO
    BJO = O
    bj_slab(f"{tag}_body", rr_outline(x0 + 0.03, x1 - 0.03, z0 + 0.03, z1 - 0.03, 0.08), -0.74, -0.03, dark_wood)
    bj_slab(f"{tag}_felt", rr_outline(x0, x1, z0, z1, 0.10), -0.03, 0.0, felt)
    pm = bpy.data.materials.new(f"{tag}_print")
    pm.use_nodes = True
    nt = pm.node_tree
    pp = nt.nodes["Principled BSDF"]
    pp.inputs["Roughness"].default_value = 0.85
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", print_png))
    tx.extension = "CLIP"
    nt.links.new(tx.outputs["Color"], pp.inputs["Base Color"])
    nt.links.new(tx.outputs["Alpha"], pp.inputs["Alpha"])
    felt_relief(pm, colour=False)
    bj_slab(f"{tag}_print", rr_outline(x0, x1, z0, z1, 0.10), 0.0004, 0.0008, pm, uv=True)
    # padded leather bolster all round, a mahogany strip inside it
    for nm, off, h, depth, mat in [("rail", 0.058, 0.035, 0.058, leather), ("trim", -0.006, 0.006, 0.012, mahogany)]:
        cu = bpy.data.curves.new(f"{tag}_{nm}", "CURVE")
        cu.dimensions = "3D"
        cu.bevel_depth = depth
        cu.bevel_resolution = 6 if nm == "rail" else 3
        sp = cu.splines.new("POLY")
        ol = rr_outline(x0 - off, x1 + off, z0 - off, z1 + off, 0.10 + off, n=14)
        sp.points.add(len(ol) - 1)
        for k, (x, z) in enumerate(ol):
            sp.points[k].co = (*bjB(x, z, h), 1)
        sp.use_cyclic_u = True
        ob = bpy.data.objects.new(f"{tag}_{nm}", cu)
        ob.data.materials.append(mat)
        scene.collection.objects.link(ob)
    # seats on the player's side (the middle one is ours)
    for k in range(chairs):
        if chairs > 1 and k == chairs // 2:
            continue
        x = (k - (chairs - 1) / 2) * 0.72
        seat_facing(CHAIR, bjB(x, z1 + 0.42, 0.0), bjB(x, z1 - 1.0, 0.0), f"{tag}_chair_{k}")
    lp_ = L["position"]
    pendant_shade(tag, tuple(B((lp_[0], lp_[1] + 0.10, lp_[2]))), 0.30)
    cyl(f"{tag}_rod", B((lp_[0], lp_[1] + 1.0, lp_[2])), 0.01, 1.8, brass, verts=8)
    point_light(f"{tag}_lamp", B(tuple(lp_)), L["blenderPowerW"], WARM, L["radius"])


cast_iron = worn("cast_iron", (0.025, 0.024, 0.022), 0.38, 0.62, metal=0.75, scale=30.0)
aged_brass = worn("aged_brass", (0.72, 0.52, 0.26), 0.20, 0.42, metal=1.0, scale=40.0)
LIVE_PROPS = MODE in ("sicbo", "bigsix", "bigsix_wheel")

if "sicbo" in SPEC:
    SB = SPEC["sicbo"]
    SBO = SB["origin"]
    rect_table("sicbo", SBO, -1.0, 1.0, -0.40, 0.55, "sicbo_felt.png", SB["lamp"])
    BJO = SBO
    CC = (0.0, 0.27, -0.24)          # cage centre: local x, h, z (SicBoLayout.cageCenter)
    CR, CL = 0.165, 0.21
    # cast-iron stand: a base plate, an A-frame at each end, brass bearings, the gear on the crank side
    box("sicbo_base", bjB(0, CC[2], 0.012), (0.62, 0.30, 0.024), cast_iron, bevel=0.006)
    for sx in (-1, 1):
        xx = sx * (CL + 0.045)
        for sz in (-1, 1):
            a = bjB(xx, CC[2] + sz * 0.12, 0.02)
            b = bjB(xx, CC[2], CC[1])
            mid = (a + b) / 2
            leg = cyl(f"sicbo_leg_{sx}_{sz}", mid, 0.012, (b - a).length, cast_iron, verts=12)
            leg.rotation_euler = (Vector((0, 0, 1)).rotation_difference(b - a)).to_euler()
        brg = cyl(f"sicbo_bearing_{sx}", bjB(xx, CC[2], CC[1]), 0.028, 0.04, aged_brass, verts=24)
        brg.rotation_euler = (0, math.pi / 2, 0)
    gear = cyl("sicbo_gear", bjB(CL + 0.085, CC[2], CC[1]), 0.10, 0.014, cast_iron, verts=72)
    gear.rotation_euler = (0, math.pi / 2, 0)
    for k in range(36):
        a = k / 36 * 2 * math.pi
        t = box(f"sicbo_tooth_{k}", bjB(CL + 0.085, CC[2] + math.cos(a) * 0.104, CC[1] + math.sin(a) * 0.104), (0.014, 0.012, 0.012), cast_iron)
        t.rotation_euler = (a, 0, 0)
    if not LIVE_PROPS:
        # seen from the other tables: the cage at rest with three dice inside (live at its own camera)
        for x in (-CL, CL):
            r = cyl(f"sicbo_ring_{x}", bjB(x, CC[2], CC[1]), CR, 0.016, aged_brass, verts=64)
            r.rotation_euler = (0, math.pi / 2, 0)
        for k in range(40):
            a = k / 40 * 2 * math.pi
            bar = cyl(f"sicbo_bar_{k}", bjB(0, CC[2] + math.cos(a) * CR, CC[1] + math.sin(a) * CR), 0.0022, 2 * CL, aged_brass, verts=6)
            bar.rotation_euler = (0, math.pi / 2, 0)
        ivory = principled("dice_ivory", (0.80, 0.76, 0.66), rough=0.25, coat=0.6)
        for k in range(3):
            box(f"sicbo_die_{k}", bjB((k - 1) * 0.062, CC[2], CC[1] - CR + 0.03), (0.042, 0.042, 0.042), ivory, bevel=0.006)

if "bigsix" in SPEC:
    BS = SPEC["bigsix"]
    BSO = BS["origin"]
    rect_table("bigsix", BSO, -1.0, 1.0, -0.40, 0.42, "bigsix_felt.png", BS["lamp"], chairs=3)
    H, WR = BS["hub"], BS["radius"]
    # a mahogany pedestal and a dark lacquered back disc behind the wheel; the flapper bracket at the top
    box("bigsix_post", B((H[0], H[1] - 0.95, H[2] - 0.12)), (0.20, 0.16, 1.80), mahogany, bevel=0.012)
    box("bigsix_foot", B((H[0], FLOOR + 0.03, H[2] - 0.12)), (0.70, 0.50, 0.06), mahogany, bevel=0.012)
    back = cyl("bigsix_back", B((H[0], H[1], H[2] - 0.10)), WR + 0.06, 0.04, dark_wood, verts=128)
    back.rotation_euler = (math.pi / 2, 0, 0)
    backrim = cyl("bigsix_backrim", B((H[0], H[1], H[2] - 0.10)), WR + 0.075, 0.03, aged_brass, verts=128)
    backrim.rotation_euler = (math.pi / 2, 0, 0)
    box("bigsix_bracket", B((H[0], H[1] + WR + 0.06, H[2] - 0.02)), (0.05, 0.16, 0.04), dark_wood, bevel=0.006)
    # a hooded spot over the wheel
    spot = bpy.data.lights.new("bigsix_spot", "SPOT")
    spot.energy = 120; spot.color = (1.0, 0.80, 0.58); spot.spot_size = math.radians(60); spot.spot_blend = 0.6; spot.shadow_soft_size = 0.15
    so = bpy.data.objects.new("bigsix_spot", spot)
    so.location = B((H[0], H[1] + 1.2, H[2] + 1.1))
    scene.collection.objects.link(so)
    aim(so, B((H[0], H[1], H[2])))
    if not LIVE_PROPS:
        face = art("bigsix_face", "bigsix_face.png", 0.0, rough=0.25)
        me = bpy.data.meshes.new("bigsix_face")
        n = 96
        vs = [B((H[0] + math.sin(2 * math.pi * k / n) * WR, H[1] + math.cos(2 * math.pi * k / n) * WR, H[2] + 0.002)) for k in range(n)]
        me.from_pydata(vs, [], [tuple(range(n))])
        uvl = me.uv_layers.new()
        for k in range(n):
            uvl.data[k].uv = (0.5 + math.sin(2 * math.pi * k / n) / 2, 0.5 + math.cos(2 * math.pi * k / n) / 2)
        obj_from_mesh("bigsix_face", me, face)
        rim = cyl("bigsix_rim", B((H[0], H[1], H[2] - 0.036)), WR, 0.07, red_lacquer, verts=128)
        rim.rotation_euler = (math.pi / 2, 0, 0)


# the sideboards, the bar and everything else round the tables: tools/floor.py
exec(open(os.path.join(ROOT, "tools", "floor.py")).read())


# the printed layouts sit on the felt: the same fibres show through the ink
for _n in ("layout", "layout_track", "bj_print", "bacc_print", "tcp_print", "craps_print"):
    if _n in bpy.data.materials:
        felt_relief(bpy.data.materials[_n], colour=False)

# ---------------------------------------------------------------- cameras & render
def save_raw(exr, raw):
    img = bpy.data.images.load(exr)
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)[::-1].copy()  # top row first
    with open(raw, "wb") as f:
        f.write(b"RPLT" + struct.pack("<III", w, h, 4))
        f.write(px.astype(np.float16).tobytes())
    return w, h, px


def make_camera(name):
    cd = bpy.data.cameras.new(name)
    co = bpy.data.objects.new(name, cd)
    scene.collection.objects.link(co)
    scene.camera = co
    return co, cd


os.makedirs(OUT, exist_ok=True)

if MODE in SPEC["cameras"]:
    cs = SPEC["cameras"][MODE]
    co, cd = make_camera("cam")
    co.location = B(cs["position"])
    aim(co, B(cs["target"]))
    cd.lens = cs["focalLengthMM"]
    cd.sensor_width = cs["sensorWidthMM"]
    cd.sensor_fit = "HORIZONTAL"
    cd.clip_start = 0.02
    cd.dof.use_dof = True
    cd.dof.focus_distance = cs["focusDistance"]
    cd.dof.aperture_fstop = cs["fStop"]
    cd.dof.aperture_blades = 0
    stand.visible_camera = False
    # a fitting that would sit right behind the overlay's type in this one view is left out of it
    for pre in cs.get("hide", []):
        for o in scene.objects:
            if o.name.startswith(pre):
                o.hide_render = True
    scene.render.resolution_x = SPEC["plate"]["width"]
    scene.render.resolution_y = SPEC["plate"]["height"]
    scene.render.resolution_percentage = int(os.environ.get("PLATE_PERCENT", "100"))     # small, quick previews
    exr = os.path.join(OUT, f"plate_{MODE}.exr")
    scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    w, h, px = save_raw(exr, os.path.join(OUT, f"plate_{MODE}.rplt"))
    print("PLATE", MODE, w, h, "mean", float(px[..., :3].mean()), "p99", float(np.percentile(px[..., :3], 99)))

elif MODE == "plan":
    # top-down floor plan for laying out the room: everything above 1.4 m hidden from the camera,
    # a 1 m grid drawn on top by tools/plan_grid (app coordinates: x right, z down the image)
    for o in scene.objects:
        if o.type in ("MESH", "CURVE") and min((o.matrix_world @ Vector(c)).z for c in o.bound_box) > FLOOR + 1.4 + 0.78 - 0.78:
            o.visible_camera = False
    co, cd = make_camera("plan")
    cd.type = "ORTHO"
    cd.ortho_scale = 100.0
    co.location = B((5.0, 1.45, -10.0))
    cd.clip_start = 0.01; cd.clip_end = 5.0
    co.rotation_euler = (0, 0, 0)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.0 if "Background" in world.node_tree.nodes else 0
    sun = bpy.data.lights.new("plan_sun", "SUN"); sun.energy = 3.0
    so = bpy.data.objects.new("plan_sun", sun); scene.collection.objects.link(so)
    scene.render.resolution_x = 2200
    scene.render.resolution_y = 1500
    scene.cycles.samples = SAMPLES
    exr = os.path.join(OUT, "plan.exr")
    scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    print("PLAN", exr)

elif MODE == "env":
    co, cd = make_camera("probe")
    co.location = B(SPEC["envProbe"]["position"])
    co.rotation_euler = (math.pi / 2, 0, 0)
    cd.type = "PANO"
    cd.panorama_type = "EQUIRECTANGULAR"
    key_obj.visible_glossy = False
    scene.render.resolution_x = SPEC["envProbe"]["width"]
    scene.render.resolution_y = SPEC["envProbe"]["height"]
    exr = os.path.join(OUT, "env.exr")
    scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    w, h, px = save_raw(exr, os.path.join(OUT, "env.rplt"))
    print("ENV", w, h, "mean", float(px[..., :3].mean()))

elif MODE == "calib":
    # 1) equirect orientation: coloured emitters on the six blender axes
    for o in list(scene.objects):
        o.hide_render = True
    probe = B(SPEC["envProbe"]["position"])
    axes = {"+X": ((2, 0, 0), (1, 0, 0)), "-X": ((-2, 0, 0), (0, 1, 1)), "+Y": ((0, 2, 0), (0, 1, 0)),
            "-Y": ((0, -2, 0), (1, 0, 1)), "+Z": ((0, 0, 2), (0, 0, 1)), "-Z": ((0, 0, -2), (1, 1, 0))}
    for k, (d, c) in axes.items():
        sphere("m" + k, probe + Vector(d), 0.25, emissive("m" + k, c, 10.0))
    co, cd = make_camera("probe")
    co.location = probe
    co.rotation_euler = (math.pi / 2, 0, 0)
    cd.type = "PANO"
    cd.panorama_type = "EQUIRECTANGULAR"
    scene.render.resolution_x, scene.render.resolution_y = 256, 128
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False
    exr = os.path.join(OUT, "calib_dirs.exr")
    scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    w, h, px = save_raw(exr, os.path.join(OUT, "calib_dirs.rplt"))
    for k, (d, c) in axes.items():
        cvec = np.array(c, dtype=np.float32)
        score = (px[..., :3] * cvec).sum(-1) - (px[..., :3] * (1 - cvec)).sum(-1) * 2
        ys, xs = np.nonzero(score > 3.0)
        if len(xs):
            print("DIR", k, "u=%.3f v=%.3f" % ((xs.mean() + 0.5) / w, (ys.mean() + 0.5) / h))
    # 2) key light calibration: white diffuse plane at the wheel, key light only
    for o in list(scene.objects):
        o.hide_render = True
    key_obj.hide_render = False
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.0
    white = principled("white", (1, 1, 1), rough=1.0)
    plane = box("calib_plane", (0, 0, 0.0), (0.2, 0.2, 0.001), white)
    co2, cd2 = make_camera("top")
    co2.location = (0, 0, 0.5)
    co2.rotation_euler = (0, 0, 0)
    cd2.type = "ORTHO"
    cd2.ortho_scale = 0.1
    scene.render.resolution_x, scene.render.resolution_y = 32, 32
    exr = os.path.join(OUT, "calib_key.exr")
    scene.render.filepath = exr
    bpy.ops.render.render(write_still=True)
    w, h, px = save_raw(exr, os.path.join(OUT, "calib_key.rplt"))
    print("KEYCALIB radiance_rgb", [float(v) for v in px[h // 2, w // 2, :3]])
