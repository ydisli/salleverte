# The slot machines' cabinets. Run inside blender_scene.py (shares its helpers and SPEC).
# Every machine is described in Assets/machines.json; the playable one always stands at the same spot ("stage"),
# with its neighbours either side and the rest of the hall behind, so each has its own plate but one live position.
# Machine frame, metres: u across (player's right), v up from the window centre, w towards the player.
import random
from mathutils import Matrix

MJ = json.load(open(os.path.join(ROOT, "Assets", "machines.json")))
MBYID = {m["id"]: m for m in MJ["machines"]}
CAB = MJ["cabinets"]
STAGE = MJ["stage"]                    # x, z of the glass
FF = lambda O: FLOOR - O[1]            # the floor in the machine frame


# ---------------------------------------------------------------- finishes
def clean_metal(name, color, rough, brushed=0.0, along="u"):
    """Metal as it is on a machine that is wiped down every night: even gloss, a hint of brushing, faint hand marks."""
    if name in MATS: return MATS[name]
    m = principled(name, color, rough=rough, metal=1.0)
    nt = m.node_tree; N, L = nt.nodes, nt.links; p = N["Principled BSDF"]
    tc = N.new("ShaderNodeTexCoord")
    n = N.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 3.5; n.inputs["Detail"].default_value = 3
    L.new(tc.outputs["Object"], n.inputs["Vector"])
    r = N.new("ShaderNodeMapRange"); r.inputs["To Min"].default_value = rough * 0.85; r.inputs["To Max"].default_value = rough * 1.25
    L.new(n.outputs["Fac"], r.inputs["Value"]); L.new(r.outputs["Result"], p.inputs["Roughness"])
    if brushed:
        mp = N.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (900, 6, 900) if along == "u" else (900, 900, 6)
        b = N.new("ShaderNodeTexNoise"); b.inputs["Scale"].default_value = 1.0; b.inputs["Detail"].default_value = 2
        bp = N.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = brushed; bp.inputs["Distance"].default_value = 0.0002
        L.new(tc.outputs["Object"], mp.inputs["Vector"]); L.new(mp.outputs["Vector"], b.inputs["Vector"])
        L.new(b.outputs["Fac"], bp.inputs["Height"]); L.new(bp.outputs["Normal"], p.inputs["Normal"])
    return m


def gloss_paint(name, color, rough=0.32):
    m = principled("paint_" + name, color, rough=rough, coat=1.0)
    m.node_tree.nodes["Principled BSDF"].inputs["Coat Roughness"].default_value = 0.03
    return m


STEEL = clean_metal("cab_steel", (0.66, 0.65, 0.63), 0.24, brushed=0.10)
CHROME = clean_metal("cab_chrome", (0.86, 0.855, 0.84), 0.055)
BRASSY = clean_metal("cab_brass", (0.80, 0.57, 0.26), 0.20, brushed=0.06)
GILT = clean_metal("cab_gilt", (0.92, 0.66, 0.28), 0.13)
BRONZE = clean_metal("cab_bronze", (0.34, 0.215, 0.125), 0.30, brushed=0.06)
IRON = worn("cab_iron", (0.030, 0.028, 0.026), 0.34, 0.46, metal=0.85, scale=9.0)
DARK = principled("cab_dark", (0.010, 0.0095, 0.009), rough=0.55)
BLACK = gloss_paint("black", (0.006, 0.006, 0.0065), 0.25)
WALNUT = real_wood("cab_walnut", (0.55, 0.38, 0.27), coat=0.6, gloss=0.08, scale=1.3, image="walnut_straight_v.jpg")
OAK = real_wood("cab_oak", (0.80, 0.78, 0.60), coat=0.35, gloss=0.16, scale=1.3, image="walnut_straight_v.jpg")
# the sloping shelves face the lamps: a duller, darker finish of the same metal, as on real ones, where hands rest
# raised lettering is satin, so it catches the lamp from every side and reads on any ground
LETTER = {"gilt": clean_metal("letter_gilt", (0.98, 0.74, 0.36), 0.36), "brass": clean_metal("letter_brass", (0.90, 0.68, 0.34), 0.38), "chrome": clean_metal("letter_silver", (0.92, 0.92, 0.91), 0.36)}
SHELF = {"steel": clean_metal("shelf_steel", (0.33, 0.325, 0.315), 0.34, brushed=0.10), "chrome": clean_metal("shelf_chrome", (0.22, 0.217, 0.212), 0.28, brushed=0.06),
         "brass": clean_metal("shelf_brass", (0.30, 0.205, 0.09), 0.32, brushed=0.08)}
# the frames round the screens: satin, so the lamps draw a soft line along them instead of a white one
FRAME = {"steel": clean_metal("frame_steel", (0.44, 0.435, 0.42), 0.36, brushed=0.08), "chrome": clean_metal("frame_chrome", (0.40, 0.395, 0.385), 0.30), "brass": clean_metal("frame_brass", (0.56, 0.385, 0.165), 0.34, brushed=0.06),
         "gilt": clean_metal("frame_gilt", (0.62, 0.42, 0.17), 0.30), "bronze": clean_metal("frame_bronze", (0.30, 0.19, 0.11), 0.36, brushed=0.06)}
CREAM = principled("cab_cream_plastic", (0.70, 0.66, 0.56), rough=0.28, coat=0.6, emission=(1.0, 0.84, 0.60), strength=0.10)
BUTTON_INK = principled("cab_ink", (0.012, 0.010, 0.010), rough=0.5)
FINISH = {"walnut": WALNUT, "oak": OAK, "black": BLACK, "red": gloss_paint("red", (0.20, 0.006, 0.008)), "navy": gloss_paint("navy", (0.006, 0.014, 0.055)),
          "green": gloss_paint("green", (0.006, 0.050, 0.026)), "cream": gloss_paint("cream", (0.58, 0.50, 0.37)), "burgundy": gloss_paint("burgundy", (0.085, 0.006, 0.014)),
          "umber": gloss_paint("umber", (0.050, 0.022, 0.010)), "teal": gloss_paint("teal", (0.004, 0.040, 0.046)), "charcoal": gloss_paint("charcoal", (0.018, 0.018, 0.020)),
          "steel": STEEL, "chrome": CHROME, "brass": BRASSY, "gilt": GILT, "bronze": BRONZE, "iron": IRON}


