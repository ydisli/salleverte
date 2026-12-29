# Slot symbols, theme "orchard": the old English fruit machine, with fruit you could pick up. The five low symbols are fruit too:
# ace = cherries, king = orange, queen = lemon, jack = plum, ten = apple.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pharaoh import *      # the kit
from studio import *       # after it, for the real @symbol
from studio import _finish
from mathutils import kdtree


# ------------------------------------------------------------------ growing things
def grid(f, nu, nv, wrap=True):
    """A skin from f(i / nu, j / nv) -> point; wrap closes it round u, and rows that shrink to a point are welded."""
    bm = bmesh.new(); rows = [[bm.verts.new(f(i / nu, j / nv)) for i in range(nu if wrap else nu + 1)] for j in range(nv + 1)]
    for a, b in zip(rows, rows[1:]):
        for i in range(nu): k = (i + 1) % nu if wrap else i + 1; bm.faces.new((a[i], a[k], b[k], b[i]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); return _finish(bm, None, 180)


def fruit(shape, nu=256, nv=160):
    """A body of revolution with life in it: shape(t, a) -> (radius, height); t runs 0 (stalk end) to pi, a round the axis."""
    def f(u, v): a = 2 * math.pi * u; r, z = shape(math.pi * v, a); return Vector((r * math.cos(a), r * math.sin(a), z))
    return grid(f, nu, nv)


def bark(): return surf("bark", (0.16, 0.085, 0.035), 0.75, grime=(0.04, 0.02, 0.008), ao=0.05, mottle=[((0.28, 0.19, 0.085), 9, 0.45, 0.65)], bumps=[("noise", 16, 0.02)])
def stalk(name="stalk", c=(0.13, 0.17, 0.035), tip=(0.22, 0.12, 0.045)): return surf(name, c, 0.5, mottle=[(tip, 4, 0.45, 0.7)], bumps=[("noise", 14, 0.012)], sss=0.1)


def leaf(length=1.2, width=0.34, fold=0.20, curl=0.35, twist=0.0, veins=8, teeth=26, c=(0.026, 0.085, 0.012), light=(0.12, 0.22, 0.045)):
    """A leaf from the origin along +z, its face to the camera."""
    def half(v): return width * math.sin(math.pi * v ** 0.80) ** 0.85 * (1 - 0.15 * v) + 0.004
    def vein(u, v):
        s = (v * veins - abs(u) * 1.25) % 1.0; side = math.exp(-((s - 0.5) / 0.09) ** 2) * (1 - abs(u) ** 4); return max(math.exp(-(u * 11) ** 2), 0.75 * side * smoothstep(0.02, 0.12, v))
    def f(uu, v):
        u = uu * 2 - 1; w = half(v) * (1 + (0.050 * ((v * teeth) % 1.0) * smoothstep(0.7, 1.0, abs(u)) if teeth else 0)); x = u * w
        y = -fold * abs(u) * w * 1.6 - 0.022 * (1 - vein(u, v)) * math.sin(math.pi * v) + 0.028 * math.sin(v * 17 + u * 2) * u * u; a = curl * v; z = length * v
        p = Vector((x, y + length * curl * v * v * 0.55, z * (1 - 0.12 * curl * v))); return Matrix.Rotation(twist * v, 3, "Z") @ p
    o = grid(f, 72, 170, False); cols = []
    a = o.data.color_attributes.new("Col", "FLOAT_COLOR", "POINT"); k = 73
    for i, vert in enumerate(o.data.vertices):
        j = i // k; u, v = (i % k) / 72 * 2 - 1, j / 170; n = fbm(vert.co, 3, 5); q = mixc(c, tuple(x * 1.9 for x in c), smoothstep(-0.2, 0.4, n)); q = mixc(q, light, 0.75 * vein(u, v)); q = mixc(q, (0.30, 0.24, 0.05), 0.5 * smoothstep(0.93, 1.0, max(abs(u), v))); cols += [*q, 1.0]
    a.data.foreach_set("color", cols); o.data.materials.append(surf("leaf", rough=0.38, paint=True, coat=0.25, coat_rough=0.2, sss=0.12, sss_radius=(0.4, 1, 0.1), sss_scale=0.05, bumps=[("noise", 26, 0.006)]))
    s = o.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.014; return o


def put(o, loc, rot): o.location = loc; o.rotation_euler = tuple(math.radians(r) for r in rot); return o


def freckles(p, scale, size): d, _ = noise.voronoi(p * scale); return 1 - smoothstep(size * 0.5, size, d[0])


def polished(): return surf("polished_gold", (1.0, 0.64, 0.20), 0.23, 1.0, grime=(0.50, 0.24, 0.05), ao=0.04, rough_var=0.05, bumps=[("noise", 3, 0.006)])
def bell_brass(): return surf("bell_brass", (1.0, 0.66, 0.23), 0.29, 1.0, grime=(0.42, 0.23, 0.07), ao=0.05, rough_var=0.06, mottle=[((0.86, 0.57, 0.22), 3, 0.55, 0.8)], bumps=[("noise", 5, 0.006)])


def corners(P, clear):
    """[(point, is a real corner)], without the curve points that crowd closer than `clear` to a corner."""
    k = len(P); mark = [(P[i] - P[i - 1]).angle(P[(i + 1) % k] - P[i]) >= math.radians(28) for i in range(k)]; tips = [p for p, c in zip(P, mark) if c]
    return [(p, c) for p, c in zip(P, mark) if c or all((p - t).length > clear for t in tips)]


def rounded(P, r):
    """Round the real corners of an outline, leaving its curves alone."""
    kept = corners(P, r * 1.15); out = []; k = len(kept)
    for i, (b, c) in enumerate(kept):
        if not c: out.append(b); continue
        u, v = (b + (kept[j % k][0] - b).normalized() * r for j in (i - 1, i + 1)); out += [u.lerp(b, t).lerp(b.lerp(v, t), t) for t in (j / 8 for j in range(9))]
    return out


def even(P, step):
    """The same closed outline with points at an even spacing."""
    out, left = [], 0.0
    for a, b in zip(P, P[1:] + P[:1]):
        L = (b - a).length
        while left < L: out.append(a.lerp(b, left / L)); left += step
        left -= L
    return out if (out[-1] - out[0]).length > step * 0.4 else out[:-1]


# ------------------------------------------------------------------ the brass and the enamel
@symbol("wild", 0.95)
def star():
    au = polished(); bm = bmesh.new()
    def pts(k): return [Vector((R * math.sin(a), 0, R * math.cos(a))) * k for R, a in ((1.25 if i % 2 == 0 else 0.60, math.pi * i / 5) for i in range(10))]
    def ring(P, y): return [bm.verts.new((p.x, y, p.z)) for p in P]
    def inset(d):          # the star drawn in by d on every side
        P = pts(1.0); out = []
        for i in range(10):
            a, b, c = P[i - 1], P[i], P[(i + 1) % 10]; e, f = (b - a).normalized(), (c - b).normalized(); n1, n2 = Vector((-e.z, 0, e.x)) * -1, Vector((-f.z, 0, f.x)) * -1; m = (n1 + n2).normalized(); out.append(b - m * -d / max(m.dot(n1), 0.2))
        return out
    s = 1 if inset(0.1)[0].length < 1.25 else -1
    back, edge, lip, well = ring(pts(1.0), 0.16), ring(pts(1.0), -0.05), ring(inset(0.055 * s), -0.12), ring(inset(0.105 * s), -0.065); C, B = bm.verts.new((0, -0.37, 0)), bm.verts.new((0, 0.16, 0))
    for i in range(10):
        j = (i + 1) % 10
        for a, b in ((back, edge), (edge, lip), (lip, well)): bm.faces.new((a[i], a[j], b[j], b[i]))
        bm.faces.new((well[i], well[j], C)); bm.faces.new((back[j], back[i], B))
    o = _finish(bm, au, None); soften(o, 0.022, 4).modifiers["bevel"].angle_limit = math.radians(12)
    turned([o], -15, 0, -13)


@symbol("scatter", 0.96)
def bell():
    br = bell_brass(); wood = surf("handle", (0.15, 0.045, 0.014), 0.30, coat=0.6, coat_rough=0.10, mottle=[((0.31, 0.115, 0.036), 9, 0.40, 0.64, "grain"), ((0.05, 0.016, 0.006), 24, 0.58, 0.74, "grain")]); parts = []
    out = smooth([(0.10, 0.36), (0.30, 0.35), (0.47, 0.27), (0.56, 0.10), (0.61, -0.18), (0.68, -0.48), (0.82, -0.76), (1.02, -0.96), (1.10, -1.02)], 14); inn = [(max(p.x - 0.07, 0), p.y - 0.05) for p in out[::-1]]
    prof = [(0, 0.36)] + [tuple(p) for p in out] + [(1.125, -1.05), (1.12, -1.085), (1.08, -1.095)] + inn; parts.append(lathe(prof, br, 200, smooth=50))
    for z, r in ((0.17, 0.018), (0.115, 0.012), (-0.52, 0.016), (-0.58, 0.022), (-0.64, 0.016), (-0.93, 0.020)): x = min(out, key=lambda p: abs(p.y - z)).x; parts.append(torus(x + 0.002, r, (0, 0, z), (0, 0, 0), br, 160, 14))
    parts.append(lathe([(0.20, 0.34), (0.22, 0.38), (0.19, 0.42), (0.135, 0.44), (0.125, 0.50), (0.16, 0.53), (0.17, 0.57), (0.15, 0.61), (0.12, 0.62), (0, 0.62)], br, 96))
    parts.append(lathe([tuple(p) for p in smooth([(0.115, 0.60), (0.125, 0.68), (0.175, 0.80), (0.205, 0.95), (0.185, 1.10), (0.135, 1.22), (0.125, 1.28), (0.165, 1.35), (0.195, 1.45), (0.165, 1.56), (0.08, 1.62), (0.0, 1.63)], 8)], wood, 96, smooth=60))
    parts.append(torus(0.124, 0.022, (0, 0, 1.275), (0, 0, 0), br, 64, 14)); parts += [sweep([(0.02, 0, -0.2), (0.10, -0.06, -1.05)], [0.035, 0.035], br), ball(0.17, (0.12, -0.08, -1.14), (1, 1, 0.95), br, 48)]
    turned(parts, -14, 20, 0)


@symbol("high1", 0.95)
def seven():
    au = polished(); red = surf("seven_red", (0.40, 0.006, 0.007), 0.16, coat=1.0, coat_rough=0.03, mottle=[((0.30, 0.004, 0.006), 2, 0.45, 0.8)])
    right = smooth([(1.00, 0.70), (0.62, 0.25), (0.36, -0.30), (0.22, -0.80), (0.18, -1.20)], 12); left = smooth([(-0.66, -1.20), (-0.60, -0.72), (-0.40, -0.18), (-0.10, 0.24), (0.24, 0.56)], 12)
    top = smooth([(-1.00, 1.22), (-0.55, 1.13), (0.0, 1.16), (0.50, 1.21), (1.00, 1.14)], 10); hook = smooth([(0.24, 0.56), (-0.10, 0.60), (-0.38, 0.52), (-0.58, 0.32), (-0.64, 0.12)], 8)[1:]
    P = [p for p, _ in corners(top + right + left + hook + [Vector((-1.00, 0.12))], 0.24)]; k = len(P)
    def inset(d):
        out = []
        for i in range(k):
            a, b, c = P[i - 1], P[i], P[(i + 1) % k]; e, f = (b - a).normalized(), (c - b).normalized(); n1, n2 = Vector((e.y, -e.x)), Vector((f.y, -f.x)); m = (n1 + n2).normalized(); out.append(b + m * d / max(m.dot(n1), 0.35))
        return even(rounded(out, 0.07), 0.03)
    pillow(inset(0), 0.05, 0.06, au, -0.17, step=0.06, skirt=0.0); pillow(inset(0), 0.0, 0.05, au, -0.17, step=0.3, skirt=0.52)
    wire(inset(0.058), 0.078, au, y=-0.205); wire(inset(0.03), 0.05, au, y=0.33)
    pillow(inset(0.115), 0.085, 0.16, red, -0.215, step=0.028, skirt=0.03)
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]; turned(objs, -7, 0, -20)


