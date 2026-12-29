# Slot symbols, theme "deepwater": sea exploration round 1900. Brass, copper, teak, rope, verdigris.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pharaoh import *      # the kit
from studio import *       # after it, for the real @symbol
from studio import _finish

FACE = (math.pi / 2, 0, 0)        # turns a lathe's axis towards the camera


def BR(): return surf("ships_brass", (0.92, 0.65, 0.28), 0.25, 1.0, grime=(0.16, 0.15, 0.08), ao=0.06, rough_var=0.09, mottle=[((0.66, 0.42, 0.17), 4, 0.55, 0.8)], bumps=[("noise", 6, 0.006)])
def COPPER(): return surf("copper", (0.80, 0.34, 0.17), 0.30, 1.0, grime=(0.09, 0.24, 0.19), ao=0.07, ao_range=(0.25, 0.80), rough_var=0.09, mottle=[((0.50, 0.17, 0.08), 2.6, 0.48, 0.75)], bumps=[("noise", 4, 0.02), ("cells", 7, 0.008)])
def TEAK(name="teak", c=(0.135, 0.042, 0.013), light=(0.27, 0.098, 0.032)):
    return surf(name, c, 0.32, coat=0.55, coat_rough=0.12, grime=(0.035, 0.012, 0.004), ao=0.04, mottle=[(light, 9, 0.40, 0.64, "grain"), ((0.06, 0.02, 0.007), 26, 0.58, 0.74, "grain")], bumps=[("grain", 24, 0.008)])
def MANILA(): return surf("manila", (0.52, 0.35, 0.17), 0.85, grime=(0.14, 0.075, 0.025), ao=0.05, mottle=[((0.68, 0.51, 0.30), 9, 0.4, 0.7)], bumps=[("noise", 60, 0.012)], sheen=0.3)


@symbol("wild", 0.96)
def pearl():
    ribs, TH = 15, math.radians(79)
    def valve(inner_only=False):
        nu, nv = 360, 90; bm = bmesh.new(); rows = []; tones = []
        for j in range(nv + 1):
            v = j / nv; row = []
            for i in range(nu + 1):
                u = -1 + 2 * i / nu; th = u * TH; w = math.cos(u * ribs * math.pi); L = 1.78 * math.cos(th * 0.93) ** 0.62 * (1 + 0.020 * w); r = v * L
                bowl = 0.40 * math.sin(math.pi * min(v, 1) ** 0.75 * 0.93) * math.cos(u * math.pi / 2) ** 0.5; rib = 0.040 * v ** 0.8 * w * (1 - abs(u) ** 6)
                step = 0.012 * math.sin(v * 58 + 1.2 * math.sin(u * 5)) * smoothstep(0.5, 1.0, v)
                row.append(bm.verts.new((r * math.sin(th) * 1.10, bowl + rib + step, r * math.cos(th)))); tones.append((u, v, w))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for i in range(nu): bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
        me = bpy.data.meshes.new("valve"); bm.to_mesh(me); bm.free(); o = add(me, None, 180)
        cream, coral, deep, white = (0.74, 0.50, 0.33), (0.50, 0.115, 0.050), (0.26, 0.036, 0.020), (0.82, 0.68, 0.52); cols = []
        for u, v, w in tones:
            n = noise.noise(Vector((u * 3, v * 7, 2))); band = smoothstep(-0.2, 0.7, math.sin(v * 24 + n * 3)); c = mixc(white, cream, smoothstep(0.1, 0.45, v))
            c = mixc(c, coral, smoothstep(0.40, 0.85, v) * (0.45 + 0.55 * band)); c = mixc(c, deep, smoothstep(0.80, 1.0, v) * (0.35 + 0.40 * band)); cols += [*mixc(c, white, 0.30 * max(0, w) * smoothstep(0.3, 0.9, v)), 1.0]
        o.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT").data.foreach_set("color", cols)
        o.data.materials.append(surf("scallop", rough=0.30, paint=True, coat=0.3, coat_rough=0.2, sss=0.08, sss_radius=(1, 0.5, 0.3), grime=(0.20, 0.065, 0.035), ao=0.06, ao_range=(0.15, 0.75), bumps=[("noise", 30, 0.006)]))
        s = o.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.055; s.offset = 1.0; return o
    def ears(o):
        m = o.data.materials[0]; out = []
        for s in (1, -1):
            e = pillow([(0.0, -0.06), (0.62 * s, -0.10), (0.56 * s, 0.10), (0.60 * s, 0.30), (0.36 * s, 0.36), (0.0, 0.30)], 0.03, 0.05, m, 0.04, step=0.04, skirt=0.05); paint(e, lambda p, n: mixc((0.74, 0.50, 0.33), (0.46, 0.12, 0.06), 0.5 + 0.5 * math.sin(p.z * 60))); out.append(e)
        return out
    back = valve(); g = group([back, *ears(back)]); g.location = (0, 0.25, -0.42); g.rotation_euler = (math.radians(-24), 0, 0)
    front = valve(); g = group([front, *ears(front)]); g.location = (0, 0.12, -0.50); g.rotation_euler = (math.radians(122), 0, 0); g.scale = (1, 1, 1)
    m = surf("pearl", (0.8, 0.7, 0.6), 0.30, coat=0.7, coat_rough=0.10, sss=0.25, sss_radius=(1, 0.75, 0.6), sss_scale=0.2); N, Lk = m.node_tree.nodes, m.node_tree.links     # the orient: cream, then rose, then a cool rim
    lw = N.new("ShaderNodeLayerWeight"); lw.inputs["Blend"].default_value = 0.5; r = N.new("ShaderNodeValToRGB"); e = r.color_ramp.elements
    e[0].position, e[0].color = 0.02, (0.80, 0.70, 0.55, 1); e[1].position, e[1].color = 0.95, (0.20, 0.27, 0.32, 1)
    for at_, c in ((0.25, (0.76, 0.58, 0.50)), (0.45, (0.66, 0.44, 0.44)), (0.62, (0.48, 0.47, 0.42)), (0.78, (0.34, 0.42, 0.42))): e.new(at_).color = (*c, 1)
    Lk.new(lw.outputs["Facing"], r.inputs["Fac"]); Lk.new(r.outputs["Color"], N["Principled BSDF"].inputs["Base Color"]); pr = N["Principled BSDF"]
    pr.inputs["Thin Film Thickness"].default_value = 420; pr.inputs["Thin Film IOR"].default_value = 1.6; pr.inputs["Sheen Weight"].default_value = 0.15
    ball(0.56, (0, -0.62, -0.22), material=m, seg=128)