# ---------------------------------------------------------------- shapes
def rr(u0, u1, v0, v1, r, n=8):
    """Rounded rectangle, counter-clockwise."""
    out = []
    for cu, cv, a0 in [(u1 - r, v0 + r, -90), (u1 - r, v1 - r, 0), (u0 + r, v1 - r, 90), (u0 + r, v0 + r, 180)]:
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n); out.append((cu + r * math.cos(a), cv + r * math.sin(a)))
    return out


def arch(u0, u1, v0, v1, rise, r=0.012, n=40):
    """A panel with a segmental arched top: v1 at the springing, v1 + rise at the crown."""
    half = (u1 - u0) / 2; R = (half * half + rise * rise) / (2 * rise); cv = v1 + rise - R; a = math.asin(min(1, half / R))
    return [(u0 + r, v0), (u1 - r, v0), (u1, v0 + r)] + [((u0 + u1) / 2 + R * math.sin(a - 2 * a * k / n), cv + R * math.cos(a - 2 * a * k / n)) for k in range(n + 1)] + [(u0, v0 + r)]


def smooth_mesh(name, verts, faces, mat, angle=35):
    me = bpy.data.meshes.new(name); me.from_pydata(verts, [], faces); me.update()
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free()
    for p in me.polygons: p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(angle))
    return obj_from_mesh(name, me, mat)


def sweep_frame(name, O, outline, prof, mat, angle=30):
    """Sweep a section round a closed outline. prof: (outwards from the outline, w) pairs."""
    n = len(outline); nrm = []
    for k in range(n):
        a, b, c = outline[k - 1], outline[k], outline[(k + 1) % n]
        d1 = Vector((b[0] - a[0], b[1] - a[1])).normalized(); d2 = Vector((c[0] - b[0], c[1] - b[1])).normalized()
        n1, n2 = Vector((d1.y, -d1.x)), Vector((d2.y, -d2.x)); m = n1 + n2; nrm.append(m / max(1e-6, m.dot(n1)))
    P = len(prof); vs, fs = [], []
    for k, (u, v) in enumerate(outline):
        for (o, w) in prof: vs.append(sB(O, u + nrm[k].x * o, v + nrm[k].y * o, w))
    for k in range(n):
        for j in range(P - 1):
            a = k * P + j; b = ((k + 1) % n) * P + j; fs.append((a, b, b + 1, a + 1))
    return smooth_mesh(name, vs, fs, mat, angle)


def slab_uv(name, O, outline, w0, w1, mat, bevel=0.0):
    """A flat piece with this outline between two depths."""
    n = len(outline)
    vs = [sB(O, u, v, w0) for u, v in outline] + [sB(O, u, v, w1) for u, v in outline]
    fs = [tuple(range(n)), tuple(range(n, 2 * n))] + [(k, (k + 1) % n, n + (k + 1) % n, n + k) for k in range(n)]
    o = smooth_mesh(name, vs, fs, mat)
    if bevel:
        m = o.modifiers.new("b", "BEVEL"); m.width = bevel; m.segments = 3; m.limit_method = "ANGLE"; m.angle_limit = math.radians(40)
    return o


def section(name, O, u0, u1, prof, mat, bevel=0.004):
    """A section drawn in (w, v), run across the machine from u0 to u1."""
    n = len(prof); vs = [sB(O, u0, v, w) for w, v in prof] + [sB(O, u1, v, w) for w, v in prof]
    fs = [tuple(range(n)), tuple(range(n, 2 * n))] + [(k, (k + 1) % n, n + (k + 1) % n, n + k) for k in range(n)]
    o = smooth_mesh(name, vs, fs, mat, 25)
    if bevel:
        m = o.modifiers.new("b", "BEVEL"); m.width = bevel; m.segments = 3; m.limit_method = "ANGLE"; m.angle_limit = math.radians(25)
    return o


def turned(name, O, u, v, w, prof, mat, axis="w", seg=48):
    """A turned part: prof is (radius, along) pairs; the axis points at the player (w) or up (v) or across (u)."""
    vs, fs = [], []
    for (r, h) in prof:
        for k in range(seg):
            c, s = r * math.cos(2 * math.pi * k / seg), r * math.sin(2 * math.pi * k / seg)
            vs.append(sB(O, *((u + c, v + s, w + h) if axis == "w" else (u + c, v + h, w + s) if axis == "v" else (u + h, v + c, w + s))))
    for j in range(len(prof) - 1):
        for k in range(seg): fs.append((j * seg + k, j * seg + (k + 1) % seg, (j + 1) * seg + (k + 1) % seg, (j + 1) * seg + k))
    fs.append(tuple(range((len(prof) - 1) * seg, len(prof) * seg)))
    return smooth_mesh(name, vs, fs, mat, 35)


def screw(name, O, u, v, w, mat, r=0.0055):
    turned(name, O, u, v, w, [(r, 0), (r, 0.0015), (r * 0.8, 0.0028), (r * 0.35, 0.0034)], mat, seg=20)
    s = sbox(name + "_slot", O, u - r * 0.75, u + r * 0.75, v - 0.0005, v + 0.0005, w + 0.0025, w + 0.0038, BUTTON_INK)
    s.rotation_euler = (random.random() * 3, 0, 0)