# ------------------------------------------------------------------ fruit
@symbol("high2", 0.96)
def watermelon():
    rnd = random.Random(2); R, T = 1.32, 0.30; flesh, heart, pith, pale, rind = (0.56, 0.030, 0.022), (0.66, 0.055, 0.035), (0.80, 0.72, 0.50), (0.42, 0.52, 0.18), (0.030, 0.105, 0.016)
    spots = []                                        # pips, in two loose arcs on the face
    for r0, n in ((0.90, 13), (0.60, 8), (0.34, 4)):
        for i in range(n): a = math.pi * (1 + (i + 0.5 + rnd.uniform(-0.22, 0.22)) / n); r = r0 + rnd.uniform(-0.07, 0.07); spots.append((r * math.cos(a), r * math.sin(a)))
    spots = [p for p in spots if p[1] < -0.10]
    def tone(r, p):
        n = fbm(p, 4, 3.0); g = fbm(p, 2, 16); c = mixc(flesh, heart, smoothstep(-0.25, 0.35, n)); c = mixc(c, (0.74, 0.20, 0.13), 0.35 * smoothstep(0.05, 0.4, g)); c = mixc(c, pith, smoothstep(1.03, 1.15, r + 0.05 * n)); c = mixc(c, pale, smoothstep(1.17, 1.25, r)); return mixc(c, rind, smoothstep(1.265, 1.29, r))
    def face(sign):
        def f(u, v):
            r = R * v ** 0.8; a = math.pi * (1 + u); x, z = r * math.cos(a), r * math.sin(a); d = max(min(R - r, -z), 0.0); y = T - 0.035 * (1 - math.sqrt(1 - (1 - min(d / 0.035, 1)) ** 2))
            if sign < 0:
                y += 0.014 * fbm((x, z, 0), 4, 7) * smoothstep(0, 0.1, d) * (r < 1.1)
                for sx, sz in spots:
                    q = (x - sx) ** 2 + (z - sz) ** 2
                    if q < 0.02: y -= 0.030 * math.exp(-q / 0.0042)
            return Vector((x, sign * y, z))
        o = grid(f, 300, 130, False); paint(o, lambda p, n: tone(math.hypot(p.x, p.z), p)); return o
    def skin(u, v):
        a = math.pi * (1 + u); y = -T + 0.02 + (2 * T - 0.04) * v; return Vector((R * math.cos(a), y, R * math.sin(a)))
    def cut(u, v): x = -R + 2 * R * u; return Vector((x, -T + 0.02 + (2 * T - 0.04) * v, 0.010 * fbm((x, v, 5), 4, 6) * smoothstep(0, 0.1, v) * smoothstep(0, 0.1, 1 - v)))
    m = surf("melon", rough=0.30, paint=True, coat=0.45, coat_rough=0.12, sss=0.15, sss_radius=(1, 0.25, 0.15), sss_scale=0.08, bumps=[("noise", 22, 0.012)]); parts = [face(-1), face(1), grid(cut, 220, 40, False)]
    paint(parts[2], lambda p, n: tone(abs(p.x), p))
    for o in parts: o.data.materials.append(m)
    sk = grid(skin, 400, 40, False)
    def stripes(p, n):
        a = math.atan2(p.z, p.x); w = math.sin(a * 15 + 1.8 * fbm((a * 3, p.y * 3, 0), 3, 1.5) + 0.7 * noise.noise(Vector((a * 14, p.y * 9, 3)))); return mixc((0.018, 0.070, 0.012), (0.20, 0.33, 0.075), smoothstep(0.15, 0.6, w))
    paint(sk, stripes); sk.data.materials.append(surf("rind", rough=0.28, paint=True, coat=0.5, coat_rough=0.1)); parts.append(sk)
    pip = grid(lambda u, v: Vector((0.050 * math.sin(math.pi * v) * (1.25 - 0.75 * v) * math.cos(2 * math.pi * u), 0.026 * math.sin(math.pi * v) * math.sin(2 * math.pi * u), 0.078 * math.cos(math.pi * v) * -1)), 32, 20)
    pip.data.materials.append(surf("pip", (0.020, 0.011, 0.007), 0.18, coat=1.0)); parts += copies(pip, [((x, -T + 0.012, z), (math.radians(rnd.uniform(-8, 8)), math.atan2(x, z) + math.pi + rnd.uniform(-0.25, 0.25), 0), rnd.uniform(0.9, 1.1)) for x, z in spots])
    turned([group(parts, rot=(0, math.radians(-13), 0))], 17, 0, -24)


