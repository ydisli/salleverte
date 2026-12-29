# The photo studio every slot symbol is shot in: one set-up, so all symbols share lens, light and finish.
# A theme file defines functions that build one object each and registers them:
#
#     from studio import *
#     @symbol("anchor")
#     def anchor(): ...build meshes round the origin, facing -Y (the camera), about 2 units tall...
#     run("deepwater")
#
#   Blender -b --factory-startup -P tools/symbols/<theme>.py -- [name ...]     (no names = all)
#   writes Assets/symbols/<theme>/<name>.png, 512 x 512, transparent.  "sheet" as a name also writes build_assets/symbols_<theme>.png
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix, noise

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SIZE, SAMPLES = 512, 160
_SYMBOLS = {}


def symbol(name, fill=0.90):
    """Register a symbol. `fill`: the share of the frame its larger side takes."""
    def deco(f):
        _SYMBOLS[name] = (f, fill)
        return f
    return deco


# ------------------------------------------------------------------ materials
def mat(name, color, rough=0.3, metal=0.0, coat=0.0, transmission=0.0, ior=1.45, sss=0.0, sss_color=None, bump=0.0, bump_scale=8.0,
        dark=0.0, emission=0.0):
    """A principled material. `dark` > 0 lets grime settle in the hollows (pointiness), which is what makes metal look old and real."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    c = (*color, 1)
    p.inputs["Base Color"].default_value = c
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.04
    p.inputs["Transmission Weight"].default_value = transmission
    p.inputs["IOR"].default_value = ior
    if sss:
        p.inputs["Subsurface Weight"].default_value = sss
        p.inputs["Subsurface Radius"].default_value = tuple(sss_color or color)
        p.inputs["Subsurface Scale"].default_value = 0.15
    if emission:
        p.inputs["Emission Color"].default_value = c
        p.inputs["Emission Strength"].default_value = emission
    if bump:
        n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = bump_scale; n.inputs["Detail"].default_value = 8
        b = nt.nodes.new("ShaderNodeBump"); b.inputs["Strength"].default_value = bump; b.inputs["Distance"].default_value = 0.05
        nt.links.new(n.outputs["Fac"], b.inputs["Height"]); nt.links.new(b.outputs["Normal"], p.inputs["Normal"])
    if dark:
        g = nt.nodes.new("ShaderNodeAmbientOcclusion"); g.inputs["Distance"].default_value = 0.25; g.samples = 8
        r = nt.nodes.new("ShaderNodeValToRGB"); r.color_ramp.elements[0].position = 0.25; r.color_ramp.elements[1].position = 0.85
        r.color_ramp.elements[0].color = (*[v * (1 - dark) * 0.5 for v in color], 1); r.color_ramp.elements[1].color = c
        nt.links.new(g.outputs["AO"], r.inputs["Fac"]); nt.links.new(r.outputs["Color"], p.inputs["Base Color"])
    return m


def GOLD(): return mat("gold", (0.95, 0.62, 0.22), 0.16, 1.0, dark=0.8)
def OLD_GOLD(): return mat("old_gold", (0.80, 0.50, 0.18), 0.30, 1.0, bump=0.12, bump_scale=14, dark=0.9)
def BRASS(): return mat("brass", (0.83, 0.62, 0.28), 0.22, 1.0, dark=0.8)
def SILVER(): return mat("silver", (0.84, 0.84, 0.86), 0.16, 1.0, dark=0.8)
def STEEL(): return mat("steel", (0.45, 0.46, 0.48), 0.32, 1.0, dark=0.8)
def IRON(): return mat("iron", (0.10, 0.10, 0.11), 0.45, 0.9, bump=0.25, bump_scale=20, dark=0.7)
def ENAMEL(name, color): return mat("enamel_" + name, color, 0.25, 0.0, coat=1.0)
def GEM(name, color, ior=1.76): return mat("gem_" + name, color, 0.0, 0.0, transmission=1.0, ior=ior)
def WOOD(name="wood", color=(0.23, 0.10, 0.04)): return mat(name, color, 0.45, 0.0, coat=0.3, bump=0.35, bump_scale=9)


# ------------------------------------------------------------------ geometry (x right, z up, -y towards the camera)
def add(mesh, material=None, smooth=40.0, name="part"):
    o = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(o)
    if material: mesh.materials.append(material)
    if smooth is not None:
        for p in mesh.polygons: p.use_smooth = True
        mesh.set_sharp_from_angle(angle=math.radians(smooth))
    return o


def _finish(bm, material, smooth, name="part"):
    me = bpy.data.meshes.new(name); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    return add(me, material, smooth, name)


def ball(r=1.0, loc=(0, 0, 0), scale=(1, 1, 1), material=None, seg=64):
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=seg // 2, radius=r)
    o = _finish(bm, material, 180); o.location = loc; o.scale = scale; return o


def cylinder(r=1.0, h=1.0, loc=(0, 0, 0), rot=(0, 0, 0), material=None, r2=None, seg=64, bevel=0.0):
    bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r, radius2=r if r2 is None else r2, depth=h)
    o = _finish(bm, material, 40); o.location = loc; o.rotation_euler = rot
    if bevel: soften(o, bevel)
    return o


def torus(R=1.0, r=0.2, loc=(0, 0, 0), rot=(math.pi / 2, 0, 0), material=None, seg=96, ring=24):
    """Default rotation: a ring standing up and facing the camera."""
    bm = bmesh.new(); vs = []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        vs.append([bm.verts.new(((R + r * math.cos(b)) * math.cos(a), (R + r * math.cos(b)) * math.sin(a), r * math.sin(b)))
                   for b in [2 * math.pi * j / ring for j in range(ring)]])
    for i in range(seg):
        for j in range(ring):
            bm.faces.new((vs[i][j], vs[(i + 1) % seg][j], vs[(i + 1) % seg][(j + 1) % ring], vs[i][(j + 1) % ring]))
    o = _finish(bm, material, 180); o.location = loc; o.rotation_euler = rot; return o


def cube(size=(1, 1, 1), loc=(0, 0, 0), rot=(0, 0, 0), material=None, bevel=0.03):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts: v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    o = _finish(bm, material, 40); o.location = loc; o.rotation_euler = rot
    if bevel: soften(o, bevel)
    return o


def lathe(profile, material=None, seg=128, loc=(0, 0, 0), rot=(0, 0, 0), smooth=35.0):
    """Revolve [(radius, height), ...] round the z axis."""
    bm = bmesh.new(); rings = []
    for (r, z) in profile:
        rings.append([bm.verts.new((r * math.cos(2 * math.pi * k / seg), r * math.sin(2 * math.pi * k / seg), z)) for k in range(seg)] if r > 1e-5 else [bm.verts.new((0, 0, z))])
    for a, b in zip(rings, rings[1:]):
        for k in range(seg):
            q = [a[k % len(a)], a[(k + 1) % len(a)], b[(k + 1) % len(b)], b[k % len(b)]]
            q = [v for i, v in enumerate(q) if v not in q[:i]]
            if len(q) >= 3: bm.faces.new(q)
    o = _finish(bm, material, smooth); o.location = loc; o.rotation_euler = rot; return o


def plate(outline, depth=0.2, material=None, bevel=0.04, holes=(), y=0.0, segments=4, resolution=1):
    """Extrude a flat outline [(x, z), ...] (and holes) towards the camera, with a rounded edge."""
    cu = bpy.data.curves.new("plate", "CURVE"); cu.dimensions = "2D"; cu.fill_mode = "BOTH"
    for pts in [outline, *holes]:
        s = cu.splines.new("POLY"); s.points.add(len(pts) - 1)
        for i, (x, z) in enumerate(pts): s.points[i].co = (x, z, 0, 1)
        s.use_cyclic_u = True
    cu.extrude = max(depth / 2 - bevel, 0.001); cu.bevel_depth = bevel; cu.bevel_resolution = segments
    return _curve_object(cu, material, y)


def text(s, font="/System/Library/Fonts/Supplemental/Didot.ttc", size=2.0, depth=0.25, bevel=0.04, material=None, y=0.0, loc=(0, 0), offset=0.0):
    cu = bpy.data.curves.new("text", "FONT"); cu.body = s; cu.size = size; cu.font = bpy.data.fonts.load(font)
    cu.align_x = "CENTER"; cu.align_y = "CENTER"; cu.extrude = max(depth / 2 - bevel, 0.001); cu.bevel_depth = bevel; cu.bevel_resolution = 4; cu.offset = offset
    return _curve_object(cu, material, y, loc)


def _curve_object(cu, material, y, loc=(0, 0)):
    o = bpy.data.objects.new("c", cu); bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(o); me.materials.clear()
    n = add(me, material, 50); n.rotation_euler = (math.pi / 2, 0, 0); n.location = (loc[0], y, loc[1]); return n


def tube(points, r=0.1, material=None, closed=False, taper=None, res=12):
    """A smooth round rod through 3D points."""
    cu = bpy.data.curves.new("tube", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = 8; cu.use_fill_caps = True; cu.resolution_u = res
    s = cu.splines.new("NURBS"); s.points.add(len(points) - 1); s.order_u = min(4, len(points)); s.use_endpoint_u = not closed; s.use_cyclic_u = closed
    for i, p in enumerate(points): s.points[i].co = (*p, 1); s.points[i].radius = taper[i] if taper else 1.0
    o = bpy.data.objects.new("tube", cu); bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o); me.materials.clear()
    return add(me, material, 60)


def soften(o, width=0.04, segments=4):
    m = o.modifiers.new("bevel", "BEVEL"); m.width = width; m.segments = segments; m.limit_method = "ANGLE"; m.angle_limit = math.radians(35); m.harden_normals = True
    return o


def subdivide(o, levels=2):
    m = o.modifiers.new("sub", "SUBSURF"); m.levels = levels; m.render_levels = levels
    for p in o.data.polygons: p.use_smooth = True
    return o


def group(objs, loc=(0, 0, 0), rot=(0, 0, 0), scale=1.0):
    e = bpy.data.objects.new("group", None); bpy.context.scene.collection.objects.link(e)
    for o in objs: o.parent = e
    e.location = loc; e.rotation_euler = rot; e.scale = (scale,) * 3 if isinstance(scale, (int, float)) else scale
    return e


def circle(r, n=96, cx=0.0, cz=0.0): return [(cx + r * math.cos(2 * math.pi * k / n), cz + r * math.sin(2 * math.pi * k / n)) for k in range(n)]


def brilliant(material, r=1.0, seg=8, crown=0.33, pavilion=0.86, table=0.56, loc=(0, 0, 0), rot=(math.radians(62), 0, 0), stretch=(1, 1, 1)):
    """A properly cut stone: table, star, bezel, girdle and pavilion facets, flat shaded."""
    bm = bmesh.new(); n = seg * 2
    def ring(rad, z, off, count): return [bm.verts.new((rad * math.cos(2 * math.pi * (k + off) / count), rad * math.sin(2 * math.pi * (k + off) / count), z)) for k in range(count)]
    T = ring(r * table, r * crown, 0, seg); M = ring(r * 0.80, r * crown * 0.55, 0.5, seg); G = ring(r, 0.0, 0, n); G2 = ring(r, -0.03 * r, 0, n)
    L = ring(r * 0.42, -r * pavilion * 0.58, 0.5, seg); C = bm.verts.new((0, 0, -r * pavilion))
    bm.faces.new(T)
    for k in range(seg):
        k1 = (k + 1) % seg; g = 2 * k
        bm.faces.new((T[k], M[k], T[k1]))
        bm.faces.new((T[k], M[k - 1], G[g], M[k]))
        bm.faces.new((M[k], G[g], G[g + 1])); bm.faces.new((M[k], G[g + 1], G[(g + 2) % n]))
        bm.faces.new((G2[g], G2[g + 1], L[k])); bm.faces.new((G2[g + 1], G2[(g + 2) % n], L[k]))
        bm.faces.new((G2[g], L[k], C, L[k - 1]))
    for k in range(n): bm.faces.new((G[k], G[(k + 1) % n], G2[(k + 1) % n], G2[k]))
    o = _finish(bm, material, None); o.location = loc; o.rotation_euler = rot; o.scale = stretch; return o


# ------------------------------------------------------------------ the shoot
def _reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
    for d in pr.devices: d.use = True
    s.cycles.device = "GPU"; s.cycles.samples = SAMPLES; s.cycles.use_denoising = True; s.cycles.denoiser = "OPENIMAGEDENOISE"
    s.cycles.max_bounces = 14; s.cycles.transmission_bounces = 14; s.cycles.film_transparent_glass = False; s.cycles.sample_clamp_indirect = 6
    s.render.film_transparent = True; s.render.resolution_x = s.render.resolution_y = SIZE
    s.render.image_settings.file_format = "PNG"; s.render.image_settings.color_mode = "RGBA"
    s.view_settings.view_transform = "AgX"; s.view_settings.look = "AgX - Medium High Contrast"
    # softboxes for the light, and dark flags between them so metal and stones have something to reflect
    w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.055, 0.045, 0.040, 1)
    def soft(loc, size, power, color, target=(0, 0, 0)):
        l = bpy.data.lights.new("soft", "AREA"); l.shape = "RECTANGLE"; l.size, l.size_y = size; l.energy = power; l.color = color
        o = bpy.data.objects.new("soft", l); o.location = loc; o.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        s.collection.objects.link(o)
    soft((-3.2, -4.5, 4.2), (2.6, 2.6), 620, (1.0, 0.95, 0.88))     # key, upper left
    soft((4.6, -3.0, 1.0), (0.9, 4.0), 220, (1.0, 0.90, 0.78))      # strip, right
    soft((-4.8, -1.5, -0.5), (0.6, 3.6), 110, (0.85, 0.92, 1.0))    # cool edge, left
    soft((0.5, 3.6, 3.8), (3.5, 1.2), 420, (1.0, 0.93, 0.82))       # rim, behind
    soft((0.0, -4.5, -3.8), (4.0, 1.0), 60, (1.0, 0.85, 0.65))      # warm bounce from below


def _shoot(theme, name):
    build, fill = _SYMBOLS[name]
    _reset(); build()
    s = bpy.context.scene; bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get(); lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in s.objects:
        if o.type != "MESH" or o.hide_render: continue
        e = o.evaluated_get(dg); m = e.to_mesh()
        for v in m.vertices:
            c = e.matrix_world @ v.co
            lo = Vector(map(min, lo, c)); hi = Vector(map(max, hi, c))
        e.to_mesh_clear()
    cd = bpy.data.cameras.new("cam"); co = bpy.data.objects.new("cam", cd); s.collection.objects.link(co); s.camera = co
    mid = (lo + hi) / 2; span = max(hi.x - lo.x, hi.z - lo.z) / fill
    cd.lens = 85; cd.sensor_width = 36; dist = span * 85 / 36 + (hi.y - lo.y) / 2
    co.location = (mid.x, mid.y - dist, mid.z); co.rotation_euler = (math.pi / 2, 0, 0)
    out = os.path.join(ROOT, "Assets", "symbols", theme, name + ".png"); s.render.filepath = out
    bpy.ops.render.render(write_still=True); print("SYMBOL", theme, name, out, flush=True)


def run(theme):
    names = [a for a in ARGS if a != "sheet"] or list(_SYMBOLS)
    for n in names: _shoot(theme, n)
    if "sheet" in ARGS or not ARGS:
        files = [os.path.join(ROOT, "Assets", "symbols", theme, n + ".png") for n in _SYMBOLS]
        files = [f for f in files if os.path.exists(f)]; os.makedirs(os.path.join(ROOT, "build_assets"), exist_ok=True)
        import subprocess
        k = len(files); cols = min(6, k); lay = "|".join(f"{(i % cols) * 256}_{(i // cols) * 256}" for i in range(k))
        f = "".join(f"[{i}]scale=256:256[s{i}];color=0x2a211b:256x256[b{i}];[b{i}][s{i}]overlay=shortest=1:format=auto,trim=end_frame=1[o{i}];" for i in range(k))
        f += "".join(f"[o{i}]" for i in range(k)) + (f"xstack=inputs={k}:layout={lay}:fill=0x2a211b" if k > 1 else "null")
        cmd = ["/opt/homebrew/bin/ffmpeg", "-v", "error", "-y"]
        for p in files: cmd += ["-i", p]
        subprocess.run(cmd + ["-filter_complex", f, "-frames:v", "1", os.path.join(ROOT, "build_assets", f"symbols_{theme}.png")])
        print("SHEET", f"build_assets/symbols_{theme}.png")