FONTS = "/System/Library/Fonts/Supplemental/"
def letters(name, O, s, u, v, w, size, mat, depth=0.006, font="Rockwell.ttc", width=None, bevel=0.0012, tilt=0.0, spacing=1.0):
    """Raised lettering facing the player; scaled down to fit `width`."""
    cu_ = bpy.data.curves.new(name, "FONT"); cu_.body = s; cu_.size = size; cu_.align_x = "CENTER"; cu_.align_y = "CENTER"; cu_.space_character = spacing
    path = font if font.startswith("/") else FONTS + font
    cu_.font = bpy.data.fonts.load(path, check_existing=True); cu_.extrude = depth / 2; cu_.bevel_depth = bevel; cu_.bevel_resolution = 2
    o = bpy.data.objects.new(name, cu_); scene.collection.objects.link(o); cu_.materials.append(mat)
    bpy.context.view_layer.update()
    k = min(1.0, width / max(o.dimensions.x, 1e-6)) if width else 1.0
    o.scale = (k, k, 1); o.location = sB(O, u, v, w + depth / 2)
    # local x -> blender -y (player's right), local y -> up, local z -> -x (towards the player)
    M = Matrix(((0, 0, -1), (-1, 0, 0), (0, 1, 0))); o.rotation_euler = (M @ Matrix.Rotation(-tilt, 3, "X")).to_euler()
    return o


def printed(name, png, strength, rough=0.10):
    """Printed art behind glass, lit from behind. Falls back to a plain dark pane while the art does not exist yet."""
    path = os.path.join(ROOT, "build_assets", png)
    if not os.path.exists(path): return principled("art_missing", (0.10, 0.09, 0.08), rough=0.3)
    m = image_material("art_" + name, path, strength, rough=rough)
    q = m.node_tree.nodes["Principled BSDF"]; q.inputs["Coat Weight"].default_value = 0.0; q.inputs["Specular IOR Level"].default_value = 0.30      # coated glass: the hall's lamps show in it only faintly
    return m


def art_panel(name, O, outline, w, mat):
    us = [p[0] for p in outline]; vs_ = [p[1] for p in outline]; u0, u1, v0, v1 = min(us), max(us), min(vs_), max(vs_)
    me = bpy.data.meshes.new(name); me.from_pydata([sB(O, u, v, w) for u, v in outline], [], [tuple(range(len(outline)))])
    uv = me.uv_layers.new()
    for l in me.loops: uv.data[l.index].uv = ((outline[l.vertex_index][0] - u0) / (u1 - u0), (outline[l.vertex_index][1] - v0) / (v1 - v0))
    return obj_from_mesh(name, me, mat)


def push_button(name, O, u, w_slope, size, label, cap=None, lit=0.10, ink=BUTTON_INK):
    """A square key on the sloping shelf: w_slope maps (0..1 up the slope) to (w, v) and the tilt."""
    (w, v), tilt = w_slope(0.5); hw_, hh_ = size
    M = Matrix(((0, 0, -1), (-1, 0, 0), (0, 1, 0))) @ Matrix.Rotation(tilt, 3, "X")
    def part(nm, sx, sy, z0, z1, mat, bev):
        o = box(nm, (0, 0, 0), (sx, sy, z1 - z0), mat, bev); o.rotation_euler = M.to_euler()
        o.location = sB(O, u, v, w) + M @ Vector((0, 0, (z0 + z1) / 2)); return o
    part(name + "_well", 2 * hw_ + 0.010, 2 * hh_ + 0.010, -0.004, 0.006, BLACK, 0.003)
    part(name + "_cap", 2 * hw_, 2 * hh_, 0.0, 0.015, cap or CREAM, 0.0035)
    for k, line in enumerate(label.split("\n")):
        n = label.count("\n") + 1
        t = letters(f"{name}_t{k}", O, line, 0, 0, 0, 0.0155, ink, depth=0.0003, font="/System/Library/Fonts/Supplemental/Arial Bold.ttf", width=1.7 * hw_, bevel=0)
        t.rotation_euler = M.to_euler(); t.location = sB(O, u, v, w) + M @ Vector((0, ((n - 1) / 2 - k) * 0.0165, 0.0152))


def coins(name, O, u, v, w, n, spread, mat, seed=1):
    rnd = random.Random(seed)
    for k in range(n):
        a, r = rnd.random() * 6.28, math.sqrt(rnd.random())
        c = cyl(f"{name}_{k}", sB(O, u + spread[0] * r * math.cos(a), v + 0.0022 * (1 + k % 9) * (1.2 - r), w + spread[1] * r * math.sin(a)), 0.0125, 0.0018, mat, verts=32)
        c.rotation_euler = (rnd.uniform(-0.45, 0.45), rnd.uniform(-0.45, 0.45), 0)
        md = c.modifiers.new("b", "BEVEL"); md.width = 0.0004; md.segments = 2


# ---------------------------------------------------------------- mechanical machines
def drums(tag, O, C, M, live):
    """The reels themselves, for the machines nobody is playing; on the live one they only throw light and shadow."""
    path = os.path.join(ROOT, "build_assets", f"strip_{M['id']}.png")
    if os.path.exists(path):
        mat = image_material("strip_" + M["id"], path, 0.0, rough=0.55); mat.node_tree.nodes["Principled BSDF"].inputs["Coat Weight"].default_value = 0.0
    else: mat = CREAM
    n, R, W, S = C["reels"], M.get("reelRadius", C["reelRadius"]), C["reelWidth"], C["reelSpacing"]
    rnd = random.Random(M["id"])
    for i in range(n):
        uc = (i - (n - 1) / 2) * S; seg = 120; stops = M.get("stops", 22); turn = rnd.randrange(stops) / stops if not live else 0
        vs, fs, uv = [], [], []
        for k in range(seg + 1):
            a = 2 * math.pi * k / seg
            for s in (-0.5, 0.5):
                vs.append(sB(O, uc + s * W, -R * math.sin(a), -C["reelInset"] - R + R * math.cos(a))); uv.append(((i + s + 0.5) / n, 1 - ((k / seg + turn + 0.5 / stops) % 1.0)))
        for k in range(seg): fs.append((2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2))
        me = bpy.data.meshes.new(f"{tag}_drum_{i}"); me.from_pydata(vs, [], fs); ul = me.uv_layers.new()
        for p in me.polygons:
            p.use_smooth = True; row = [uv[me.loops[l].vertex_index] for l in p.loop_indices]; top = max(q[1] for q in row)
            for l, q in zip(p.loop_indices, row): ul.data[l].uv = (q[0], q[1] + 1 if top - q[1] > 0.5 else q[1])
        o = obj_from_mesh(me.name, me, mat)
        if live: o.visible_camera = False
    # index wheels and the shaft between the drums
    for i in (range(n + 1) if n == 3 else (0, n)):
        ug = (i - n / 2) * S
        turned(f"{tag}_index_{i}", O, ug - 0.0015, 0, -C["reelInset"] - R, [(R * 0.99, 0), (R * 0.99, 0.003), (R * 0.93, 0.003), (R * 0.90, 0.0015), (R * 0.4, 0.0015)], STEEL, axis="u", seg=72)
    shaft = cyl(f"{tag}_shaft", sB(O, 0, 0, -C["reelInset"] - R), 0.010, 2 * C["halfSize"][0] + 0.02, STEEL, verts=24); shaft.rotation_euler = (math.pi / 2, 0, 0)