@symbol("scatter", 0.95)
def ships_wheel():
    teak, br = TEAK(), BR(); parts = []; n = 8
    def ring(r0, r1, d, m, y=0.0, bev=0.03): return lathe([(r0, -d + bev), (r0 + bev, -d), (r1 - bev, -d), (r1, -d + bev), (r1, d - bev), (r1 - bev, d), (r0 + bev, d), (r0, d - bev), (r0, -d + bev)], m, 256, (0, y, 0), FACE)
    section = []                                             # a rounded bar, with extra loops so the flats stay flat
    for cr, cy, t in ((0.965, -0.085, 0), (0.965, 0.085, 1), (0.775, 0.085, 2), (0.775, -0.085, 3)):
        arc = [(cr + 0.035 * math.cos(b), cy + 0.035 * math.sin(b)) for b in (math.pi / 2 * (t - 1 + j / 5) for j in range(6))]
        section += arc
    dense = []
    for p, q in zip(section, section[1:] + section[:1]):
        dense.append(p); g = math.hypot(q[0] - p[0], q[1] - p[1])
        if g > 0.05: dense += [(p[0] + (q[0] - p[0]) * f / g, p[1] + (q[1] - p[1]) * f / g) for f in (0.008, g - 0.008)]
    section = dense
    for i in range(n):                                       # the rim is built of eight felloes, grain running along each
        a0, a1 = 2 * math.pi * (i + 0.5) / n + 0.005, 2 * math.pi * (i + 1.5) / n - 0.005; bm = bmesh.new(); rows = []
        for j in range(33):
            a = a0 + (a1 - a0) * j / 32; rows.append([bm.verts.new((r * math.sin(a), y, r * math.cos(a))) for r, y in section])
        for u, v in zip(rows, rows[1:]):
            for j in range(len(section)): bm.faces.new((u[j], u[(j + 1) % len(section)], v[(j + 1) % len(section)], v[j]))
        bm.faces.new(rows[0]); bm.faces.new(rows[-1][::-1]); q = Matrix.Rotation((a0 + a1) / 2, 4, "Y") @ Matrix.Rotation(math.pi / 2, 4, "Y")       # local z along the grain
        o = _finish(bm, teak, 50); o.data.transform(q.inverted()); o.matrix_world = q; parts.append(o)
    parts += [ring(0.845, 0.895, 0.128, br, 0, 0.012), ring(0.985, 1.045, 0.055, br, 0, 0.018), ring(0.70, 0.745, 0.07, br, 0, 0.018)]
    prof = [(0.055, 0.20), (0.062, 0.30), (0.092, 0.36), (0.066, 0.40), (0.052, 0.44), (0.074, 0.52), (0.082, 0.58), (0.060, 0.65), (0.066, 0.70), (0.066, 1.02), (0.058, 1.05), (0.052, 1.075), (0.078, 1.10), (0.056, 1.125),
            (0.062, 1.17), (0.092, 1.27), (0.098, 1.35), (0.080, 1.44), (0.060, 1.49), (0.066, 1.525), (0.05, 1.565), (0.0, 1.575)]
    prof = [tuple(p) for p in smooth(prof, 5)]; prof = [(max(r, 0), z) for r, z in prof]
    for i in range(n):
        a = 2 * math.pi * i / n; parts.append(lathe(prof, teak, 48, (0, 0, 0), (0, a, 0), 60)); d = Vector((math.sin(a), 0, math.cos(a)))
        parts.append(torus(0.066, 0.018, d * 1.06, (0, a, 0), br, 40, 12)); parts.append(lathe([(0, 0.150), (0.035, 0.147), (0.052, 0.130), (0.052, 0.11)], br, 32, d * 0.94 + Vector((0, 0, 0)), FACE))
        if i == 0: parts += [torus(0.060, 0.022, d * z, (0, 0, 0), br, 40, 12) for z in (1.14, 1.50)]
    parts.append(lathe([(0.0, 0.29), (0.05, 0.285), (0.09, 0.25), (0.10, 0.225), (0.15, 0.215), (0.19, 0.19), (0.205, 0.165), (0.26, 0.16), (0.30, 0.135), (0.31, 0.10), (0.31, -0.12), (0, -0.12)], br, 128, rot=FACE))
    parts += copies(ball(0.026, material=br, seg=20), [(0.262 * math.sin(a), -0.158, 0.262 * math.cos(a)) for a in (2 * math.pi * (i + 0.5) / n for i in range(n))])
    turned(parts, 10, 0, -24)