@symbol("high3", 0.96)
def grapes():
    rnd = random.Random(12); parts = []; r0 = 0.27; mats = []
    for i, (c, l) in enumerate([((0.050, 0.008, 0.050), (0.13, 0.018, 0.085)), ((0.070, 0.008, 0.045), (0.17, 0.020, 0.070)), ((0.035, 0.010, 0.060), (0.10, 0.022, 0.110))]):
        mats.append(surf(f"grape{i}", c, 0.24, coat=0.5, coat_rough=0.12, sss=0.25, sss_radius=(1, 0.2, 0.6), sss_scale=0.10, mottle=[(l, 0.9, 0.35, 0.80), ((0.13, 0.085, 0.16), 1.7, 0.45, 0.95)], rough_var=0.10))
    spots = []; tries = 0
    def wide(z): return 0.98 * smoothstep(-1.45, -0.15, z) ** 0.8 * (1 - 0.45 * smoothstep(0.3, 0.75, z))
    while tries < 40000:
        tries += 1; z = rnd.uniform(-1.30, 0.62); w = wide(z); a = rnd.uniform(math.pi, 2 * math.pi) if tries < 20000 else rnd.uniform(0, 2 * math.pi); q = 1.0 if tries < 26000 else rnd.uniform(0.3, 0.9); p = Vector((w * q * math.cos(a) + 0.05 * z, 0.62 * w * q * math.sin(a), z)); s = r0 * rnd.uniform(0.90, 1.06)
        if all((p - o).length > (s + t) * 0.80 for o, t in spots): spots.append((p, s))
    proto = [grid(lambda u, v: Vector((math.sin(math.pi * v) * math.cos(2 * math.pi * u), math.sin(math.pi * v) * math.sin(2 * math.pi * u), 1.10 * math.cos(math.pi * v) - 0.05 * math.exp(-((1 - v) / 0.04) ** 2) * -1)), 48, 32) for _ in mats]
    for i, o in enumerate(proto): o.data.materials.append(mats[i]); parts += copies(o, [(p, (rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), rnd.uniform(0, 6)), s) for p, s in spots[i::3]])
    scar = surf("grape_scar", (0.16, 0.09, 0.05), 0.7); wd = bark()
    parts += copies(ball(0.022, material=scar, seg=12), [(p + Vector((rnd.uniform(-0.5, 0.5), -0.8, rnd.uniform(-0.75, -0.2))).normalized() * s * 1.0, (0, 0, 0), 1.0) for p, s in spots if p.y < -0.25][::2])
    parts.append(sweep(smooth([(0.0, 0, 0.45), (0.02, 0, 0.85), (0.08, -0.03, 1.08), (0.22, -0.05, 1.30)], 8), [0.05, 0.055, 0.06, 0.085], wd, 20)); parts.append(sweep(smooth([(-0.42, 0.02, 1.36), (-0.10, 0, 1.28), (0.22, -0.05, 1.30), (0.55, 0, 1.40)], 8), [0.06, 0.07, 0.085, 0.065], wd, 20))
    ten = [(0.40, -0.05, 1.33)] + [(0.62 + 0.14 * i / 40 * 4 + 0.10 * math.cos(i * 0.62), -0.10 + 0.10 * math.sin(i * 0.62), 1.18 - 0.012 * i) for i in range(40)]; parts.append(sweep(smooth(ten, 3), [0.022, 0.018, 0.010], stalk("tendril", (0.16, 0.24, 0.05), (0.25, 0.28, 0.08)), 12))
    # the vine leaf: five lobes, toothed, veins running out from the stalk
    lobes = [(0, 1.0, 0.34), (62, 0.86, 0.32), (-62, 0.86, 0.32), (122, 0.60, 0.36), (-122, 0.60, 0.36)]
    def rim(a):
        d = math.degrees(a); r = 0.40 + sum((L - 0.36) * math.exp(-(((d - c + 180) % 360 - 180) / (w * 72)) ** 2) for c, L, w in lobes); r *= 1 - 0.62 * math.exp(-(((d + 360) % 360 - 180) / 20) ** 2); return r * (1 + 0.055 * (2 * abs((d / 11.5) % 1.0 - 0.5) - 0.5))
    out = [(rim(a) * math.sin(a), rim(a) * math.cos(a)) for a in (2 * math.pi * i / 260 for i in range(260))]
    def vein(x, z):
        best = 0.0
        for c, L, _ in lobes:
            a = math.radians(c); along, off = x * math.sin(a) + z * math.cos(a), abs(x * math.cos(a) - z * math.sin(a))
            if along > -0.02 and along < L: best = max(best, math.exp(-(off / (0.022 * (1.15 - along / L))) ** 2)); s = ((along - off * 0.9) * 7.0) % 1.0; best = max(best, 0.6 * math.exp(-((s - 0.5) / 0.10) ** 2) * (off < 0.30 * L) * smoothstep(0.02, 0.05, off))
        return best
    lf = pillow(out, 0, None, None, 0, step=0.022, skirt=0.0, shape=lambda x, z, d: 0.10 * math.cos(x * 4.0) + 0.05 * math.sin(z * 6 + x * 3) - 0.018 * vein(x, z) + 0.02 * fbm((x, z, 0), 3, 5) - 0.16 * (x * x + z * z))
    paint(lf, lambda p, n: mixc(mixc((0.026, 0.085, 0.012), (0.055, 0.15, 0.022), smoothstep(-0.2, 0.4, fbm(p, 3, 3))), (0.15, 0.25, 0.06), 0.8 * vein(p.x, p.z))); lf.data.materials.append(surf("vine_leaf", rough=0.42, paint=True, coat=0.2, coat_rough=0.25, sss=0.1, sss_radius=(0.4, 1, 0.1), sss_scale=0.05, bumps=[("noise", 22, 0.010)]))
    s = lf.modifiers.new("t", "SOLIDIFY"); s.thickness = 0.014; lf.scale = (0.98,) * 3; put(lf, (-0.18, -0.52, 0.98), (24, 118 - 180 - 60, 0)); parts.append(lf)
    turned(parts, 0, 0, 0)


