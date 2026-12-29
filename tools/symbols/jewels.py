# Jewels: a crown-jewel case, every stone cut from real facet planes and set in gold.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from midnight import *          # the kit: outlines, mouldings, cut stones, reflector cards
import studio, midnight
studio._SYMBOLS.clear()

TAU = 2 * math.pi


def FINE(): return mat("fine_gold", (0.97, 0.61, 0.21), 0.15, 1.0, bump=0.04, bump_scale=4, dark=0.9)
def RUBY(k=1.0): return gem_mat("ruby", (0.86, 0.004, 0.030), 3.3 * k)
def EMERALD(k=1.0): return gem_mat("emerald", (0.02, 0.62, 0.20), 2.5 * k)
def SAPPHIRE(k=1.0): return gem_mat("sapphire", (0.02, 0.11, 0.80), 2.4 * k)
def AMETHYST(k=1.0): return gem_mat("amethyst", (0.52, 0.10, 0.66), 2.0 * k)
def PEARL():
    m = mat("white_pearl", (0.86, 0.80, 0.72), 0.24, 0.15, coat=0.4, sss=0.1, sss_color=(1, 0.8, 0.7)); return m


# ------------------------------------------------------------------ settings
def outward(at, d, up=(0, 0, 1)):
    """A matrix that puts an object's +z along d."""
    z = Vector(d).normalized(); x = Vector(up).cross(z); x = x.normalized() if x.length > 1e-4 else Vector((1, 0, 0)); y = z.cross(x)
    m = Matrix((x, y, z)).transposed().to_4x4(); m.translation = Vector(at); return m


def place(objs, at, d, up=(0, 0, 1)):
    e = group(objs); e.matrix_world = outward(at, d, up); return e


def small_stone(material, r, at, d, gold, stretch=(1, 1), up=(0, 0, 1), grains=4):
    """A little stone in a rubbed-over collet with grains, lying on a curved surface."""
    ring = lathe([(0.86, -0.30), (1.16, -0.30), (1.20, 0.0), (1.17, 0.13), (1.10, 0.17), (1.0, 0.13), (0.93, 0.02)], gold, 48); ring.scale = (r * stretch[0], r * stretch[1], r)
    n, c = {RUBY: ("ruby", (0.75, 0.010, 0.035)), EMERALD: ("emerald", (0.03, 0.50, 0.16)), SAPPHIRE: ("sapphire", (0.03, 0.12, 0.70))}.get(material, ("clear", (0.95, 0.95, 0.95)))
    foil = lathe([(0, -0.17), (0.60, -0.02), (0.98, 0.07)], mat("foil_" + n, c, 0.18, 1.0), 24); foil.scale = ring.scale
    for q in foil.data.polygons: q.use_smooth = False
    s = stone(material() if material is DIAMOND else gem_mat("small_" + n, tuple(v ** 0.7 for v in c), 0.9 / r), r=r, loc=(0, 0, 0.10 * r), rot=(0, 0, 0), stretch=(stretch[0], stretch[1], 0.75), depth=0.16, crown=0.34, table=0.55)
    g = [ring, foil, s]
    if grains: g.append(beads([(1.02 * r * stretch[0] * math.cos(TAU * (k + 0.5) / grains), 1.02 * r * stretch[1] * math.sin(TAU * (k + 0.5) / grains), 0.17 * r) for k in range(grains)], 0.15 * r, gold))
    return place(g, at, d, up)


def along(pts, count, offset=0.0):
    """`count` evenly spaced points round a closed outline, with their outward normals."""
    P = np.array(ccw(pts) + [ccw(pts)[0]]); L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]); out = []
    for k in range(count):
        s = L[-1] * ((k + offset) / count % 1.0); i = min(np.searchsorted(L, s, "right") - 1, len(P) - 2); f = (s - L[i]) / (L[i + 1] - L[i]); q = P[i] + (P[i + 1] - P[i]) * f; t = P[i + 1] - P[i]; t = t / np.linalg.norm(t)
        out.append((tuple(q), (t[1], -t[0])))
    return out