def lever(tag, O, C, live, ball):
    pu, pv, pw = C["pivot"]
    turned(f"{tag}_boss", O, pu - 0.052, pv, pw, [(0.062, 0), (0.062, 0.010), (0.056, 0.016), (0.046, 0.018), (0.043, 0.030), (0.036, 0.036), (0.014, 0.038)], CHROME, axis="u")
    if live: return
    a, b = sB(O, pu, pv, pw), sB(O, pu, pv + C["leverLength"] * 0.96, pw - 0.03)
    rod = cyl(f"{tag}_rod_", (a + b) / 2, 0.010, (b - a).length, CHROME, verts=20); rod.rotation_euler = Vector((0, 0, 1)).rotation_difference(b - a).to_euler()
    k = sphere(f"{tag}_knob", b, 0.034, ball)
    k.modifiers.new("s", "SUBSURF").render_levels = 2


def reel_cabinet(tag, O, M, live):
    """A stepper machine: a case of wood or paint, a deep metal hood round the reels, a back-lit pay glass above
    and a sloping shelf with keys and a coin bowl below."""
    C = CAB[M["cabinet"]]; hw, hh = C["halfSize"]; F = FF(O)
    case, metal, trim = FINISH[M["case"]], FINISH[M["metal"]], FINISH[M["trim"]]
    U = C["bodyHalf"]; arched = M.get("top") == "arch"; T = 0.425
    # case: two sides, back, plinth; everything between is dark
    for s in (-1, 1):
        a, b = sorted((s * U, s * (U + 0.042)))
        slab_side = section(f"{tag}_side_{s}", O, a, b, [(-0.50, F + 0.05), (0.035, F + 0.05), (0.035, -0.46), (0.060, -0.40), (0.060, -0.20), (0.020, -0.10), (0.020, T), (-0.50, T)], case, 0.006)
        sbox(f"{tag}_edge_{s}", O, s * (U + 0.021) - 0.006, s * (U + 0.021) + 0.006, -0.10, T - 0.01, 0.0195, 0.0245, trim, 0.002)
    sbox(f"{tag}_back", O, -U, U, F, T, -0.50, -0.42, DARK)
    sbox(f"{tag}_plinth", O, -U - 0.046, U + 0.046, F, F + 0.06, -0.505, 0.045, metal, 0.005)
    # the hood: a deep splayed frame round the reel window
    ou, ot, ob = U - 0.002, hh + 0.078, -hh - 0.066
    sweep_frame(f"{tag}_hood", O, rr(-ou, ou, ob, ot, 0.018), [(0, -0.05), (0, 0.062), (-0.005, 0.070), (-0.013, 0.073), (-0.022, 0.071), (-0.027, 0.064), (-(ou - hw - 0.030), 0.014), (-(ou - hw - 0.030), -0.004)], metal)
    iu, iv = hw + 0.030, hh + 0.030
    # fill between the splay and the brass window frame, then the frame and its screws
    sweep_frame(f"{tag}_well", O, rr(-iu, iu, -iv - 0.012, iv + 0.024, 0.006), [(0.03, 0.004), (-0.0, 0.004)], DARK)
    fr = rr(-hw - 0.024, hw + 0.024, -hh - 0.024, hh + 0.024, 0.008)
    sweep_frame(f"{tag}_frame", O, fr, [(0.012, 0.0), (0.0, 0.010), (-0.003, 0.012), (-0.017, 0.012), (-0.020, 0.010), (-0.024, 0.001), (-0.024, -0.012)], trim)
    for a in (-1, 0, 1):
        for b in (-1, 1): screw(f"{tag}_scr_{a}_{b}", O, a * (hw + 0.013) if a else 0.0, b * (hh + 0.0135), 0.0118, trim)
    sbox(f"{tag}_cav_t", O, -U, U, hh + 0.02, hh + 0.05, -0.42, -0.012, DARK); sbox(f"{tag}_cav_b", O, -U, U, -hh - 0.05, -hh - 0.02, -0.42, -0.012, DARK)
    drums(tag, O, C, M, live)
    # the reels' lamps: a frosted strip behind the top of the frame
    l = area_light(f"{tag}_reel_lamp", sB(O, 0, hh + 0.010, -0.006), 2 * hw, 2.4, (1.0, 0.86, 0.66)); l.data.shape = "RECTANGLE"; l.data.size_y = 0.012
    M3 = Matrix(((0, 0, -1), (-1, 0, 0), (0, 1, 0))); l.rotation_euler = (M3 @ Matrix.Rotation(math.radians(-72), 3, "X")).to_euler()
    # payline: two small enamel arrows on the frame
    for s in (-1, 1):
        tri = [(s * (hw + 0.018), 0.008), (s * (hw - 0.004), 0.0), (s * (hw + 0.018), -0.008)]
        slab_uv(f"{tag}_arrow_{s}", O, tri if s < 0 else tri[::-1], 0.011, 0.014, FINISH["red"], 0.0008)
    # pay glass
    pb, pt = hh + 0.098, T - 0.028
    shape = rr(-U + 0.030, U - 0.030, pb, pt, 0.010)
    art_panel(f"{tag}_pay", O, shape, 0.004, printed("pay_" + M["id"], f"pay_{M['id']}.png", 0.80, rough=0.16))
    sweep_frame(f"{tag}_payframe", O, shape, [(0.028, -0.02), (0.028, 0.016), (0.022, 0.022), (0.010, 0.022), (0.004, 0.016), (0.0, 0.003)], metal)
    sweep_frame(f"{tag}_payfillet", O, shape, [(0.004, 0.015), (0.001, 0.0165), (-0.003, 0.012), (-0.004, 0.004)], trim)
    # the shelf and apron
    y0 = ob - 0.002
    sl = [(-0.05, y0), (0.066, y0), (0.150, y0 - 0.088), (0.158, y0 - 0.100), (0.158, y0 - 0.215), (0.150, y0 - 0.225), (-0.05, y0 - 0.225)]
    section(f"{tag}_shelf", O, -U - 0.002, U + 0.002, sl, SHELF[M["metal"]], 0.005)
    tilt = -math.atan2(0.084, 0.088) - 0.0
    slope = lambda t: ((0.150 + (0.066 - 0.150) * t, y0 - 0.088 + 0.088 * t), tilt)
    keys = M.get("keys", ["BET 1\nCOIN", "BET\nMAX", "SPIN"])
    n = len(keys); hold = C["reels"] == 5
    for k, s in enumerate(keys):
        uk = (k - (n - 1) / 2) * C["reelSpacing"] if hold else -0.200 + k * 0.105
        push_button(f"{tag}_key_{k}", O, uk, slope, (0.030, 0.021) if hold else (0.037, 0.024), s)
    if not hold:
        # coin head: a polished block with a slot
        (cw, cv), _ = slope(0.5)
        hb = sbox(f"{tag}_coinhead", O, 0.145, 0.245, cv - 0.030, cv + 0.030, cw - 0.030, cw + 0.034, CHROME, 0.010); hb.rotation_euler = (0, -tilt * 0.0, 0)
        turned(f"{tag}_coinring", O, 0.195, cv + 0.004, cw + 0.033, [(0.021, 0), (0.021, 0.004), (0.016, 0.006), (0.012, 0.003)], trim)
        sbox(f"{tag}_coinslot", O, 0.1935, 0.1965, cv - 0.009, cv + 0.017, cw + 0.034, cw + 0.0385, BUTTON_INK)
    # bowl with the last payout still in it
    bu0, bu1, bv0, bv1 = (0.085, 0.245, y0 - 0.205, y0 - 0.122) if not hold else (-0.11, 0.11, y0 - 0.205, y0 - 0.130)
    bo = rr(bu0, bu1, bv0, bv1, 0.018)
    art_panel(f"{tag}_bowl_dark", O, bo, 0.1586, principled("bowl_dark", (0.004, 0.004, 0.004), rough=0.7))
    sweep_frame(f"{tag}_bowl_rim", O, bo, [(0.012, 0.157), (0.010, 0.164), (0.004, 0.167), (-0.002, 0.164), (-0.003, 0.158)], CHROME)
    section(f"{tag}_bowl_lip", O, bu0 + 0.004, bu1 - 0.004, [(0.158, bv0 + 0.002), (0.192, bv0 + 0.010), (0.198, bv0 + 0.026), (0.193, bv0 + 0.027), (0.186, bv0 + 0.014), (0.158, bv0 + 0.008)], CHROME, 0.001)
    coins(f"{tag}_coin", O, (bu0 + bu1) / 2, bv0 + 0.016, 0.173, 34, ((bu1 - bu0) * 0.40, 0.013), clean_metal("coin", (0.70, 0.62, 0.46), 0.26), seed=len(tag))
    # belly: a framed panel in the case's finish
    bel = rr(-U + 0.045, U - 0.045, F + 0.12, y0 - 0.265, 0.012)
    sbox(f"{tag}_bellyboard", O, -U, U, F + 0.05, y0 - 0.22, -0.06, 0.030, case, 0.003)
    sweep_frame(f"{tag}_bellyframe", O, bel, [(0.014, 0.030), (0.010, 0.038), (0.0, 0.038), (-0.004, 0.030)], trim)
    letters(f"{tag}_belly_name", O, M["title"], 0, (F + 0.12 + y0 - 0.265) / 2, 0.030, 0.085, trim, width=2 * U - 0.14, font=M.get("font", "Rockwell.ttc"))
    lever(tag, O, C, live, FINISH_BALL[M.get("knob", "red")])
    # the top: an arched or a square sign with raised letters
    if arched:
        sg = arch(-U - 0.03, U + 0.03, T + 0.012, T + 0.075, 0.235)
        slab_uv(f"{tag}_sign", O, sg, -0.24, -0.015, case, 0.006)
        sweep_frame(f"{tag}_signrim", O, sg, [(0.0, -0.245), (0.016, -0.235), (0.018, -0.02), (0.010, 0.004), (-0.004, 0.008), (-0.016, 0.004), (-0.020, -0.015)], CHROME)
        turned(f"{tag}_finial", O, 0, T + 0.326, -0.12, [(0.026, 0), (0.030, 0.010), (0.016, 0.018), (0.024, 0.040), (0.021, 0.058), (0.004, 0.072)], CHROME, axis="v")
        lv, ls, lw = T + 0.165, 0.105, 2 * U - 0.13
    else:
        sg = rr(-U - 0.03, U + 0.03, T + 0.012, T + 0.215, 0.022)
        slab_uv(f"{tag}_sign", O, sg, -0.24, -0.015, case, 0.006)
        sweep_frame(f"{tag}_signrim", O, sg, [(0.0, -0.245), (0.010, -0.235), (0.011, -0.02), (0.006, 0.0), (-0.006, 0.004), (-0.014, -0.002), (-0.016, -0.015)], metal)
        lv, ls, lw = T + 0.113, 0.105, 2 * U - 0.08
    letters(f"{tag}_name", O, M["title"], 0, lv, -0.014, ls, GILT if M["trim"] != "chrome" else CHROME, depth=0.012, width=lw, font=M.get("font", "Rockwell.ttc"), bevel=0.002)
    sign_lamp(tag, O, U, T + 0.30)