@symbol("strawberry", 0.96)
def strawberry():
    rnd = random.Random(6)
    def shape(t, a):
        r = 0.98 * math.sin(t) ** 0.80 * (1 - 0.34 * smoothstep(0.9, 3.0, t)) * (1 + 0.02 * math.cos(3 * a + 1)); z = 0.80 * math.cos(t) if t < math.pi / 2 else 1.36 * math.cos(t); z -= 0.20 * math.exp(-(t / 0.42) ** 2); return r, z
    pts, nn = [], 250
    for i in range(nn):
        q = (i + 0.5) / nn; t = 0.42 + (math.pi - 0.52) * (math.acos(1 - 2 * q) / math.pi); a = i * 2.399963; r, z = shape(t, a); pts.append((Vector((r * math.cos(a), r * math.sin(a), z)), t))
    kd = kdtree.KDTree(nn)
    for i, (p, _) in enumerate(pts): kd.insert(p, i)
    kd.balance(); o = fruit(shape, 420, 300); near = {}
    def f(p, n):
        d = kd.find(p)[2]; return -0.040 * math.exp(-(d / 0.046) ** 2) + 0.02 * fbm(p, 2, 2)
    def c(p, n):
        d = kd.find(p)[2]; q = mixc((0.36, 0.008, 0.008), (0.50, 0.024, 0.014), smoothstep(-0.2, 0.4, fbm(p, 3, 3))); q = mixc(q, (0.55, 0.17, 0.06), 0.6 * smoothstep(0.60, 0.85, p.z + 0.12 * noise.noise(p * 4))); return mixc(q, (0.52, 0.07, 0.02), 0.5 * math.exp(-(d / 0.05) ** 2))
    paint(o, c); push(o, f); o.data.materials.append(surf("berry", rough=0.24, paint=True, coat=0.7, coat_rough=0.08, sss=0.22, sss_radius=(1, 0.2, 0.1), sss_scale=0.08, bumps=[("noise", 30, 0.004)])); parts = [o]
    seed = ball(1, seg=16); seed.data.materials.append(surf("achene", (0.62, 0.36, 0.075), 0.38, coat=0.4, mottle=[((0.42, 0.17, 0.03), 0.8, 0.45, 0.6)])); pl = []
    for p, t in pts:
        n = Vector((p.x, p.y, p.z * (0.8 if p.z > 0 else 0.42))).normalized(); down = (Vector((0, 0, 1)) - n * n.z).normalized(); m = Matrix((n.cross(down), down, n)).transposed(); pl.append((p - n * 0.022, m.to_euler(), (0.024, 0.040, 0.020)))
    parts += copies(seed, pl)
    for i in range(11):       # the calyx
        a = 360 * i / 11 + rnd.uniform(-9, 9); L = rnd.uniform(0.66, 0.86); lf = leaf(L, 0.17, 0.25, rnd.uniform(0.35, 0.85), 0, 5, 0, (0.038, 0.12, 0.014), (0.14, 0.27, 0.05)); lf.rotation_euler = (math.radians(rnd.uniform(-88, -62)), 0, 0); g = group([lf], loc=(0, 0, 0.70), rot=(0, 0, math.radians(a))); parts.append(g)
    parts += [sweep(smooth([(0, 0, 0.58), (0.0, 0, 0.82), (0.06, 0, 1.04), (0.20, -0.02, 1.24)], 8), [0.10, 0.052, 0.048, 0.062], stalk("berry_stalk", (0.12, 0.24, 0.035), (0.20, 0.30, 0.07)), 24), ball(0.16, (0, 0, 0.71), (1, 1, 0.4), bpy.data.materials["berry_stalk"], 32)]
    turned([group(parts, rot=(0, math.radians(13), 0))], 20, 0, 0)