def prong(x, z, nx, nz, gold, size=0.07, reach=0.15, y=-0.12, foot=0.35):
    """A claw for stones that face the camera: up the side of the stone and over its edge."""
    o = [(x + nx * 0.02, foot, z + nz * 0.02), (x + nx * 0.075, foot * 0.3, z + nz * 0.075), (x + nx * 0.07, y * 0.3, z + nz * 0.07), (x + nx * 0.01, y, z + nz * 0.01), (x - nx * reach, y * 1.55, z - nz * reach)]
    return [horn(spline(o, 6), lambda t: (size * (1 - 0.25 * t), size * (0.9 - 0.25 * t)), gold, 16, up=(nx, 0, nz)), ball(size * 0.86, (x - nx * reach, y * 1.5, z - nz * reach), (1, 0.8, 1), gold, 32)]


# ------------------------------------------------------------------ the regalia
def fleur(gold, h=0.42):
    """A fleur-de-lis standing on z = 0, facing -y."""
    k = h / 0.42; g = [horn([(0, -0.012 * math.sin(math.pi * t), h * t) for t in np.linspace(0, 1, 26)], lambda t: (k * (0.022 + 0.066 * max(0, math.sin(math.pi * (max(0, t - 0.18) / 0.82) ** 0.85)) ** 1.3) * (1 if t < 0.97 else 0.4), 0.040 * k * (1.02 - 0.8 * t ** 3)), gold, 20, ridge=0.5)]
    for s in (-1, 1):
        p = spline([(s * 0.012, 0, 0.02), (s * 0.035, 0, 0.12), (s * 0.095, -0.012, 0.215), (s * 0.165, -0.02, 0.215), (s * 0.185, -0.02, 0.150), (s * 0.150, -0.02, 0.125)], 7); p = [tuple(Vector(q) * k) for q in p]
        g.append(horn(p, lambda t: (k * (0.018 + 0.028 * math.sin(math.pi * min(1, t * 1.1)) ** 1.2), 0.032 * k), gold, 18, ridge=0.3))
    g.append(horn([(-0.075 * k, -0.02, 0.115 * k), (0, -0.045 * k, 0.115 * k), (0.075 * k, -0.02, 0.115 * k)], lambda t: (0.021 * k, 0.03 * k), gold, 14)); return g