def _window(r, place, br, glass, bars=3, wing=True):
    """A round port with a heavy brass ring, bolts and a grille, built facing -y at the origin."""
    p = [lathe([(r - 0.01, 0.02), (r, 0.10), (r + 0.02, 0.125), (r + 0.06, 0.13), (r + 0.09, 0.11), (r + 0.095, 0.05), (r + 0.13, 0.04), (r + 0.14, 0.02), (r + 0.14, -0.14)], br, 96, rot=FACE),
         lathe([(0, 0.05), (r * 0.6, 0.043), (r, 0.03)], glass, 64, rot=FACE), lathe([(0, -0.02), (r, -0.02)], surf("inside", (0.012, 0.016, 0.018), 0.6), 48, rot=FACE)]
    for i in range(bars):
        q = -1 + 2 * (i + 1) / (bars + 1); h = math.sqrt(1 - q * q) * r
        for pts in ([(q * r, -0.10, -h), (q * r, -0.155, 0), (q * r, -0.10, h)], [(-h, -0.10, q * r), (0, -0.165, q * r), (h, -0.10, q * r)]): p.append(sweep(smooth(pts, 8), [0.021, 0.021], br, 16))
    if wing: p += [cylinder(0.035, 0.12, (r + 0.13, -0.05, 0), FACE, br, bevel=0.01), ball(0.05, (r + 0.13, -0.12, 0.06), (0.5, 0.7, 1.2), br, 24), ball(0.05, (r + 0.13, -0.12, -0.06), (0.5, 0.7, 1.2), br, 24)]
    g = group(p); g.matrix_world = place; return g