def sign_lamp(tag, O, U, v):
    l = area_light(f"{tag}_signlamp", sB(O, 0, v, 0.22), 2 * U, 2.2, (1.0, 0.82, 0.58)); l.data.shape = "RECTANGLE"; l.data.size_y = 0.05
    aim(l, sB(O, 0, v - 0.20, -0.02)); l.visible_glossy = False


FINISH_BALL = {"red": gloss_paint("ball_red", (0.26, 0.004, 0.006), 0.2), "black": BLACK, "ivory": principled("ball_ivory", (0.66, 0.58, 0.42), rough=0.25, coat=0.7), "gold": GILT}


def scroll(tag, O, u, v, w, s, flip, mat):
    """Cast scrollwork: a volute with a leaf, half round in section."""
    pts = [(math.exp(-0.32 * a) * math.cos(a), math.exp(-0.32 * a) * math.sin(a)) for a in [k * 0.25 for k in range(30)]]
    cu_ = bpy.data.curves.new(f"{tag}_scr", "CURVE"); cu_.dimensions = "3D"; cu_.bevel_depth = 0.0052; cu_.bevel_resolution = 3; cu_.use_fill_caps = True
    sp_ = cu_.splines.new("POLY"); sp_.points.add(len(pts) - 1)
    for i, (x, y) in enumerate(pts):
        sp_.points[i].co = (*sB(O, u + flip * x * s, v + y * s, w), 1); sp_.points[i].radius = 1.0 - 0.5 * i / len(pts)
    o = bpy.data.objects.new(f"{tag}_scr", cu_); cu_.materials.append(mat); scene.collection.objects.link(o)


