# Tonemapped PNG preview of a linear EXR (AgX, like a camera would show it).
# Blender -b --factory-startup -P tools/preview.py -- in.exr out.png exposure
import bpy, sys
a = sys.argv[sys.argv.index("--") + 1:]
sc = bpy.context.scene
sc.view_settings.view_transform = "AgX"
sc.view_settings.exposure = float(a[2]) if len(a) > 2 else 0.0
sc.render.image_settings.file_format = "PNG"
img = bpy.data.images.load(a[0])
img.scale(img.size[0] // 2, img.size[1] // 2)
img.save_render(a[1], scene=sc)