@symbol("high1", 0.96)
def diving_helmet():
    br, cu = BR(), COPPER(); glass = surf("port_glass", (0.02, 0.055, 0.060), 0.04, coat=1.0); top = []
    top.append(ball(0.86, (0, 0, 0.42), (1.0, 1.02, 1.0), cu, 128))
    top.append(lathe([(0.60, -0.36), (0.74, -0.35), (0.76, -0.31), (0.74, -0.27), (0.70, -0.25), (0.69, -0.20), (0.73, -0.18), (0.74, -0.13), (0.70, -0.10), (0.66, -0.08)], br, 160))
    # the corselet: shoulders in copper with a bolted brass rim
    cs = lathe([(0.66, -0.30), (0.74, -0.33), (0.90, -0.42), (1.08, -0.58), (1.20, -0.80), (1.24, -1.02), (1.22, -1.05)], cu, 256); bend(cs, lambda p: Vector((p.x * 1.06, p.y * (0.80 + 0.20 * smoothstep(-0.9, -0.3, p.z)), p.z - 0.10 * smoothstep(0.7, 1.25, math.hypot(p.x, p.y)) * (p.y / 1.2) ** 2))); so = cs.modifiers.new("t", "SOLIDIFY"); so.thickness = 0.04; top.append(cs)
    rim = [(1.255 * 1.06 * math.cos(a), 1.255 * 0.80 * math.sin(a), -1.0 - 0.10 * math.sin(a) ** 2) for a in (2 * math.pi * i / 160 for i in range(161))]; top.append(sweep(rim, [0.068, 0.068], br, 20, False))
    for i in range(14):
        a = 2 * math.pi * (i + 0.5) / 14; c = Vector((1.255 * 1.06 * math.cos(a), 1.255 * 0.80 * math.sin(a), -1.0 - 0.10 * math.sin(a) ** 2)); d = Vector((math.cos(a), math.sin(a), 0.25)).normalized(); q = d.to_track_quat("Z", "Y").to_euler()
        top.append(lathe([(0, 0.15), (0.03, 0.145), (0.035, 0.10), (0.072, 0.095), (0.078, 0.05), (0.078, 0.0)], br, 32, c, q))
    T = Matrix.Translation; R = Matrix.Rotation; c = Vector((0, 0, 0.42))
    top.append(_window(0.33, T(c + Vector((0, -0.84, -0.02))), br, glass, 3))
    for s in (1, -1): top.append(_window(0.25, T(c) @ R(math.radians(78 * s), 4, "Z") @ T((0, -0.82, 0.05)), br, glass, 3, False))
    top.append(_window(0.21, T(c) @ R(math.radians(-56), 4, "X") @ T((0, -0.84, 0)), br, glass, 2, False))
    # air elbow behind, spit-cock at the cheek
    top.append(sweep(smooth([(0.40, 0.55, 0.85), (0.55, 0.75, 1.02), (0.72, 0.85, 1.00), (0.86, 0.86, 0.80)], 8), [0.10, 0.10], br, 32)); top.append(torus(0.10, 0.035, (0.86, 0.86, 0.80), (0.2, 0.5, 0), br, 48, 12))
    ck = Vector((-0.56, -0.62, 0.10)); top += [ball(0.075, ck, material=br, seg=32), sweep([ck, ck + Vector((-0.10, -0.13, -0.05))], [0.04, 0.035], br, 20), sweep([ck + Vector((-0.10, -0.13, -0.13)), ck + Vector((-0.10, -0.13, 0.05))], [0.025, 0.025], br, 16)]
    turned(top, 8, 0, 24)