@symbol("pear", 0.96)
def pear():
    prof = smooth([(0.0, 1.08), (0.13, 1.12), (0.28, 1.05), (0.37, 0.86), (0.43, 0.60), (0.56, 0.30), (0.78, 0.0), (0.95, -0.34), (0.97, -0.68), (0.80, -1.00), (0.50, -1.18), (0.24, -1.20), (0.10, -1.12), (0.0, -1.08)], 16); k = len(prof) - 1
    def shape(t, a):
        x = t / math.pi * k; i = min(int(x), k - 1); p = prof[i].lerp(prof[i + 1], x - i); w = p.x * (1 + 0.022 * math.cos(2 * a + 0.5) + 0.015 * math.cos(5 * a) * smoothstep(-0.4, -1.2, p.y)); return max(w, 0), p.y
    o = fruit(shape, 420, 320); bend(o, lambda p: Vector((p.x + 0.10 * smoothstep(0, 1.2, p.z) ** 2, p.y, p.z))); push(o, lambda p, n: 0.022 * fbm(p, 3, 2.2))
    def c(p, n):
        q = mixc((0.125, 0.185, 0.014), (0.28, 0.31, 0.026), smoothstep(-0.25, 0.40, fbm(p, 3, 1.6) + 0.15 * p.z)); q = mixc(q, (0.42, 0.155, 0.030), 0.55 * smoothstep(0.15, 0.95, n.x * 0.8 - n.y * 0.1 - 0.15 + 0.4 * fbm(p, 3, 2)))
        q = mixc(q, (0.26, 0.145, 0.040), 0.85 * smoothstep(0.86, 1.10, p.z + 0.16 * fbm(p, 3, 6))); q = mixc(q, (0.20, 0.12, 0.035), 0.75 * smoothstep(0.32, 0.12, math.hypot(p.x, p.y)) * (p.z < -0.9)); return mixc(q, (0.17, 0.120, 0.028), 0.85 * freckles(p, 11, 0.17))
    paint(o, c); o.data.materials.append(surf("pear_skin", rough=0.34, paint=True, coat=0.30, coat_rough=0.18, sss=0.15, sss_radius=(0.8, 1, 0.2), sss_scale=0.08, bumps=[("cells", 34, 0.004), ("noise", 9, 0.008)]))
    parts = [o, sweep(smooth([(0.08, 0, 1.02), (0.11, -0.01, 1.22), (0.20, -0.02, 1.42), (0.36, -0.02, 1.58)], 8), [0.075, 0.050, 0.046, 0.075], bark(), 24), put(leaf(1.12, 0.33, 0.22, 0.45, 0.4), (0.15, -0.03, 1.30), (14, -72, 0))]
    turned(parts, 6, -9, 0)