def antique_cabinet(tag, O, M, live):
    """The 1890s machines: a small cast-iron or oak case with gilt scrollwork and a framed paper award card, on a stand."""
    C = CAB[M["cabinet"]]; hw, hh = C["halfSize"]; F = FF(O); U = C["bodyHalf"]
    case, metal, trim = FINISH[M["case"]], FINISH[M["metal"]], FINISH[M["trim"]]; T, Bt = 0.44, -0.40
    body = arch(-U, U, Bt, T - 0.07, 0.085, r=0.006)
    # case front, cut open for the window: a frame of four pieces and the arched head
    sbox(f"{tag}_f_lo", O, -U, U, Bt, -hh - 0.004, -0.40, -0.004, case, 0.003)
    for s in (-1, 1): sbox(f"{tag}_f_{s}", O, *sorted((s * (hw + 0.004), s * U)), -hh - 0.02, hh + 0.02, -0.40, -0.004, case)
    slab_uv(f"{tag}_f_hi", O, arch(-U, U, hh + 0.004, T - 0.07, 0.085, r=0.001), -0.40, -0.004, case, 0.002)
    sweep_frame(f"{tag}_edge", O, body, [(0.0, -0.40), (0.012, -0.39), (0.013, -0.012), (0.008, 0.002), (-0.002, 0.008), (-0.012, 0.004), (-0.017, -0.004)], metal)
    sweep_frame(f"{tag}_edge2", O, body, [(-0.022, -0.004), (-0.024, 0.0005), (-0.028, 0.0015), (-0.032, 0.0005), (-0.034, -0.004)], trim)
    sweep_frame(f"{tag}_win", O, rr(-hw, hw, -hh, hh, 0.006), [(0.026, -0.004), (0.026, 0.006), (0.020, 0.013), (0.013, 0.010), (0.009, 0.014), (0.003, 0.012), (0.0, 0.002), (0.0, -0.014)], trim)
    sbox(f"{tag}_cavity", O, -U + 0.01, U - 0.01, -hh - 0.05, hh + 0.05, -0.395, -0.36, DARK)
    drums(tag, O, C, M, live)
    l = area_light(f"{tag}_reel_lamp", sB(O, 0, hh + 0.004, -0.004), 2 * hw, 1.6, (1.0, 0.80, 0.55)); l.data.shape = "RECTANGLE"; l.data.size_y = 0.010
    l.rotation_euler = (Matrix(((0, 0, -1), (-1, 0, 0), (0, 1, 0))) @ Matrix.Rotation(math.radians(-70), 3, "X")).to_euler()
    # payline needle and the pierced lunette over the reels with the machine's name
    for s in (-1, 1): slab_uv(f"{tag}_ptr_{s}", O, [(s * (hw + 0.010), 0.006), (s * (hw - 0.012), 0), (s * (hw + 0.010), -0.006)][::1 if s < 0 else -1], 0.011, 0.0135, FINISH["red"], 0.0006)
    # award card in a brass frame, under the reels
    ct, cb = -hh - 0.115 if C["reels"] == 5 else -hh - 0.045, Bt + 0.045
    card = rr(-hw - 0.004, hw + 0.004, cb, ct, 0.004)
    art_panel(f"{tag}_card", O, card, -0.0035 + 0.003, printed("pay_" + M["id"], f"pay_{M['id']}.png", 0.03, rough=0.35))
    sweep_frame(f"{tag}_cardframe", O, card, [(0.013, -0.004), (0.012, 0.005), (0.007, 0.009), (0.002, 0.006), (0.0, 0.0)], trim)
    for a in (-1, 1):
        for b in (cb - 0.007, ct + 0.007): screw(f"{tag}_cs_{a}_{b:.2f}", O, a * (hw + 0.011), b, 0.0075, trim, 0.0042)
    letters(f"{tag}_name", O, M["title"], 0, hh + 0.105, -0.004, 0.075, GILT, depth=0.007, width=2 * U - 0.16, font=M.get("font", "Bodoni 72.ttc"), bevel=0.0012)
    for s in (-1, 1):
        scroll(f"{tag}_a{s}", O, s * (U - 0.085), hh + 0.190, -0.002, 0.040, s, trim); scroll(f"{tag}_b{s}", O, s * (U - 0.155), hh + 0.215, -0.002, 0.030, s, trim)
        scroll(f"{tag}_c{s}", O, s * (U - 0.050), -hh - 0.03 if C["reels"] == 3 else Bt + 0.06, -0.002, 0.024, s, trim)
        turned(f"{tag}_ros_{s}", O, s * (U - 0.038), 0, -0.004, [(0.017, 0), (0.017, 0.004), (0.012, 0.008), (0.012, 0.005), (0.007, 0.005), (0.006, 0.011), (0.002, 0.013)], trim)
    turned(f"{tag}_medal", O, 0, hh + 0.215, -0.004, [(0.034, 0), (0.034, 0.006), (0.029, 0.010), (0.026, 0.006), (0.014, 0.007), (0.010, 0.013), (0.002, 0.015)], trim)
    if C["reels"] == 5:         # one brass hold key under each drum
        for k in range(5):
            u = (k - 2) * C["reelSpacing"]
            turned(f"{tag}_hold_{k}", O, u, -hh - 0.057, -0.004, [(0.021, 0), (0.021, 0.006), (0.016, 0.009), (0.0155, 0.022), (0.013, 0.026), (0.003, 0.027)], trim)
            letters(f"{tag}_holdt_{k}", O, "Hold", u, -hh - 0.0955, -0.004, 0.0165, FINISH_BALL["ivory"], depth=0.0016, font="Copperplate.ttc", bevel=0.0003)   # ivory enamel: brass on walnut was unreadable
        for k in range(1, 5):   # and a dark strip between the drums
            u = (k - 2.5) * C["reelSpacing"]; sbox(f"{tag}_gap_{k}", O, u - 0.0052, u + 0.0052, -hh - 0.004, hh + 0.004, -0.030, -0.0190, DARK)
    # coin slot, cup and feet
    turned(f"{tag}_coin", O, U - 0.045, T - 0.115, -0.004, [(0.020, 0), (0.020, 0.005), (0.014, 0.008), (0.010, 0.006)], trim); sbox(f"{tag}_coins", O, U - 0.0465, U - 0.0435, T - 0.125, T - 0.105, 0.002, 0.0055, BUTTON_INK)
    section(f"{tag}_cup", O, -0.075, 0.075, [(-0.01, Bt - 0.004), (0.060, Bt + 0.004), (0.070, Bt + 0.026), (0.064, Bt + 0.027), (0.054, Bt + 0.012), (-0.01, Bt + 0.006)], metal if metal is not IRON else trim, 0.002)
    coins(f"{tag}_nickel", O, 0, Bt + 0.012, 0.030, 9, (0.050, 0.016), clean_metal("coin", (0.70, 0.62, 0.46), 0.26), seed=5)
    # a turned oak stand
    sbox(f"{tag}_std_top", O, -U - 0.055, U + 0.055, Bt - 0.045, Bt - 0.012, -0.44, 0.075, WALNUT if M["case"] != "oak" else OAK, 0.010)
    for a in (-1, 1):
        for w in (-0.38, 0.02):
            H = -(F - Bt) - 0.045
            turned(f"{tag}_leg_{a}_{w}", O, a * U * 0.92, F, w, [(0.020, 0), (0.026, 0.02), (0.018, 0.05), (0.024, 0.12), (0.030, H * 0.55), (0.024, H * 0.75), (0.034, H * 0.80), (0.024, H * 0.84), (0.032, H * 0.88), (0.032, H)], WALNUT if M["case"] != "oak" else OAK, axis="v", seg=24)
    lever(tag, O, C, live, FINISH_BALL[M.get("knob", "ivory")])