@symbol("wild", 1.08)
def wild():
    metal_cards(); stone_cards(0.9); G = FINE(); P = PEARL(); parts = []
    vel = mat("velvet", (0.17, 0.002, 0.012), 0.85); q = vel.node_tree.nodes["Principled BSDF"]; q.inputs["Sheen Weight"].default_value = 1.0; q.inputs["Sheen Roughness"].default_value = 0.38; q.inputs["Sheen Tint"].default_value = (0.95, 0.10, 0.13, 1)
    R = 0.95
    parts.append(lathe([(R - 0.07, 0.0), (R + 0.03, 0.0), (R + 0.055, 0.025), (R + 0.03, 0.055), (R + 0.005, 0.06), (R, 0.075), (R, 0.285), (R + 0.005, 0.30), (R + 0.03, 0.305), (R + 0.055, 0.335), (R + 0.03, 0.365), (R - 0.05, 0.37), (R - 0.07, 0.35)], G, 192, smooth=30))
    for z in (0.028, 0.335): parts.append(beads([((R + 0.055) * math.cos(TAU * k / 100), (R + 0.055) * math.sin(TAU * k / 100), z) for k in range(100)], 0.024, G))
    kinds = [(RUBY, 0.105, (1.25, 1)), (DIAMOND, 0.070, (1, 1)), (SAPPHIRE, 0.105, (1.25, 1)), (DIAMOND, 0.070, (1, 1)), (EMERALD, 0.105, (1.25, 1)), (DIAMOND, 0.070, (1, 1))]
    order = [0, 1, 2, 3, 4, 5, 0, 1, 2, 3, 4, 5, 0, 1, 2, 3, 4, 5, 0, 1]
    for k in range(20):
        a = -math.pi / 2 + TAU * k / 20; d = Vector((math.cos(a), math.sin(a), 0)); mk, r, st = kinds[(k if k <= 10 else 20 - k) % 6]
        if d.y < 0.25: parts.append(small_stone(mk, r, tuple(d * (R + 0.012) + Vector((0, 0, 0.18))), tuple(d), G, st))
    # the cap: velvet drawn up in soft folds
    rows = []
    for i in range(41):
        t = i / 40; ph = t * math.pi / 2; r0 = 0.90 * math.cos(ph) ** 0.62 * (1 + 0.05 * math.sin(math.pi * t)); z = 0.30 + 0.70 * math.sin(ph) ** 0.95
        rows.append([(r0 * (1 - 0.045 * abs(math.cos(4 * a)) ** 0.7 * math.sin(math.pi * min(1, t * 1.15)) - 0.012 * math.sin(20 * a + 5 * t)) * math.cos(a), r0 * (1 - 0.045 * abs(math.cos(4 * a)) ** 0.7 * math.sin(math.pi * min(1, t * 1.15)) - 0.012 * math.sin(20 * a + 5 * t)) * math.sin(a), z) for a in [TAU * j / 160 for j in range(160)]])
    parts.append(loft(rows, vel, False, 180))
    # eight half arches with pearls, dipping a little at the middle
    prof = spline([(0.93, 0.34), (1.03, 0.60), (0.99, 0.86), (0.76, 1.08), (0.44, 1.12), (0.16, 1.03), (0.02, 1.0)], 8)
    for k in range(8):
        a = -math.pi / 2 + TAU * (k + 0.5) / 8; d = Vector((math.cos(a), math.sin(a), 0)); e = Vector((0, 0, 1)); s = Vector((-math.sin(a), math.cos(a), 0)); rings = []; pts = []
        for i, (r, z) in enumerate(prof):
            b, c = prof[max(i - 1, 0)], prof[min(i + 1, len(prof) - 1)]; t = (d * (c[0] - b[0]) + e * (c[1] - b[1])).normalized(); n = t.cross(s); n = n if n.dot(d * 0.6 + e * 0.8) > 0 else -n; w = 0.085 * (1 - 0.40 * i / len(prof)); p = d * r + e * z
            rings.append([p + s * w * u + n * h for u, h in ((-1, -0.02), (1, -0.02), (1.08, 0.012), (1, 0.034), (0.80, 0.034), (0.72, 0.012), (-0.72, 0.012), (-0.80, 0.034), (-1, 0.034), (-1.08, 0.012))])
            pts.append((p + n * 0.045, w))
        parts.append(loft(rings, G, True, 30)); L = [0.0]
        for u, v in zip(pts, pts[1:]): L.append(L[-1] + (v[0] - u[0]).length)
        sp, sr = [], []; pos = 0.10
        while pos < L[-1] - 0.10:
            i = max(0, np.searchsorted(L, pos) - 1); f = (pos - L[i]) / (L[i + 1] - L[i]); sp.append(tuple(pts[i][0].lerp(pts[i + 1][0], f))); w = pts[i][1]; sr.append(w * 0.62); pos += w * 1.36
        parts.append(beads(sp, sr, P))
        a -= TAU / 16; d = Vector((math.cos(a), math.sin(a), 0)); parts.append(group(fleur(G, 0.50)))
        parts[-1].matrix_world = Matrix.Translation(d * (R + 0.03) + e * 0.35) @ Matrix.Rotation(a + math.pi / 2, 4, "Z") @ Matrix.Rotation(math.radians(-5), 4, "X")
    parts.append(lathe([(0, 1.0), (0.13, 1.0), (0.15, 1.03), (0.12, 1.06), (0.07, 1.08), (0.07, 1.10), (0, 1.10)], G)); parts.append(ball(0.145, (0, 0, 1.225), material=G)); parts.append(torus(0.146, 0.020, (0, 0, 1.225), (0, 0, 0), G))
    parts.append(lathe([(0, 1.36), (0.05, 1.36), (0.065, 1.385), (0.04, 1.41), (0, 1.41)], G)); parts += [p for p in [place(fleur(G, 0.24), (0, 0, 1.39), (0, 0, 1))]]
    parts[-1].matrix_world = Matrix.Translation((0, 0, 1.39))
    group(parts, rot=(math.radians(13), 0, 0))