@symbol("high2", 0.96)
def compass():
    br, teak = BR(), TEAK(); parts = []; W, H = 1.25, 0.62        # built lying flat, face up (z), then tipped towards the camera
    for s in (1, -1):
        for along in (0, 1):
            o = cube((0.17, 0.62, 2 * W if along else 2 * W - 0.34), material=teak, bevel=0.03)
            if along: o.matrix_world = Matrix.Translation((0, s * (W - 0.085), -H / 2)) @ Matrix(((0, 0, 1, 0), (0, 1, 0, 0), (-1, 0, 0, 0), (0, 0, 0, 1))) @ Matrix(((0, 1, 0, 0), (-1, 0, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)))
            else: o.matrix_world = Matrix.Translation((s * (W - 0.085), 0, -H / 2)) @ Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
            parts.append(o)
    parts.append(cube((2 * W - 0.2, 2 * W - 0.2, 0.05), (0, 0, -H + 0.05), material=surf("box_felt", (0.018, 0.045, 0.040), 0.95, sheen=0.5)))
    for sx in (1, -1):
        for sy in (1, -1):
            cor = [(0, 0), (0.46, 0), (0.46, 0.10), (0.30, 0.175), (0.175, 0.30), (0.10, 0.46), (0, 0.46)]; q = plate([(sx * (W + 0.012 - x), sy * (W + 0.012 - z)) for x, z in (cor if sx * sy > 0 else cor[::-1])], 0.03, br, 0.010); q.rotation_euler = (0, 0, 0); q.location = (0, 0, 0.012); parts.append(q)
            for a, b in ((sx, 0), (0, sy)): parts.append(cube((0.03 if a else 0.46, 0.03 if b else 0.46, 0.60), (sx * (W + 0.008) if a else sx * (W - 0.215), sy * (W + 0.008) if b else sy * (W - 0.215), -H / 2 + 0.005), material=br, bevel=0.01))
            for x, y in ((0.10, 0.10), (0.37, 0.055), (0.055, 0.37)): parts.append(ball(0.030, (sx * (W - x), sy * (W - y), 0.028), (1, 1, 0.55), br, 20))
    # gimbal and bowl
    parts.append(lathe([(1.005, -0.06), (1.005, 0.05), (1.02, 0.065), (1.05, 0.065), (1.065, 0.05), (1.065, -0.06)], br, 200))
    for s in (1, -1): parts += [cylinder(0.035, 0.12, (s * 1.08, 0, 0.0), (0, math.pi / 2, 0), br), cylinder(0.035, 0.12, (0, s * 0.985, 0.0), (math.pi / 2, 0, 0), br)]
    parts.append(lathe([(0.60, -0.42), (0.90, -0.20), (0.955, -0.04), (0.965, 0.07), (0.95, 0.105), (0.915, 0.115), (0.885, 0.095), (0.875, 0.05), (0.87, 0.0)], br, 200))
    ivory = surf("compass_card", (0.86, 0.79, 0.63), 0.45, coat=0.15, mottle=[((0.72, 0.60, 0.40), 2, 0.5, 0.85)]); ink = surf("compass_ink", (0.012, 0.022, 0.050), 0.55); ochre = surf("compass_ochre", (0.50, 0.27, 0.075), 0.55); red = surf("compass_red", (0.36, 0.020, 0.010), 0.55)
    parts.append(lathe([(0, 0.012), (0.88, 0.012)], ivory, 160)); flat = []
    def tri(pts, m, h=0.03, z=0.014): bm = bmesh.new(); a, b, c = [bm.verts.new((x, y, z)) for x, y in pts]; t = [bm.verts.new((pts[0][0], pts[0][1], z + h)), bm.verts.new((pts[1][0], pts[1][1], z + 0.002)), bm.verts.new((pts[2][0], pts[2][1], z + 0.002))]; bm.faces.new(t); bm.faces.new((a, b, t[1], t[0])); bm.faces.new((b, c, t[2], t[1])); bm.faces.new((c, a, t[0], t[2])); return _finish(bm, m, None)
    def P(r, deg): a = math.radians(deg); return (r * math.sin(a), r * math.cos(a))
    for k, (R1, R0, off, da, dk, li, h) in enumerate([(0.50, 0.17, 22.5, 11.25, ochre, ink, 0.02), (0.62, 0.22, 45, 22.5, ink, ochre, 0.045), (0.725, 0.19, 0, 45, red, ink, 0.075)]):
        m = 4 if k else 8; st = 90 if k else 45
        for i in range(m):
            a = off + st * i
            for s, mt in ((-1, li), (1, dk)): flat.append(tri([(0, 0), P(R1, a), P(R0, a + s * da)], mt, h, 0.014 + 0.006 * k))
    for r, w in ((0.735, 0.006), (0.80, 0.004), (0.852, 0.006)): flat.append(torus(r, w, (0, 0, 0.014), (0, 0, 0), ink, 160, 8))
    for i in range(72): a = 5 * i; r0 = 0.80 if i % 2 else 0.765 if i % 6 else 0.74; o = cube((0.013 if i % 6 == 0 else 0.007, 0.85 - r0, 0.004), (*P((0.85 + r0) / 2, a), 0.015), (0, 0, -math.radians(a)), ink, 0); flat.append(o)
    # the needle's cap
    flat.append(lathe([(0.0, 0.16), (0.03, 0.155), (0.06, 0.13), (0.075, 0.10), (0.11, 0.09), (0.12, 0.07), (0.12, 0.03)], br, 64)); card = group(flat, rot=(0, 0, math.radians(18))); parts.append(card)
    group([group(parts, rot=(0, 0, math.radians(14)))], rot=(math.radians(56), 0, 0))


