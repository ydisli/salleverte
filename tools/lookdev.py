# Close-up renders of the furniture, without building the casino:
#   Blender -b --factory-startup -P tools/lookdev.py -- <out.png> [samples] [shot]
# shot: chair (default), stools, banquette, all
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
argv = sys.argv[sys.argv.index("--") + 1:]
OUTPNG = argv[0]
SAMPLES_ = int(argv[1]) if len(argv) > 1 else 64
SHOT = argv[2] if len(argv) > 2 else "chair"
sys.argv = [sys.argv[0], "--", "lookdev", os.path.dirname(OUTPNG), str(SAMPLES_)]
src = open(os.path.join(HERE, "blender_scene.py")).read()
cut = src.index("# ---- END OF MATERIALS")
exec(src[:cut])
exec(open(os.path.join(HERE, "furniture.py")).read())

# a corner of a salon: carpet, a green silk wall with mahogany wainscot, warm light
floor_ = box("ld_floor", (0, 0, FLOOR - 0.01), (12, 12, 0.02), principled("ld_carpet", (0.12, 0.03, 0.025), rough=0.95))
box("ld_wall", (0, 2.2, FLOOR + 2), (12, 0.1, 4), cream)
box("ld_wains", (0, 2.13, FLOOR + 0.45), (12, 0.06, 0.9), mahogany)
box("ld_wall2", (-3.2, 0, FLOOR + 2), (0.1, 12, 4), cream)


def area(name, loc, power, size, color=(1.0, 0.8, 0.6)):
    d = bpy.data.lights.new(name, "AREA")
    d.energy = power; d.size = size; d.color = color
    o = bpy.data.objects.new(name, d)
    o.location = loc
    scene.collection.objects.link(o)
    o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return o
area("key", (1.8, -1.6, FLOOR + 2.6), 260, 0.8)
area("fill", (-2.0, -2.2, FLOOR + 1.6), 60, 1.5, (0.8, 0.85, 1.0))
area("rim", (0.6, 1.9, FLOOR + 2.4), 120, 0.5)

if SHOT == "chair":
    put(CHAIR, 0.0, 0.0, math.radians(150), "c0")
    put(CHAIR, -0.9, 0.6, math.radians(-160), "c1")
    cam_loc, tgt, lens = (1.05, -1.45, FLOOR + 1.05), (0.0, 0.05, FLOOR + 0.55), 40
elif SHOT == "stools":
    put(BAR_STOOL, -0.35, 0.0, math.radians(-20), "s0")
    put(SLOT_STOOL, 0.45, 0.25, math.radians(30), "s1")
    cam_loc, tgt, lens = (0.4, -1.9, FLOOR + 1.1), (0.05, 0.1, FLOOR + 0.55), 40
elif SHOT == "banquette":
    put(BANQUETTE, 0.0, 0.6, 0.0, "b0")
    cam_loc, tgt, lens = (1.6, -2.6, FLOOR + 1.4), (0.0, 0.5, FLOOR + 0.6), 35
else:
    put(CHAIR, -0.8, 0.0, math.radians(-20), "c0")
    put(BAR_STOOL, 0.2, 0.1, 0.0, "s0")
    put(SLOT_STOOL, 0.9, 0.2, math.radians(30), "s1")
    cam_loc, tgt, lens = (0.3, -2.6, FLOOR + 1.2), (0.0, 0.1, FLOOR + 0.55), 35

cd = bpy.data.cameras.new("ld_cam")
cd.lens = lens
cam = bpy.data.objects.new("ld_cam", cd)
cam.location = cam_loc
cam.rotation_euler = (Vector(tgt) - Vector(cam_loc)).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(cam)
scene.camera = cam
scene.cycles.samples = SAMPLES_
scene.render.resolution_x, scene.render.resolution_y = 1280, 960
scene.view_settings.view_transform = "AgX"
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_depth = "8"
scene.render.filepath = OUTPNG
bpy.ops.render.render(write_still=True)
print("LOOKDEV", OUTPNG)