@symbol("scatter", 1.03)
def scatter():
    metal_cards(0.95); stone_cards(0.9); G = FINE(); P = PEARL(); R = 0.92; parts = [ball(R, material=mat("orb_gold", (0.95, 0.58, 0.19), 0.24, 1.0, bump=0.10, bump_scale=9, dark=0.85), seg=128)]
    parts.append(lathe([(R - 0.02, -0.165), (R + 0.015, -0.165), (R + 0.05, -0.150), (R + 0.055, -0.125), (R + 0.03, -0.105), (R + 0.022, -0.095), (R + 0.022, 0.095), (R + 0.03, 0.105), (R + 0.055, 0.125), (R + 0.05, 0.150), (R + 0.015, 0.165), (R - 0.02, 0.165)], G, 192, smooth=30))
    for z in (-0.137, 0.137): parts.append(beads([((R + 0.055) * math.cos(TAU * k / 110), (R + 0.055) * math.sin(TAU * k / 110), z) for k in range(110)], 0.021, G))
    kinds = [RUBY, DIAMOND, EMERALD, DIAMOND, SAPPHIRE, DIAMOND]
    for k in range(-5, 6):
        a = -math.pi / 2 + TAU * k / 20; d = Vector((math.cos(a), math.sin(a), 0)); mk = kinds[abs(k) % 6]; big = mk is not DIAMOND
        parts.append(small_stone(mk, 0.088 if big else 0.058, tuple(d * (R + 0.032)), tuple(d), G, (1.2, 1) if big else (1, 1)))
    # the half band over the top
    for turn in (0.0, math.pi / 2):
        X = Vector((math.cos(turn), math.sin(turn), 0)); F = Vector((math.sin(turn), -math.cos(turn), 0)); Z = Vector((0, 0, 1)); rings = []
        for i in range(61):
            t = 0.12 + (math.pi - 0.24) * i / 60; n = F * math.cos(t) + Z * math.sin(t); rings.append([n * (R + h) + X * w for w, h in ((-0.125, -0.02), (-0.125, 0.03), (-0.11, 0.045), (-0.09, 0.03), (-0.082, 0.016), (0.082, 0.016), (0.09, 0.03), (0.11, 0.045), (0.125, 0.03), (0.125, -0.02))])
        parts.append(loft(rings, G, True, 30))
        for i, t in enumerate(np.linspace(0.345, 1.24, 5) if turn == 0 else ([*np.linspace(0.345, 1.24, 5)] + [math.pi - q for q in np.linspace(0.345, 1.24, 5)])):
            n = F * math.cos(t) + Z * math.sin(t); mk = (DIAMOND, SAPPHIRE, DIAMOND, RUBY, DIAMOND)[i % 5]; parts.append(small_stone(mk, 0.054 if mk is DIAMOND else 0.070, tuple(n * (R + 0.024)), tuple(n), G, up=tuple(X)))
    # applied scrollwork in the open fields
    wires, dots = [], []
    for s in (-1, 1):
        for low in (1, -1):
            def on(u, v): th = -math.pi / 2 + s * u; return tuple(Vector((math.cos(v) * math.cos(th), math.cos(v) * math.sin(th), low * math.sin(v))) * (R + 0.008))
            def curl(cx, cz, r, f, st, turns=1.35): return [on(cx + r * (1 - 0.86 * t) * math.cos(st + f * TAU * turns * t), cz + r * (1 - 0.86 * t) * math.sin(st + f * TAU * turns * t)) for t in np.linspace(0, 1, 34)]
            shift = 0.0 if low == 1 else -0.16
            stem = [on(u + shift, v) for u, v in spline([(0.24, 0.27), (0.42, 0.25), (0.62, 0.30), (0.78, 0.44)], 6)]
            wires += [stem, curl(0.42 + shift, 0.50, 0.165, 1, -1.5), curl(0.72 + shift, 0.62, 0.150, -1, -1.2), curl(1.00 + shift, 0.36, 0.125, 1, 3.4), curl(0.40 + shift, 0.80, 0.11, -1, -1.4)]
            dots += [on(0.42 + shift, 0.50), on(0.72 + shift, 0.62), on(1.0 + shift, 0.36), on(0.40 + shift, 0.80), on(0.575 + shift, 0.42), on(0.86 + shift, 0.50)]
            if low == -1:
                wires += [curl(0.0, 0.42, 0.13, 1, 0), ]; dots += [on(0.0, 0.42)]
    parts.append(threads(wires, 0.0175, G, 3)); parts.append(beads(dots, 0.036, G))
    # finial: a collar, a ball and a star with a stone at its heart
    parts.append(lathe([(0, R), (0.20, R), (0.225, R + 0.03), (0.19, R + 0.065), (0.11, R + 0.085), (0.075, R + 0.13), (0.085, R + 0.15), (0.0, R + 0.16)], G)); parts.append(beads([(0.215 * math.cos(TAU * k / 22), 0.215 * math.sin(TAU * k / 22), R + 0.062) for k in range(22)], 0.024, P))
    pts = star(0.30, 0.145, 6); bm = bmesh.new(); c = bm.verts.new((0, -0.10, 0)); bk = bm.verts.new((0, 0.10, 0)); ring = [bm.verts.new((x, 0, z)) for x, z in pts]
    for k in range(12): bm.faces.new((c, ring[k], ring[(k + 1) % 12])); bm.faces.new((bk, ring[k], ring[(k + 1) % 12]))
    o = studio._finish(bm, G, None); soften(o, 0.012, 3); s = small_stone(RUBY, 0.080, (0, -0.075, 0), (0, -1, 0), G); parts.append(group([o, s], (0, 0, R + 0.41), (math.radians(-10), 0, 0)))
    group(parts, rot=(math.radians(13), 0, math.radians(0)))