# ---------------------------------------------------------------- video machines
def video_cabinet(tag, O, M, live):
    """A modern upright: a wide screen in one continuous metal frame, a lit sign with cast letters, a sloping deck of real keys."""
    C = CAB[M["cabinet"]]; hw, hh = C["halfSize"]; F = FF(O); U = C["bodyHalf"]
    case, metal, trim = FINISH[M["case"]], FRAME[M["metal"]], FRAME[M["trim"]]
    T = hh + 0.285
    # carcass with a rounded front edge
    slab_uv(f"{tag}_carcass", O, rr(-U, U, F + 0.05, T, 0.030), -0.50, -0.012, case, 0.010)
    sbox(f"{tag}_plinth", O, -U + 0.012, U - 0.012, F, F + 0.055, -0.49, -0.03, metal, 0.004)
    # one frame runs round screen and sign
    big = rr(-U + 0.014, U - 0.014, -hh - 0.040, T - 0.014, 0.034)
    sweep_frame(f"{tag}_bigframe", O, big, [(0.010, -0.014), (0.010, 0.012), (0.004, 0.020), (-0.004, 0.022), (-0.012, 0.018), (-0.016, 0.006), (-0.017, -0.012)], metal)
    slab_uv(f"{tag}_glassback", O, rr(-U + 0.02, U - 0.02, -hh - 0.035, T - 0.02, 0.030), -0.03, -0.006, BLACK)
    scr = rr(-hw, hw, -hh, hh, 0.004, 3)
    art_panel(f"{tag}_screen", O, [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)], 0.0004, printed("screen_" + M["id"], f"screen_{M['id']}.png", 0.75, rough=0.05))
    sweep_frame(f"{tag}_scrlip", O, scr, [(0.007, -0.006), (0.006, 0.003), (0.002, 0.004), (0.0, 0.001)], trim)
    sbox(f"{tag}_bar", O, -U + 0.026, U - 0.026, hh + 0.016, hh + 0.024, -0.006, 0.010, metal, 0.003)
    # the sign: printed back-lit glass, cast letters standing on it
    sv0, sv1 = hh + 0.032, T - 0.034; sgn = rr(-U + 0.034, U - 0.034, sv0, sv1, 0.018)
    art_panel(f"{tag}_sign", O, sgn, 0.0, printed("sign_" + M["id"], f"sign_{M['id']}.png", 0.62, rough=0.16))
    letters(f"{tag}_name", O, M["title"], 0, (sv0 + sv1) / 2, 0.006, 0.120, LETTER[M.get("lettering", "gilt")], depth=0.014, width=(2 * U - 0.07) * M.get("nameWidth", 0.54), font=M.get("font", "Rockwell.ttc"), bevel=0.0026)
    sign_lamp(tag, O, U, T + 0.06)
    # deck
    y0 = -hh - 0.052
    section(f"{tag}_deck", O, -U - 0.006, U + 0.006, [(-0.05, y0), (0.012, y0), (0.150, y0 - 0.062), (0.176, y0 - 0.076), (0.182, y0 - 0.092), (0.176, y0 - 0.112), (0.06, y0 - 0.150), (-0.05, y0 - 0.150)], BLACK if M["case"] != "black" else FINISH["charcoal"], 0.006)
    section(f"{tag}_decklip", O, -U - 0.008, U + 0.008, [(0.160, y0 - 0.070), (0.182, y0 - 0.078), (0.189, y0 - 0.092), (0.182, y0 - 0.108), (0.174, y0 - 0.108), (0.176, y0 - 0.092)], metal, 0.002)
    ang = math.atan2(0.062, 0.138); tilt = -(math.pi / 2 - ang)
    slope = lambda t: ((0.150 + (0.012 - 0.150) * t, y0 - 0.062 + 0.062 * t), tilt)
    keys = M["keys"]; big_key = M.get("bigKey", "SPIN"); n = len(keys); step = 0.092 if n <= 5 else 0.080
    for k, s in enumerate(keys): push_button(f"{tag}_key_{k}", O, -U + 0.075 + k * step, slope, (0.035, 0.022), s)
    push_button(f"{tag}_go", O, U - 0.095, slope, (0.058, 0.030), big_key, cap=principled("key_" + M["keyColor"], KEYS[M["keyColor"]], rough=0.25, coat=0.7, emission=KEYS[M["keyColor"]], strength=0.25), ink=principled("key_ink_light", (0.85, 0.80, 0.70), rough=0.4))
    # below: note acceptor, ticket slot, speaker mesh, belly panel with the name
    by = y0 - 0.21
    turned(f"{tag}_lock", O, U - 0.06, by, -0.012, [(0.012, 0), (0.012, 0.006), (0.009, 0.008), (0.002, 0.008)], CHROME)
    na = rr(-0.075, 0.075, by - 0.03, by + 0.03, 0.008); slab_uv(f"{tag}_note", O, na, -0.012, 0.006, BLACK, 0.003); sbox(f"{tag}_noteslot", O, -0.050, 0.050, by - 0.003, by + 0.003, 0.005, 0.0075, STEEL, 0.001)
    bel = rr(-U + 0.05, U - 0.05, F + 0.12, by - 0.06, 0.02); sweep_frame(f"{tag}_bellyframe", O, bel, [(0.010, -0.012), (0.008, -0.004), (0.0, -0.004), (-0.004, -0.012)], metal)


