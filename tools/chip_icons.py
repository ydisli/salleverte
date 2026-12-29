# Renders the HUD's chip buttons from the real chips: the same mesh, clay material and printed faces
# (build_assets/chips.png) as the chips on the tables, lit like the room, on a transparent background.
#   Blender -b --factory-startup -P tools/chip_icons.py -- <outdir> [samples]
# writes <outdir>/chip_<i>.png for i in 0..<6 (1, 5, 25, 100, 500, 1000).
import bpy, bmesh, math, os, sys

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "/tmp"
SAMPLES = int(argv[1]) if len(argv) > 1 else 256
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"; prefs.get_devices()
    for d in prefs.devices: d.use = True
    scene.cycles.device = "GPU"
except Exception:
    pass
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = 256
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.world = bpy.data.worlds.new("w")
scene.world.use_nodes = True
bg = scene.world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.30, 0.20, 0.12, 1)
bg.inputs["Strength"].default_value = 0.08

m = bpy.data.materials.new("chip_clay")
m.use_nodes = True
nt = m.node_tree
p = nt.nodes["Principled BSDF"]
p.inputs["Roughness"].default_value = 0.58
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", "chips.png"))
tex.interpolation = "Cubic"
nt.links.new(tex.outputs["Color"], p.inputs["Base Color"])
nz = nt.nodes.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 2500.0; nz.inputs["Detail"].default_value = 4.0
bump = nt.nodes.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.08; bump.inputs["Distance"].default_value = 0.00005
nt.links.new(nz.outputs["Fac"], bump.inputs["Height"]); nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])


def chip_mesh(tile):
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
        ft = bm.faces.new([verts[3][k], verts[3][j], top]); fb = bm.faces.new([verts[0][j], verts[0][k], bot])
        for f in (ft, fb):
            for l in f.loops:
                l[uvl].uv = face_uv(l.vert.co.x, l.vert.co.y)
    me = bpy.data.meshes.new(f"chip_{tile}")
    bm.to_mesh(me); bm.free()
    for poly in me.polygons:
        poly.use_smooth = abs(poly.normal.z) < 0.9
    me.materials.append(m)
    return me


def light(name, kind, loc, energy, color, size=0.05):
    l = bpy.data.lights.new(name, kind); l.energy = energy; l.color = color
    if kind == "AREA": l.size = size
    else: l.shadow_soft_size = size
    o = bpy.data.objects.new(name, l); o.location = loc
    scene.collection.objects.link(o)
    d = -o.location
    o.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    return o

# a warm lamp above and to the left, a dim cool bounce from the felt side, a thin rim behind
light("key", "AREA", (-0.06, 0.05, 0.12), 0.32, (1.0, 0.80, 0.60), 0.08)
light("fill", "AREA", (0.08, -0.06, 0.03), 0.04, (0.75, 0.85, 0.80), 0.10)
light("rim", "AREA", (0.0, 0.10, 0.04), 0.12, (1.0, 0.85, 0.7), 0.04)

cam = bpy.data.cameras.new("cam"); cam.lens = 85; cam.sensor_width = 36; cam.clip_start = 0.002
co = bpy.data.objects.new("cam", cam); scene.collection.objects.link(co); scene.camera = co
tilt = math.radians(28)            # seen from a seated player's eye, a little above the rail
dist = 0.118
co.location = (0, -dist * math.sin(tilt), dist * math.cos(tilt))
co.rotation_euler = (tilt, 0, 0)

for i in range(6):
    o = bpy.data.objects.new(f"chip{i}", chip_mesh(i))
    o.rotation_euler = (0, 0, math.radians((-7, 5, -3, 8, -5, 3)[i]))   # upright, a touch off, like a real stack
    scene.collection.objects.link(o)
    scene.render.filepath = os.path.join(OUT, f"chip_{i}.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(o)
    print("CHIP", i)