@symbol("high3", 0.96)
def anchor():
    iron = surf("anchor_iron", (0.20, 0.205, 0.21), 0.44, 0.85, grime=(0.09, 0.040, 0.016), ao=0.09, edge=(0.52, 0.51, 0.49), edge_size=0.03, mottle=[((0.24, 0.10, 0.04), 4, 0.54, 0.74), ((0.10, 0.20, 0.17), 5, 0.66, 0.8)], rough_var=0.1, bumps=[("noise", 5, 0.012), ("noise", 40, 0.004)])
    br, teak, line = BR(), TEAK("stock", (0.17, 0.06, 0.02), (0.31, 0.13, 0.045)), MANILA(); parts = []
    sh = lathe([(0.10, 1.08), (0.115, 1.02), (0.12, 0.6), (0.15, -0.3), (0.19, -1.05), (0.0, -1.06)], iron, 8, rot=(0, 0, math.pi / 8), smooth=20); soften(sh, 0.02); parts += [sh, ball(0.15, (0, 0, 1.06), (1, 0.85, 1), iron)]
    parts.append(torus(0.22, 0.050, (0, 0, 1.27), (math.pi / 2, 0, 0.35), iron, 96, 20))
    arc = smooth([(-1.12, 0, -0.36), (-0.92, 0, -0.74), (-0.52, 0, -1.04), (0, 0, -1.18), (0.52, 0, -1.04), (0.92, 0, -0.74), (1.12, 0, -0.36)], 14); arm = sweep(arc, [0.05, 0.11, 0.15, 0.20, 0.15, 0.11, 0.05], iron, 8, flat=0.85); arm.data.set_sharp_from_angle(angle=math.radians(20)); soften(arm, 0.02); parts.append(arm)
    parts.append(lathe([(0, -0.13), (0.10, -0.12), (0.18, -0.05), (0.21, 0.06), (0.19, 0.16), (0, 0.2)], iron, 48, (0, 0, -1.16)))
    for s in (1, -1):
        out = smooth([(0, 0.50), (0.13, 0.26), (0.25, -0.02), (0.22, -0.20), (0.0, -0.13), (-0.22, -0.20), (-0.25, -0.02), (-0.13, 0.26)], 8, True)
        fl = pillow(out, 0.05, 0.07, iron, 0, step=0.02, skirt=0.07, shape=lambda x, z, d: 0.045 * math.sqrt(1 - (1 - min(d / 0.06, 1)) ** 2) + 0.085 * math.exp(-(x / 0.05) ** 2) * smoothstep(0, 0.1, d)); g = group([fl]); g.location = (0.99 * s, -0.04, -0.56); g.rotation_euler = (math.radians(-10), math.radians(30 * s), math.radians(30 * s)); parts.append(g)
    stock = lathe([(0, -0.98), (0.085, -0.97), (0.10, -0.94), (0.115, -0.6), (0.135, -0.1), (0.135, 0.1), (0.115, 0.6), (0.10, 0.94), (0.085, 0.97), (0, 0.98)], teak, 48, (0, -0.02, 0.74), (0, math.pi / 2, 0)); parts.append(stock)
    for x, r in ((-0.86, 0.112), (-0.52, 0.128), (-0.17, 0.144), (0.17, 0.144), (0.52, 0.128), (0.86, 0.112)): parts.append(lathe([(r - 0.03, -0.05), (r - 0.003, -0.05), (r + 0.004, -0.04), (r + 0.004, 0.04), (r - 0.003, 0.05), (r - 0.03, 0.05)], br, 64, (x, -0.02, 0.74), (0, math.pi / 2, 0)))
    # the cable: made fast at the ring, wound down the shank, over one arm and away
    pts = [(-0.02, 0.20, 0.86), (0.06, 0.24, 1.08), (0.20, 0.16, 1.22), (0.22, 0.0, 1.36), (0.16, -0.16, 1.44), (0.02, -0.14, 1.36), (-0.06, -0.10, 1.18), (-0.22, -0.20, 1.02), (-0.36, -0.16, 0.76), (-0.32, -0.10, 0.52)]
    for i in range(33):
        a = math.pi + 2 * math.pi * i / 10; zz = 0.44 - 0.98 * i / 32; r = 0.27 + 0.05 * math.sin(i * 0.9); pts.append((r * math.cos(a), 0.27 * math.sin(a), zz))
    pts += [(0.42, -0.24, -0.62), (0.62, -0.30, -0.80), (0.72, -0.20, -1.02), (0.70, 0.12, -1.10), (0.60, 0.26, -0.92), (0.50, 0.10, -0.70), (0.62, -0.20, -0.62), (0.84, -0.32, -0.74), (0.98, -0.30, -1.00), (0.92, -0.28, -1.28)]
    path = smooth(pts, 8); parts += rope(path, 0.078, 0.50, line); e = path[-1]; d = (path[-1] - path[-3]).normalized(); parts.append(rope([e - d * 0.10 + Vector((0.075 * math.cos(t), 0.075 * math.sin(t), 0)) + d * 0.02 * t / 6.28 for t in (6.28 * i / 16 for i in range(65))], 0.016, 0.1, line)[0])
    turned(parts, 4, 0, -14)