@symbol("high1", 0.96)
def high1():
    stone_cards(1.05, back=0.25)
    o = stone(DIAMOND(), r=1.0, rot=(0, 0, 0), crown=0.33, table=0.55)
    o.rotation_euler = (Matrix.Rotation(math.radians(8), 3, "Y") @ Matrix.Rotation(math.radians(56), 3, "X") @ Matrix.Rotation(math.radians(11), 3, "Z")).to_euler()


@symbol("high2", 0.98)
def high2():
    metal_cards(); stone_cards(1.1, back=1.3); G = FINE(); st = (1.0, 0.80); g = []
    g.append(stone(RUBY(), r=1.0, stretch=(1, 0.80, 0.90), depth=0.92, table=0.53))
    for prof in ([(0.93, 0.10), (1.03, 0.06), (1.075, 0.0), (1.06, -0.045), (1.01, -0.03), (0.985, 0.05)], [(0.70, -0.42), (0.80, -0.44), (0.84, -0.40), (0.80, -0.36), (0.70, -0.36)]):
        o = lathe(prof, G, 160, rot=(math.pi / 2, 0, 0), smooth=40); o.scale = (1, 0.80 * 1.0, 1); g.append(o)
    el = [(1.085 * math.cos(a), 0.88 * math.sin(a)) for a in np.linspace(0, TAU, 240, endpoint=False)]
    g.append(mould(inset(el, -0.085), [(0.0, -0.34), (-0.01, -0.02)] + half_round(0.135, 0.075, 0.0)[1:] + [(0.15, -0.06)], G, smooth=35)); g.append(beads([(x, -0.095, z) for (x, z), _ in along(inset(el, -0.016), 62)], 0.046, G))
    g.append(mould(el, [(0.045, -0.03), (0.075, -0.045), (0.110, -0.075), (0.115, -0.30)], G, smooth=35))
    o2 = [(math.cos(a), 0.80 * math.sin(a)) for a in np.linspace(0, TAU, 240, endpoint=False)]
    for (x, z), (nx, nz) in along(o2, 8, 0.5): g += prong(x, z, nx, nz, G, 0.072, 0.13, -0.13)
    group(g, rot=(math.radians(7), 0, math.radians(-13))); keep_stones_clear()