@symbol("high5", 0.96)
def cherries():
    parts = []; skin = surf("cherry", (0.22, 0.004, 0.008), 0.13, coat=1.0, coat_rough=0.03, sss=0.18, sss_radius=(1, 0.12, 0.1), sss_scale=0.1, mottle=[((0.38, 0.012, 0.010), 1.4, 0.40, 0.70), ((0.11, 0.002, 0.008), 2.0, 0.55, 0.80), ((0.50, 0.06, 0.03), 26, 0.70, 0.76)])
    def shape(t, a): r = 0.70 * math.sin(t) ** 0.94 * (1 - 0.07 * (1 - math.cos(t)) / 2) * (1 + 0.03 * math.cos(2 * a)) * (1 - 0.030 * math.exp(-(math.sin(a / 2) / 0.10) ** 2)); return r, 0.655 * math.cos(t) - 0.17 * math.exp(-(t / 0.36) ** 2)
    st = stalk("cherry_stalk", (0.10, 0.175, 0.028), (0.20, 0.13, 0.04)); knot = Vector((0.22, 0.05, 1.42))
    for (x, y, z), rot, mid in (((-0.68, 0.06, -0.38), (12, -10, -65), (-0.42, 0.05, 0.75)), ((0.66, -0.12, -0.56), (14, 9, -115), (0.72, 0.0, 0.60))):
        o = fruit(shape, 200, 130); push(o, lambda p, n: 0.012 * fbm(p, 2, 1.8)); o.data.materials.append(skin); m = Matrix.Translation((x, y, z)) @ (Matrix.Rotation(math.radians(rot[1]), 4, "Y") @ Matrix.Rotation(math.radians(rot[0]), 4, "X") @ Matrix.Rotation(math.radians(rot[2]), 4, "Z")); o.matrix_world = m; parts.append(o)
        base, up = m @ Vector((0, 0, 0.46)), m @ Vector((0, 0, 0.80)); parts.append(sweep(smooth([base, up, Vector(mid), knot], 14), [0.055, 0.032, 0.030, 0.032, 0.050], st, 20))
    parts.append(sweep(smooth([knot + Vector((-0.09, 0, -0.05)), knot, knot + Vector((0.10, 0, 0.12))], 6), [0.055, 0.085, 0.075], bark(), 20)); parts.append(put(leaf(1.30, 0.36, 0.22, 0.40, 0.3), knot + Vector((0.02, -0.03, 0)), (10, 104, 0))); parts.append(put(leaf(1.0, 0.28, 0.25, 0.35, -0.3), knot + Vector((-0.02, -0.02, 0.02)), (8, -78, 0)))
    turned(parts, 0, 0, 0)