@symbol("high4", 0.97)
def telescope():
    br = BR(); hide = surf("hide", (0.105, 0.036, 0.014), 0.42, coat=0.15, coat_rough=0.3, mottle=[((0.19, 0.075, 0.030), 4, 0.42, 0.72)], bumps=[("cells", 26, 0.010), ("noise", 6, 0.012)], edge=(0.30, 0.14, 0.06), edge_size=0.012); parts = []
    def ring(z0, z1, r, lip=0.02): return lathe([(r - 0.04, z0), (r + lip * 0.6, z0), (r + lip, z0 + 0.012), (r + lip, z0 + 0.03), (r + lip * 0.4, z0 + 0.04), (r + lip * 0.4, z1 - 0.04), (r + lip, z1 - 0.03), (r + lip, z1 - 0.012), (r + lip * 0.6, z1), (r - 0.04, z1)], br, 128)
    def knurl(z0, z1, r):
        o = lathe([(r - 0.05, z0), (r, z0 + 0.008), (r + 0.006, z0 + 0.014), (r + 0.006, z1 - 0.014), (r, z1 - 0.008), (r - 0.05, z1)], br, 480); bend(o, lambda p: Vector((p.x * (1 + 0.012 * math.cos(60 * math.atan2(p.y, p.x))), p.y * (1 + 0.012 * math.cos(60 * math.atan2(p.y, p.x))), p.z)) if math.hypot(p.x, p.y) > r - 0.01 else p); return o
    # z runs from the object glass (low, near) to the eyepiece (high, far)
    R = [0.43, 0.345, 0.275, 0.215]
    parts.append(lathe([(0.375, -0.02), (0.385, -0.06), (0.43, -0.07), (0.475, -0.05), (0.485, 0.0), (0.485, 0.14), (0.465, 0.17), (0.45, 0.20)], br, 160)); parts.append(knurl(0.19, 0.27, 0.468))
    parts.append(lathe([(R[0], 0.26), (R[0] + 0.012, 0.28), (R[0] + 0.012, 1.18), (R[0], 1.20)], hide, 128))
    parts += copies(ball(0.011, material=surf("thread", (0.60, 0.45, 0.25), 0.8), seg=10), [((R[0] + 0.012) * math.sin(a), -(R[0] + 0.012) * math.cos(a), 0.31 + 0.85 * i / 24) for i in range(25) for a in (0.62, 0.70)])
    parts += [ring(1.17, 1.31, R[0] + 0.012, 0.03), lathe([(R[0] + 0.01, 1.31), (R[1] + 0.03, 1.35), (R[1], 1.36)], br, 128), knurl(1.33, 1.40, R[1] + 0.03)]
    parts += [lathe([(R[1], 1.38), (R[1], 2.02)], br, 128), ring(1.98, 2.10, R[1], 0.03), lathe([(R[1], 2.10), (R[2], 2.13)], br, 128), lathe([(R[2], 2.10), (R[2], 2.66)], br, 128), ring(2.62, 2.73, R[2], 0.028), lathe([(R[2], 2.73), (R[3], 2.76)], br, 128), lathe([(R[3], 2.74), (R[3], 3.10)], br, 128)]
    parts += [ring(3.06, 3.14, R[3], 0.025), lathe([(R[3], 3.14), (R[3] + 0.05, 3.20), (R[3] + 0.085, 3.27), (R[3] + 0.08, 3.31), (R[3] + 0.03, 3.33), (0.10, 3.31), (0.08, 3.27), (0, 3.27)], br, 128)]
    parts.append(lathe([(0, -0.045), (0.12, -0.040), (0.25, -0.022), (0.375, 0.01)], surf("object_glass", (0.018, 0.050, 0.075), 0.03, coat=1.0, mottle=[((0.05, 0.030, 0.075), 1.6, 0.45, 0.7)]), 128))
    parts.append(torus(0.375, 0.018, (0, 0, -0.015), (0, 0, 0), br, 128, 12))
    g = group(parts); axis = Vector((0.74, 0.62, 0.52)).normalized(); g.rotation_euler = axis.to_track_quat("Z", "Y").to_euler()