@symbol("high3", 0.98)
def high3():
    metal_cards(); stone_cards(1.1, back=1.3); G = FINE(); W, H, C = 1.0, 0.80, 0.30; g = []
    sides = [((1, 0), W), ((0, 1), H), ((-1, 0), W), ((0, -1), H)] + [((sx * 0.7071, sz * 0.7071), (W + H - C) * 0.7071) for sx in (1, -1) for sz in (1, -1)]
    crown = [(0.0, 0.02), (0.085, 0.115), (0.185, 0.195), (0.300, 0.250)]; pav = [(0.0, -0.02), (0.20, -0.27), (0.42, -0.48), (0.78, -0.72)]; planes = [((0, 0, 1), 0.250)]
    for (nx, ny), d in sides:
        planes.append(((nx, ny, 0), d))
        for (o0, z0), (o1, z1) in zip(crown, crown[1:]): n = Vector((nx * (z1 - z0), ny * (z1 - z0), o1 - o0)).normalized(); planes.append((n, n.dot(Vector((nx * (d - o0), ny * (d - o0), z0)))))
        for (o0, z0), (o1, z1) in zip(pav, pav[1:]): n = Vector((nx * (z0 - z1), ny * (z0 - z1), -(o1 - o0))).normalized(); planes.append((n, n.dot(Vector((nx * (d - o0), ny * (d - o0), z0)))))
    g.append(studio_stone(planes, EMERALD()))
    oc = ccw([(W, H - C), (W - C, H), (-W + C, H), (-W, H - C), (-W, -H + C), (-W + C, -H), (W - C, -H), (W, -H + C)])
    g.append(beads([(x, -0.062, z) for (x, z), _ in along(inset(oc, -0.105), 84)], 0.022, G))
    g.append(mould(inset(oc, -0.17), [(0.0, -0.36), (0, -0.02), (0.012, 0.03), (0.05, 0.065), (0.10, 0.065), (0.125, 0.04), (0.135, -0.03), (0.16, -0.05)], G, smooth=25)); g.append(mould(inset(oc, -0.040), [(0.0, -0.05), (0.0, 0.045), (0.02, 0.065), (0.05, 0.06), (0.065, 0.02)], G, smooth=25))
    for sx in (1, -1):
        for sz in (1, -1):
            for f in (0.22, 0.78): x, z = sx * (W - C * f), sz * (H - C * (1 - f)); g += prong(x, z, sx * 0.7071, sz * 0.7071, G, 0.062, 0.12, -0.13)
    group(g, rot=(math.radians(-13), 0, math.radians(13))); keep_stones_clear()


def studio_stone(planes, material): return midnight._solid(planes, material, (0, 0, 0), (math.pi / 2, 0, 0), (1, 1, 1))


@symbol("high4", 0.98)
def high4():
    metal_cards(); stone_cards(1.15, back=1.5); G = FINE(); g = []; W, H, p = 0.80, 0.72, 2.75
    def shape(a): c, s = math.cos(a), math.sin(a); r = (abs(c) ** p + abs(s) ** p) ** (-1 / p); return (W * r * c, H * r * s)
    g.append(stone(SAPPHIRE(1.15), shape, crown=0.25, depth=0.76, table=0.55)); line = [shape(a) for a in np.linspace(0, TAU, 240, endpoint=False)]
    g.append(mould(inset(line, -0.055), [(0.0, -0.06), (0.0, 0.03), (0.018, 0.05), (0.045, 0.045), (0.065, 0.0)], G))
    g.append(mould(inset(line, -0.345), [(0.0, -0.30), (0.0, -0.02), (0.012, 0.012), (0.035, 0.018), (0.05, 0.0), (0.055, -0.05), (0.06, -0.14), (0.29, -0.14)], G))
    mid = inset(line, -0.200); D = DIAMOND(); n = 22; length = sum(math.dist(a, b) for a, b in zip(mid, mid[1:] + mid[:1])); r = length / n / 2 * 0.955
    for (x, z), (nx, nz) in along(mid, n, 0.5): g.append(stone(D, r=r, loc=(x, 0.0, z), rot=(math.pi / 2 - 0.10, math.atan2(nx, nz), 0.05), crown=0.32, depth=0.86))
    tips = []
    for (x, z), (nx, nz) in along(mid, n, 0.0): tips += [(x + nx * r * 0.72, -0.045, z + nz * r * 0.72), (x - nx * r * 0.72, -0.045, z - nz * r * 0.72)]
    g.append(beads(tips, 0.036, G)); g.append(beads([(x, 0.05, z) for (x, z), _ in along(inset(line, -0.355), 84)], 0.030, G))
    for a in (45, 135, 225, 315):
        q = math.radians(a); x, z = shape(q); d = Vector((math.cos(q), math.sin(q))); g += prong(x, z, d.x, d.y, G, 0.055, 0.13, -0.12)
    group(g, rot=(math.radians(6), 0, math.radians(-13))); keep_stones_clear()