def _peel(name, base, light, dark, cells): return surf(name, base, 0.33, coat=0.35, coat_rough=0.16, sss=0.08, sss_radius=(1, 0.5, 0.1), sss_scale=0.05, mottle=[(light, 1.6, 0.42, 0.72), (dark, 2.3, 0.60, 0.85)], bumps=[("cells", cells, 0.014), ("noise", 5, 0.012)])


def _calyx(z=0.0, r=0.13):
    g = stalk("calyx", (0.115, 0.17, 0.035), (0.22, 0.17, 0.06)); star_ = [((r if i % 2 else r * 0.62) * math.cos(math.pi * i / 5), (r if i % 2 else r * 0.62) * math.sin(math.pi * i / 5)) for i in range(10)]
    o = pillow([tuple(p) for p in smooth([Vector(p) for p in star_], 4, True)], 0.035, None, g, 0, step=0.03); o.rotation_euler = (-math.pi / 2, 0, 0); o.location.z = z; return [o, lathe([(0.058, z), (0.055, z + 0.07), (0.045, z + 0.085), (0, z + 0.075)], g, 24)]


@symbol("orange", 0.95)
def orange():
    def shape(t, a): r = math.sin(t) * (1 + 0.012 * math.cos(3 * a)); return r, 0.95 * math.cos(t) - 0.075 * math.exp(-(t / 0.20) ** 2) * (1 + 0.25 * math.cos(9 * a)) + 0.03 * math.exp(-((math.pi - t) / 0.12) ** 2)
    o = fruit(shape, 200, 140); push(o, lambda p, n: 0.018 * fbm(p, 2, 1.6)); o.data.materials.append(_peel("orange_peel", (0.56, 0.098, 0.002), (0.64, 0.140, 0.003), (0.46, 0.060, 0.002), 21)); parts = [o, *_calyx(0.865, 0.15)]
    lf = leaf(1.30, 0.40, 0.20, 0.55, 0.35, teeth=0); lf.rotation_euler = (math.radians(20), math.radians(72), 0); parts.append(group([lf], loc=(0.03, 0, 0.93))); lf = leaf(0.85, 0.27, 0.24, 0.5, -0.3, teeth=0); lf.rotation_euler = (math.radians(20), math.radians(-60), 0); parts.append(group([lf], loc=(-0.02, 0.02, 0.93)))
    turned([group(parts, rot=(0, math.radians(-9), 0))], 27, 0, 0)


@symbol("high4", 0.96)
def lemon():
    prof = smooth([(0.0, 1.36), (0.085, 1.345), (0.15, 1.27), (0.20, 1.15), (0.36, 1.00), (0.62, 0.74), (0.82, 0.36), (0.88, 0.0), (0.82, -0.36), (0.62, -0.74), (0.36, -0.98), (0.20, -1.07), (0.12, -1.10), (0.0, -1.08)], 14); k = len(prof) - 1
    def shape(t, a): x = t / math.pi * k; i = min(int(x), k - 1); p = prof[i].lerp(prof[i + 1], x - i); return max(p.x, 0) * (1 + 0.018 * math.cos(3 * a) + 0.035 * math.cos(7 * a) * smoothstep(0.75, 1.1, abs(p.y))), p.y
    o = fruit(shape, 220, 200); push(o, lambda p, n: 0.030 * fbm(p, 3, 1.9)); o.data.materials.append(_peel("lemon_peel", (0.74, 0.50, 0.003), (0.80, 0.58, 0.006), (0.56, 0.43, 0.006), 17)); parts = [o]
    cal = group(_calyx(0.0, 0.12)); cal.rotation_euler = (math.pi, 0, 0); cal.location = (0, 0, -1.08); parts.append(cal)
    whole = group(parts, rot=(0, math.radians(64), 0))        # lying on its side, tip to the right
    a = Vector((-0.97, -0.02, -0.46)); lf = put(leaf(1.35, 0.38, 0.20, 0.45, 0.3, teeth=0), a, (6, 18, 0)); lf.location.y = 0.25
    tw = sweep(smooth([a + Vector((0.02, 0, 0.0)), a + Vector((-0.10, 0.05, -0.02)), a + Vector((-0.22, 0.15, 0.10))], 6), [0.05, 0.045, 0.06], bark(), 20); turned([whole, lf, tw], 8, 0, 14)