@symbol("high5", 0.96)
def starfish():
    rnd = random.Random(5); arms = []; lines = []
    for i in range(5):
        a = math.radians(90 + 72 * i + rnd.uniform(-5, 5)); sway = rnd.uniform(-0.20, 0.20); L = rnd.uniform(1.22, 1.36); d, n = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a)))
        line = smooth([d * 0.0, d * 0.35, d * 0.75 + n * sway * 0.35, d * 1.05 + n * sway * 0.9 + Vector((0, -0.02, 0)), d * L + n * sway * 1.7 + Vector((0, -0.10, 0))], 12); lines.append(line)
        o = sweep(line, [0.42, 0.37, 0.29, 0.215, 0.12], None, 32); arms += [o, ball(0.125, line[-1], seg=24)]
    body = blend([ball(0.52, (0, 0.02, 0), (1, 0.85, 1)), *arms], 0.022, 16); bend(body, lambda p: Vector((p.x, p.y * (0.80 if p.y < 0 else 0.45), p.z)))
    pts = [(p, i, j / (len(l) - 1)) for i, l in enumerate(lines) for j, p in enumerate(l)]
    def near(p):
        q = min(pts, key=lambda t: (t[0].x - p.x) ** 2 + (t[0].z - p.z) ** 2); return math.hypot(q[0].x - p.x, q[0].z - p.z), q[2]
    def col(p, n):
        d, t = near(p); k = d / (0.40 - 0.26 * t); c = mixc((0.36, 0.026, 0.009), (0.20, 0.009, 0.005), smoothstep(0.3, 1.0, k)); c = mixc(c, (0.46, 0.055, 0.014), smoothstep(0.0, 0.5, fbm(p, 3, 4)) * 0.7); return mixc(c, (0.55, 0.13, 0.04), smoothstep(0.75, 1.0, t) * 0.5)
    push(body, lambda p, n: 0.022 * fbm(p, 3, 6)); paint(body, col); body.data.materials.append(surf("star_skin", rough=0.48, paint=True, coat=0.25, coat_rough=0.25, sss=0.10, sss_radius=(1, 0.25, 0.1), sss_scale=0.05, grime=(0.13, 0.010, 0.005), ao=0.05, bumps=[("cells", 26, 0.018), ("noise", 40, 0.006)]))
    knob = surf("star_knob", (0.70, 0.33, 0.13), 0.40, coat=0.3, sss=0.3, sss_radius=(1, 0.5, 0.25), sss_scale=0.04, mottle=[((0.80, 0.50, 0.27), 3, 0.4, 0.7)]); small = surf("star_grain", (0.50, 0.095, 0.028), 0.42, coat=0.3)
    vs = [(v.co.copy(), v.normal.copy()) for v in body.data.vertices if v.normal.y < -0.05]; rnd.shuffle(vs); big, little, taken = [], [], {}
    def free(p, r):
        k = (int(p.x // 0.1), int(p.z // 0.1)); return all((p - q).length > r + s for i in (-1, 0, 1) for j in (-1, 0, 1) for q, s in taken.get((k[0] + i, k[1] + j), []))
    def take(p, r): taken.setdefault((int(p.x // 0.1), int(p.z // 0.1)), []).append((p, r))
    info = [(p, n, *near(p)) for p, n in vs[:9000]]
    for want in ("ridge", "edge", "grain"):
        for p, n, d, t in info:
            w = 0.40 - 0.26 * t; k = d / w
            if want == "ridge" and k < 0.10: s, gap = 0.040 - 0.016 * t, 0.034
            elif want == "edge" and 0.62 < k < 0.80 and t > 0.15: s, gap = 0.032 - 0.012 * t, 0.030
            elif want == "grain" and k < 1.05: s, gap = rnd.uniform(0.012, 0.022), 0.012
            else: continue
            if free(p, s + gap): take(p, s + gap); (little if want == "grain" else big).append((p + n * s * 0.15, n.to_track_quat("Z", "Y").to_euler(), (s, s, s * 0.95)))
    b = ball(1, material=knob, seg=20); parts = [body] + copies(b, big); parts += copies(ball(1, material=small, seg=12), little)
    turned(parts, 0, 9, 0)


if __name__ == "__main__": run("deepwater")