@symbol("high5", 0.98)
def high5():
    metal_cards(); stone_cards(1.15, back=1.5); G = FINE(); g = []
    half = bez((0, 1.12), (0.20, 0.86), (0.76, 0.42), (0.80, -0.16), 60) + bez((0.80, -0.16), (0.80, -0.62), (0.44, -0.92), (0, -0.92), 60) + [(0, -0.92)]
    line = half + [(-x, z) for x, z in half[-2:0:-1]]; A = np.array([math.atan2(z, x) for x, z in line]); L = np.hypot(*np.array(line).T); o = np.argsort(A); A, L = A[o], L[o]
    def shape(a): r = float(np.interp((a + math.pi) % TAU - math.pi, A, L, period=TAU)); return (r * math.cos(a), r * math.sin(a))
    g.append(stone(AMETHYST(), shape, crown=0.25, depth=0.82, table=0.53)); line = ccw(resample(line, 0.03))
    g.append(mould(inset(line, -0.120), [(0.0, -0.32), (0.0, -0.02), (0.012, 0.03), (0.04, 0.055), (0.075, 0.05), (0.10, 0.02), (0.125, -0.04), (0.14, -0.05)], G, smooth=35))
    g.append(beads([(x, 0.035, z) for (x, z), _ in along(inset(line, -0.128), 78)], 0.034, G))
    P = along(line, 200)
    for k in (28, 66, 134, 172): (x, z), (nx, nz) = min(P, key=lambda q: abs(((math.atan2(q[0][1], q[0][0]) - {28: math.radians(18), 66: math.radians(-48), 134: math.radians(228), 172: math.radians(162)}[k] + math.pi) % TAU) - math.pi)); g += prong(x, z, nx, nz, G, 0.060, 0.13, -0.12)
    g += prong(0, 1.10, 0, 1, G, 0.075, 0.20, -0.10)       # the point of the pear gets its own claw
    g.append(small_stone(DIAMOND, 0.115, (0, -0.05, 1.345), (0, -1, 0), G)); g.append(ball(0.105, (0, 0.05, 1.345), material=G))
    rings = []          # the bail: a tapered loop the chain runs through
    for i in range(49):
        a = TAU * i / 48; c = Vector((0, 0.17 * math.cos(a), 1.66 + 0.20 * math.sin(a))); n = Vector((0, math.cos(a), math.sin(a) * 1.15)).normalized(); w = 0.075 + 0.055 * (0.5 + 0.5 * math.sin(a)); rings.append([c + Vector((w * u, 0, 0)) + n * h for u, h in ((-1, -0.02), (-1.05, 0.0), (-0.95, 0.025), (-0.5, 0.042), (0, 0.048), (0.5, 0.042), (0.95, 0.025), (1.05, 0.0), (1, -0.02))])
    g.append(loft(rings[:-1], G, False, 50, closed=True))
    group(g, rot=(math.radians(-10), 0, math.radians(14))); keep_stones_clear()


if __name__ == "__main__": run("jewels")