@symbol("plum", 0.96)
def plum():
    def shape(t, a):
        s = math.exp(-(math.sin(a / 2) / 0.085) ** 2); r = 0.93 * math.sin(t) ** 0.96 * (1 - 0.060 * s * smoothstep(0.0, 0.5, t) * (1 - 0.6 * smoothstep(2.2, 3.1, t))) * (1 + 0.03 * math.cos(a)); return r, 1.08 * math.cos(t) - 0.15 * math.exp(-(t / 0.30) ** 2) - 0.03 * s * math.sin(t)
    o = fruit(shape, 420, 220); push(o, lambda p, n: 0.014 * fbm(p, 2, 1.7))
    def c(p, n):
        q = mixc((0.075, 0.007, 0.045), (0.15, 0.010, 0.032), smoothstep(-0.2, 0.45, fbm(p, 3, 1.4) + 0.25 * n.x)); bloom = smoothstep(-0.10, 0.45, fbm(p, 5, 2.3) + 0.15 * n.z); q = mixc(q, (0.14, 0.13, 0.21), 0.60 * bloom); return mixc(q, (0.34, 0.20, 0.20), 0.45 * freckles(p, 15, 0.13))
    paint(o, c); o.data.materials.append(surf("plum_skin", rough=0.36, paint=True, coat=0.35, coat_rough=0.20, sss=0.12, sss_radius=(1, 0.2, 0.5), sss_scale=0.08, rough_var=0.10)); o.rotation_euler = (0, 0, math.radians(-62))
    parts = [o, sweep(smooth([(0, 0, 0.86), (0.02, 0, 1.06), (0.10, -0.01, 1.26), (0.24, -0.02, 1.40)], 8), [0.055, 0.042, 0.042, 0.065], bark(), 24), put(leaf(1.40, 0.38, 0.22, 0.45, 0.35), (0.06, -0.02, 1.16), (16, 78, 0)), put(leaf(0.95, 0.28, 0.24, 0.40, -0.3), (0.04, 0.0, 1.14), (12, -66, 0))]
    turned(parts, 14, -10, 0)


@symbol("apple", 0.95)
def apple():
    def shape(t, a):
        r = 1.04 * math.sin(t) ** 0.90 * (1 - 0.13 * smoothstep(1.3, 3.1, t)) * (1 + 0.022 * math.cos(5 * a) * smoothstep(1.2, 2.8, t) + 0.015 * math.cos(2 * a + 1)); z = 0.93 * math.cos(t) - 0.36 * math.exp(-(t / 0.36) ** 2) + 0.16 * math.exp(-((math.pi - t) / 0.30) ** 2) + 0.030 * math.cos(5 * a) * smoothstep(2.0, 2.8, t); return r, z
    o = fruit(shape, 520, 240); push(o, lambda p, n: 0.014 * fbm(p, 2, 1.5))
    def c(p, n):
        a = math.atan2(p.y, p.x); r = math.hypot(p.x, p.y); streak = fbm((math.cos(a) * 9, math.sin(a) * 9, p.z * 0.8), 4, 1.6); blush = fbm(p, 3, 1.1); q = mixc((0.36, 0.010, 0.010), (0.21, 0.004, 0.008), smoothstep(-0.1, 0.4, blush)); q = mixc(q, (0.55, 0.075, 0.022), 0.75 * smoothstep(0.05, 0.45, streak))
        top = smoothstep(0.62, 0.12, r + 0.35 * streak) * (p.z > 0); q = mixc(q, (0.52, 0.42, 0.075), 0.90 * top); q = mixc(q, (0.26, 0.155, 0.04), 0.8 * smoothstep(0.22, 0.08, r) * (p.z > 0)); return mixc(q, (0.66, 0.40, 0.20), 0.60 * freckles(p, 8.5, 0.10))
    paint(o, c); o.data.materials.append(surf("apple_skin", rough=0.20, paint=True, coat=0.65, coat_rough=0.07, sss=0.10, sss_radius=(1, 0.3, 0.1), sss_scale=0.06, bumps=[("noise", 6, 0.006)]))
    parts = [o, sweep(smooth([(0, 0, 0.50), (0.01, 0, 0.78), (0.07, 0, 1.02), (0.20, -0.02, 1.24)], 8), [0.045, 0.036, 0.040, 0.066], bark(), 24), put(leaf(1.10, 0.35, 0.22, 0.45, 0.35), (0.05, -0.02, 0.98), (18, 66, 0))]
    turned(parts, 17, -6, 0)


if __name__ == "__main__": run("orchard")