KEYS = {"red": (0.38, 0.012, 0.010), "green": (0.012, 0.16, 0.06), "blue": (0.012, 0.045, 0.22), "amber": (0.50, 0.17, 0.015), "teal": (0.008, 0.13, 0.14)}
BUILD = {"stepper": reel_cabinet, "antique": antique_cabinet, "drumpoker": antique_cabinet, "upright": video_cabinet}


def build_machine(tag, M, x, z, live=False):
    C = CAB[M["cabinet"]]; O = (x, C["height"], z)
    BUILD[M["cabinet"]](tag, O, M, live)
    return O


def stage(live_id):
    """The machine being played, its neighbours, and the light over them."""
    ids = [m["id"] for m in MJ["machines"]]; i = ids.index(live_id); x, z = STAGE["x"], STAGE["z"]
    O = build_machine("live", MBYID[live_id], x, z, live=True)
    for s in (-1, 1):
        nb = MBYID[ids[(i + s) % len(ids)]]
        On = build_machine(f"nb{s}", nb, x, z + s * STAGE["pitch"])
        # the side it turns to the camera is satin: polished, it mirrored a table lamp as a flat white disc
        for o in [o for o in scene.objects if o.name.startswith((f"nb{s}_carcass", f"nb{s}_side"))]:
            for sl in o.material_slots:
                m = sl.material.copy(); q = m.node_tree.nodes.get("Principled BSDF")
                if q:
                    for inp, v in (("Roughness", 0.5), ("Coat Weight", 0.0)):
                        for l in list(q.inputs[inp].links): m.node_tree.links.remove(l)
                        q.inputs[inp].default_value = v
                    sl.link = "OBJECT"; sl.material = m
        seat_facing(SLOT_STOOL, sB(On, 0.0, FF(On), 0.62), sB(On, 0.0, FF(On), 0.0), f"nb{s}_stool")
    # ceiling cans: a broad soft one in front of the machine and one each side, warm; no point sources, so no hot spots
    for (u, w, e) in [(0.0, 2.0, 46), (-1.25, 1.7, 32), (1.25, 1.7, 32)]:
        l = area_light(f"stage_{u}", sB(O, u, 1.85, w), 1.5, e, (1.0, 0.80, 0.56)); aim(l, sB(O, u * 0.85, -0.05, 0.0))
        l.data.shape = "RECTANGLE"; l.data.size, l.data.size_y = 1.5, 0.5      # long and low, so no round disc shows in a polished side
