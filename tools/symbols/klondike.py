# Slot symbols, theme "klondike": the 1897 gold rush. Raw gold, iron, worn wood, rope, brass.
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pharaoh import *      # the kit
from studio import *       # after it, for the real @symbol


def RAW(): return surf("raw_gold", (1.0, 0.67, 0.22), 0.30, 1.0, grime=(0.40, 0.18, 0.04), ao=0.07, ao_range=(0.35, 0.95), rough_var=0.10, bumps=[("noise", 9, 0.016)])
def PEBBLE(): return surf("gold_pebble", (1.0, 0.63, 0.18), 0.27, 1.0, grime=(0.34, 0.14, 0.02), ao=0.05, rough_var=0.06, bumps=[("noise", 2.6, 0.05)])
def BR(): return surf("miners_brass", (0.90, 0.62, 0.25), 0.27, 1.0, grime=(0.22, 0.12, 0.04), ao=0.07, rough_var=0.09, mottle=[((0.62, 0.38, 0.14), 4, 0.55, 0.8)], bumps=[("noise", 6, 0.006)])
def IRONWORK(): return surf("ironwork", (0.17, 0.16, 0.155), 0.46, 0.85, grime=(0.05, 0.025, 0.012), ao=0.07, edge=(0.48, 0.46, 0.43), edge_size=0.022,
                            mottle=[((0.20, 0.085, 0.035), 5, 0.52, 0.72)], rough_var=0.1, bumps=[("noise", 10, 0.018), ("noise", 45, 0.006)])
def STEELWORK(): return surf("steelwork", (0.50, 0.49, 0.47), 0.36, 1.0, grime=(0.12, 0.06, 0.03), ao=0.06, edge=(0.85, 0.84, 0.80), edge_size=0.02,
                             mottle=[((0.24, 0.20, 0.17), 3, 0.48, 0.75), ((0.26, 0.10, 0.04), 7, 0.64, 0.80)], rough_var=0.1, bumps=[("noise", 12, 0.010)])
def TIMBER(name="timber", c=(0.30, 0.155, 0.065), light=(0.46, 0.27, 0.13)):
    return surf(name, c, 0.62, coat=0.08, grime=(0.05, 0.022, 0.008), ao=0.05, edge=mixc(light, (0.7, 0.5, 0.3), 0.4), edge_size=0.02,
                mottle=[(light, 9, 0.42, 0.62, "grain"), ((0.08, 0.036, 0.014), 26, 0.58, 0.72, "grain")], bumps=[("grain", 24, 0.02), ("noise", 6, 0.01)])
def HEMP(): return surf("hemp", (0.50, 0.33, 0.16), 0.85, grime=(0.13, 0.065, 0.02), ao=0.05, mottle=[((0.66, 0.48, 0.27), 9, 0.4, 0.7)], bumps=[("noise", 60, 0.012)], sheen=0.3)


def _rough_lump(seed, size=(1, 1, 1), voxel=0.05, parts=8, rough=1.0):
    """A water-worn piece of native gold, about 1 unit in radius."""
    r = random.Random(seed); balls = [ball(0.62, seg=32)]
    for _ in range(parts):
        d = Vector((r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1))).normalized() * r.uniform(0.35, 0.62)
        balls.append(ball(r.uniform(0.26, 0.46), d, (r.uniform(0.8, 1.3), r.uniform(0.8, 1.2), r.uniform(0.7, 1.1)), seg=24))
    o = blend(balls, voxel, 4); o.data.transform(Matrix.Diagonal((*size, 1))); o.data.update(); off = Vector((seed * 3.7, seed * 1.3, 0))
    def f(p, n):
        q = p + off; pit = noise.voronoi(q * 2.6)[0][0]; return rough * (0.16 * fbm(q, 3, 1.7) + 0.07 * fbm(q, 4, 5.5) - 0.10 * (1 - smoothstep(0.02, 0.42, pit)))
    return push(o, f)


@symbol("wild", 0.94)
def nugget(seed=3):
    o = _rough_lump(seed, (1.36, 0.85, 1.0), 0.015, 12, 0.0); off = Vector((seed * 1.9, 0, seed * 0.7))
    def f(p, n):
        q = p + off; d, _ = noise.voronoi(q * 2.0); e, _ = noise.voronoi(q * 4.6); g, _ = noise.voronoi(q * 10)
        fold = 1 - abs(noise.noise(q * 1.7)) * 3.4
        return (0.13 * fbm(q, 3, 1.6) - 0.045 * smoothstep(0.5, 1.0, fold) - 0.06 * (1 - smoothstep(0.04, 0.40, d[0])) - 0.050 * (1 - smoothstep(0.05, 0.36, e[0]))
                - 0.020 * (1 - smoothstep(0.05, 0.40, g[0])) * smoothstep(-0.1, 0.25, noise.noise(q * 1.3)) + 0.030 * fbm(q, 3, 6))
    push(o, f); sm = o.modifiers.new("s", "SMOOTH"); sm.factor = 0.5; sm.iterations = 2
    o.data.materials.append(RAW()); turned([o], 0, -6, 20)


@symbol("scatter", 0.95)
def dynamite():
    R, H = 0.30, 1.95; parts = []
    paper = surf("waxed_paper", (0.30, 0.016, 0.009), 0.42, coat=0.25, coat_rough=0.3, grime=(0.13, 0.012, 0.006), ao=0.06, mottle=[((0.40, 0.035, 0.016), 4, 0.42, 0.75), ((0.17, 0.012, 0.007), 9, 0.6, 0.85)],
                 edge=(0.50, 0.12, 0.06), edge_size=0.012, bumps=[("noise", 5, 0.035), ("grain", 14, 0.012)])
    centres = [(-0.305, -0.17), (0.305, -0.17), (0.0, 0.355)]; heights = [0.0, 0.06, 0.02]
    for (cx, cy), dz in zip(centres, heights):
        e = [(0.0, -0.055), (0.05, -0.05), (0.13, -0.012), (0.22, 0.0), (0.275, -0.016), (R, -0.055), (R, -0.10)]
        side = [(R + 0.003 * math.sin(i * 2.1), H / 2 - 0.10 - (H - 0.2) * i / 60) for i in range(61)]
        prof = [(x, H / 2 + z) for x, z in e] + side + [(x, -H / 2 - z) for x, z in e[::-1]]
        o = lathe(prof, paper, 180, smooth=60)
        def f(p, ph=cx * 9):
            r = math.hypot(p.x, p.y); a = math.atan2(p.y, p.x) + ph; end = smoothstep(H / 2 - 0.05, H / 2, abs(p.z) + 0.01) * smoothstep(0.03, 0.12, r)
            p.z += math.copysign(0.016 * end * math.cos(a * 13 + 5 * r), p.z)
            if r > R - 0.01:                                             # the paper's wound seam, and a few dents
                seam = ((a + p.z * 1.9) / (2 * math.pi)) % 1.0; k = 1 + (0.030 * smoothstep(0.0, 0.05, seam) * (1 - seam)) + 0.018 * fbm(p + Vector((ph, 0, 0)), 2, 2.4); p.x *= k; p.y *= k
            return p
        bend(o, f); o.location = (cx, cy, dz); parts.append(o)
    hemp = HEMP()
    def hull(rr, n=160):
        out = []
        for i in range(n):
            a = 2 * math.pi * i / n; d = Vector((math.cos(a), math.sin(a))); c = max(centres, key=lambda q: q[0] * d.x + q[1] * d.y); out.append(Vector((c[0] + d.x * rr, c[1] + d.y * rr)))
        return out
    h = hull(R + 0.058)
    for z0 in (0.40, -0.52):
        turns = 3; line = []
        for t in range(turns): line += [(p.x, p.y, z0 + 0.105 * (t + i / len(h)) - 0.15) for i, p in enumerate(h)]
        parts += rope(line, 0.054, 0.36, hemp)
    # the knot, front and centre of the upper lashing
    k = Vector((0.02, -0.56, 0.41))
    for pts in ([(-0.16, 0.05, -0.13), (-0.12, -0.08, 0.02), (0.02, -0.12, 0.08), (0.15, -0.05, 0.0), (0.10, 0.02, -0.12), (-0.04, -0.06, -0.12), (-0.10, -0.12, 0.05), (0.02, -0.06, 0.17)],
                [(0.14, 0.05, 0.13), (0.11, -0.09, 0.02), (0.0, -0.15, -0.05), (-0.13, -0.09, 0.0), (-0.17, -0.05, -0.14), (-0.22, -0.10, -0.34), (-0.17, -0.12, -0.55)],
                [(0.02, 0.0, 0.0), (0.08, -0.12, -0.08), (0.17, -0.10, -0.20), (0.20, -0.09, -0.38), (0.30, -0.10, -0.50)]):
        parts += rope([k + Vector(p) for p in smooth(pts, 10)], 0.052, 0.34, hemp)
    cord = surf("fuse_cord", (0.52, 0.42, 0.28), 0.9, grime=(0.12, 0.07, 0.03), ao=0.03, bumps=[("noise", 50, 0.02)])
    fuse = smooth([(-0.305, -0.17, 0.90), (-0.30, -0.18, 1.12), (-0.18, -0.24, 1.36), (0.12, -0.32, 1.48), (0.42, -0.36, 1.36), (0.50, -0.38, 1.14), (0.66, -0.40, 1.02), (0.88, -0.40, 1.12), (0.98, -0.40, 1.34)], 14)
    parts += rope(fuse, 0.040, 0.16, cord, 4); parts.append(sweep(fuse[-9:], [0.043, 0.050, 0.020], surf("char", (0.012, 0.010, 0.009), 0.95, bumps=[("noise", 40, 0.03)]), 16))
    turned(parts, 24, -24, 10)


def _pan_height(r): return 0.50 * (1 - smoothstep(0.0, 1.05, r)) + 0.10


@symbol("high1", 0.96)
def gold_pan():
    rnd = random.Random(3); t = 0.02
    pan = lathe([(0, 0), (0.86, 0), (0.90, 0.015)] + [(0.90 + 0.52 * i / 24, 0.015 + 0.40 * i / 24) for i in range(1, 25)] + [(1.42 - 0.52 * i / 24, 0.415 + t - 0.40 * i / 24) for i in range(25)] + [(0.86, t * 1.6), (0, t * 1.6)],
                surf("pan_steel", (0.36, 0.35, 0.34), 0.38, 1.0, grime=(0.09, 0.05, 0.025), ao=0.10, mottle=[((0.17, 0.15, 0.14), 2.5, 0.45, 0.7), ((0.28, 0.12, 0.05), 5, 0.60, 0.78)], rough_var=0.1, edge=(0.75, 0.73, 0.70), edge_size=0.015, bumps=[("noise", 4, 0.02), ("noise", 30, 0.004)]), 200)
    def riffle(p):
        r = math.hypot(p.x, p.y); a = math.degrees(math.atan2(p.y, p.x)); on = smoothstep(8, 22, a) * (1 - smoothstep(158, 172, a))
        if 0.93 < r < 1.40: p.z += 0.035 * on * max(0, math.sin((r - 0.95) / 0.42 * math.pi * 4)) ** 2 * (1 if r < 1.37 else 0)
        return p
    bend(pan, riffle); rim = torus(1.42, 0.032, (0, 0, 0.425), (0, 0, 0), STEELWORK(), 160); parts = [pan, rim]
    raw = RAW(); bed = lathe([(1.0 * i / 60, _pan_height(i / 60)) for i in range(61)] + [(1.02, 0.05)], raw, 160); push(bed, lambda p, n: 0.05 * fbm(p, 4, 9)); parts.append(bed)
    kinds = [_rough_lump(s, (rnd.uniform(0.9, 1.35), rnd.uniform(0.75, 1.1), rnd.uniform(0.6, 0.9)), 0.055, 6, 0.55) for s in range(21, 28)]
    for o in kinds: o.data.materials.append(PEBBLE())
    spots = []; tries = 0
    while len(spots) < 125 and tries < 9000:
        tries += 1; r = 1.04 * math.sqrt(rnd.random()); a = rnd.uniform(0, 2 * math.pi); s = rnd.uniform(0.075, 0.13) if len(spots) > 34 else rnd.uniform(0.17, 0.27)
        c = Vector((r * math.cos(a), r * math.sin(a), _pan_height(r) + s * 0.25))
        if all((c - q).length > (s + u) * 0.74 for q, u in spots): spots.append((c, s))
    for i, k in enumerate(kinds): parts += copies(k, [(c, (rnd.uniform(-0.6, 0.6), rnd.uniform(-0.6, 0.6), rnd.uniform(0, 6.28)), s) for c, s in spots[i::len(kinds)]])
    for k in range(3):
        g = _rough_lump(41 + k, (1.2, 1.0, 0.75), 0.09, 5, 0.5); g.data.materials.append(PEBBLE()); grit = []
        for _ in range(170):
            r = 1.03 * math.sqrt(rnd.random()); a = rnd.uniform(0, 6.28); s = rnd.uniform(0.035, 0.085)
            grit.append(((r * math.cos(a), r * math.sin(a), _pan_height(r) + s * 0.45), (rnd.uniform(-1, 1), rnd.uniform(-1, 1), a * 3), s))
        parts += copies(g, grit)
    turned(parts, 50, 0, 0)


@symbol("high2", 0.96)
def lantern():
    br = BR(); parts = []; Z = (0, 0, 0)
    lathe([(0, -1.30), (0.62, -1.30), (0.70, -1.27), (0.72, -1.22), (0.70, -1.18), (0.68, -1.15), (0.70, -1.10), (0.70, -0.92), (0.66, -0.86), (0.60, -0.83), (0.44, -0.76), (0.34, -0.72), (0.33, -0.66), (0.0, -0.66)], br)      # oil tank
    lathe([(0.10, 0), (0.12, 0.0), (0.13, 0.03), (0.13, 0.08), (0.11, 0.10), (0.0, 0.11)], br, 48, (0.33, -0.40, -0.83), (math.radians(18), math.radians(14), 0))                                                                       # filler cap
    copies(cylinder(0.012, 0.075, material=br, seg=10), [Matrix.Rotation(2 * math.pi * i / 22, 3, "Z") @ Vector((0.128, 0, 0)) + Vector((0.345, -0.413, -0.785)) for i in range(22)])
    lathe([(0.30, -0.66), (0.42, -0.62), (0.47, -0.56), (0.47, -0.50), (0.44, -0.48), (0.40, -0.49), (0, -0.52)], br)                                                                                            # gallery
    lathe([(0.20, -0.52), (0.21, -0.42), (0.17, -0.32), (0.08, -0.25), (0.06, -0.25), (0.06, -0.30), (0, -0.30)], br, 64); cube((0.085, 0.03, 0.12), (0, 0, -0.22), material=surf("wick", (0.75, 0.68, 0.52), 0.95, bumps=[("noise", 30, 0.03)], mottle=[((0.05, 0.04, 0.03), 7, 0.5, 0.6)]))
    cylinder(0.018, 0.42, (0.30, -0.12, -0.57), (0, math.pi / 2, -0.4), br); lathe([(0, 0), (0.06, 0), (0.075, 0.012), (0.075, 0.035), (0.06, 0.047), (0, 0.047)], br, 40, (0.49, -0.20, -0.57), (0, math.pi / 2, -0.4))                # wick wheel
    glass = smooth([(0.36, -0.50), (0.41, -0.42), (0.505, -0.16), (0.50, 0.12), (0.40, 0.38), (0.33, 0.52), (0.33, 0.60)], 10)
    lathe([tuple(p) for p in glass], thin_glass("lamp_glass", (0.96, 0.90, 0.78), 0.10, (0.95, 0.80, 0.55)), 128)
    lathe([(0.34, 0.54), (0.40, 0.55), (0.43, 0.59), (0.43, 0.66), (0.38, 0.70), (0.33, 0.74), (0.33, 0.92), (0.36, 0.95), (0.44, 0.96), (0.50, 0.93), (0.52, 0.95), (0.47, 1.03), (0.33, 1.12), (0.20, 1.17), (0.18, 1.23), (0.10, 1.27), (0, 1.28)], br)
    copies(ball(0.042, material=surf("vent", (0.01, 0.008, 0.006), 0.9), seg=20), [((0.323 * math.sin(a), -0.323 * math.cos(a), 0.83), (0, 0, a), (1, 0.4, 1.35)) for a in (2 * math.pi * i / 14 for i in range(14))])
    for s in (1, -1):       # the two air tubes, and the brace they clip to
        sweep(smooth([(0.40 * s, 0, 0.82), (0.58 * s, 0, 0.84), (0.72 * s, 0, 0.74), (0.77 * s, 0, 0.50), (0.78 * s, 0, 0.0), (0.77 * s, 0, -0.55), (0.72 * s, 0, -0.82), (0.58 * s, 0, -0.95)], 12), [0.085, 0.085], br, 32)
        for z in (0.48, -0.52): torus(0.088, 0.020, (0.772 * s, 0, z), Z, br, 40, 12)
        cylinder(0.055, 0.05, (0.875 * s, 0, 0.42), (0, math.pi / 2, 0), br, bevel=0.012)
    # wire guard round the glass
    for z, r in ((-0.28, 0.505), (0.22, 0.50)): torus(r, 0.016, (0, 0, z), Z, br, 96, 12)
    for a in (-0.62, 0.62, math.pi - 0.62, math.pi + 0.62):
        wire([(1.045 * p.x * math.sin(a), -1.045 * p.x * math.cos(a), p.y) for p in glass], 0.016, br, False)
    bail = [(0.90 * math.cos(a), -0.02 - 0.10 * math.sin(a), 0.42 + 0.98 * math.sin(a) ** 0.8) for a in (math.pi * i / 60 for i in range(61))]; sweep(bail, [0.022, 0.022], STEELWORK(), 16)
    sweep(bail[23:38], [0.045, 0.062, 0.066, 0.062, 0.045], TIMBER("grip", (0.16, 0.06, 0.02), (0.28, 0.12, 0.045)), 24)
    top = list(bpy.context.scene.objects); turned([o for o in top if o.type == "MESH"], 7, 0, 14)


def _shaft(length, radii, m):
    o = lathe([(0, 0)] + [(lerp_list(radii, i / 40), length * i / 40) for i in range(41)] + [(0, length)], m, 40); push(o, lambda p, n: 0.012 * fbm(p, 2, 2.2)); return o


@symbol("high3", 0.96)
def pick_and_shovel():
    ash = TIMBER("ash", (0.24, 0.115, 0.042), (0.40, 0.22, 0.095)); st, ir = STEELWORK(), IRONWORK()
    # shovel, blade up (local z runs along the shaft)
    out = smooth([(-0.13, 0.0), (-0.42, 0.04), (-0.47, 0.30), (-0.44, 0.70), (-0.27, 1.02), (0, 1.20), (0.27, 1.02), (0.44, 0.70), (0.47, 0.30), (0.42, 0.04), (0.13, 0.0)], 8, True)
    blade = pillow(out, 0.05, None, st, 0, step=0.03, skirt=0.035, shape=lambda x, z, d: 0.02 * min(d / 0.02, 1) - 0.17 * (1 - (x / 0.47) ** 2) * smoothstep(-0.1, 0.45, z) * (1 - 0.5 * smoothstep(0.5, 1.25, z)) + 0.10 * math.exp(-(x / 0.085) ** 2) * (1 - smoothstep(0.15, 0.62, z)))
    lip = [wire([(-0.40, 0.045), (-0.14, 0.02)], 0.035, st, False, -0.02), wire([(0.40, 0.045), (0.14, 0.02)], 0.035, st, False, -0.02)]
    socket = lathe([(0.106, -0.48), (0.12, -0.47), (0.12, -0.10), (0.11, 0.10), (0.05, 0.30), (0.0, 0.36)], st, 48)
    rivets = copies(ball(0.028, material=ir, seg=16), [(0.0, -0.12, -0.36), (0.0, -0.12, -0.16)])
    sh = _shaft(1.72, [0.098, 0.094, 0.096, 0.102], ash); sh.location.z = -1.95
    grip = [sweep(smooth([(0, 0, -1.90), (0.02 * s, 0, -2.00), (0.16 * s, 0, -2.12), (0.21 * s, 0, -2.34)], 8), [0.095, 0.072, 0.056, 0.060], st, 24) for s in (1, -1)]
    grip.append(cylinder(0.074, 0.40, (0, 0, -2.32), (0, math.pi / 2, 0), ash, bevel=0.02))
    shovel = group([blade, *lip, socket, *rivets, sh, *grip]); shovel.location = (-0.50, 0.12, 0.42); shovel.rotation_euler = (0, math.radians(-38), 0)
    # pick
    arc = smooth([(-1.06, 0, -0.34), (-0.78, 0, -0.10), (-0.40, 0, 0.075), (0, 0, 0.13), (0.40, 0, 0.075), (0.78, 0, -0.10), (1.06, 0, -0.34)], 14)
    head = sweep(arc, [0.012, 0.075, 0.115, 0.15, 0.115, 0.080, 0.040], ir, 8, flat=0.8); head.data.set_sharp_from_angle(angle=math.radians(20)); soften(head, 0.012, 3)
    tips = [sweep(arc[:17], [0.016, 0.055, 0.084], st, 8, flat=0.82), sweep(arc[-17:], [0.086, 0.070, 0.044], st, 8, flat=0.82)]
    for t in tips: t.data.set_sharp_from_angle(angle=math.radians(20))
    eye = [lathe([(0.10, -0.20), (0.15, -0.18), (0.175, 0.0), (0.175, 0.20), (0.155, 0.26), (0.10, 0.27)], ir, 48)]; eye[0].scale = (1.05, 1.0, 1)
    sp = _shaft(2.62, [0.112, 0.102, 0.096, 0.100, 0.108, 0.135], ash); sp.location.z = -2.30
    pick = group([head, *tips, *eye, sp]); pick.location = (0.62, -0.18, 0.86); pick.rotation_euler = (0, math.radians(38), 0)


@symbol("high4", 0.96)
def ore_cart():
    rnd = random.Random(8); parts = []; ir = IRONWORK(); L, D, H = 1.05, 0.66, 0.92; flare = 0.13
    woods = [TIMBER(f"plank{i}", mixc((0.125, 0.056, 0.022), (0.21, 0.105, 0.045), i / 3), mixc((0.24, 0.125, 0.055), (0.36, 0.21, 0.105), i / 3)) for i in range(4)]
    def plank(length, w, t, place):
        o = cube((w, t, length), bevel=0.014, material=woods[rnd.randrange(4)]); me = baked(o); off = rnd.uniform(-5, 5)
        me.transform(Matrix.Translation((0, 0, off))); o = add(me, None, 40); push(o, lambda p, n: 0.006 * fbm(p, 2, 5)); o.data.transform(Matrix.Translation((0, 0, -off))); o.matrix_world = place; parts.append(o)
    rows = 4; ph = H / rows; tilt = math.atan(flare / H)
    for k in range(rows):
        z = ph * (k + 0.5); e = flare * z / H; ln, dp = L + e, D + e
        for s in (1, -1):
            plank(2 * ln, ph - 0.012, 0.07, Matrix.Translation((0, s * dp, z)) @ Matrix.Rotation(s * -tilt, 4, "X") @ Matrix.Rotation(math.pi / 2, 4, "Y"))
            plank(2 * dp, ph - 0.012, 0.07, Matrix.Translation((s * ln, 0, z)) @ Matrix.Rotation(s * tilt, 4, "Y") @ Matrix.Rotation(math.pi / 2, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    def strap(p0, p1, w, n_out, k=4):          # an iron strap between two points, with rivets
        a, b = Vector(p0), Vector(p1); zz = (b - a).normalized(); yy = -(Vector(n_out) - zz * zz.dot(Vector(n_out))).normalized(); xx = yy.cross(zz)
        o = cube((w, 0.028, (b - a).length), material=ir, bevel=0.010); o.matrix_world = Matrix.Translation((a + b) / 2) @ Matrix((xx, yy, zz)).transposed().to_4x4(); parts.append(o)
        parts.extend(copies(ball(0.034, material=ir, seg=20), [a.lerp(b, (i + 0.5) / k) - yy * 0.016 for i in range(k)]))
    f = 0.05
    for sx in (1, -1):
        for sy in (1, -1):
            strap((sx * (L - 0.06), sy * (D + f), 0), (sx * (L + flare - 0.06), sy * (D + flare + f), H), 0.15, (0, sy, 0)); strap((sx * (L + f), sy * (D - 0.06), 0), (sx * (L + flare + f), sy * (D + flare - 0.06), H), 0.15, (sx, 0, 0))
    for sy in (1, -1): strap((0, sy * (D + f), 0), (0, sy * (D + flare + f), H), 0.13, (0, sy, 0))
    for s in (1, -1):
        parts.append(cube((2 * (L + flare) + 0.16, 0.12, 0.055), (0, s * (D + flare), H + 0.02), material=ir, bevel=0.016)); parts.append(cube((0.12, 2 * (D + flare) + 0.16, 0.055), (s * (L + flare), 0, H + 0.02), material=ir, bevel=0.016))
        parts.append(cube((2 * L + 0.34, 0.15, 0.15), (0, s * 0.42, -0.10), material=ir, bevel=0.02))
    parts.append(cube((2 * L, 2 * D, 0.06), (0, 0, 0.0), material=woods[0]))
    wheel_r = 0.37
    for wx in (0.60, -0.60):
        parts.append(cylinder(0.055, 1.5, (wx, 0, -0.30), (math.pi / 2, 0, 0), ir))
        for s in (1, -1):
            c = Vector((wx, s * 0.66, -0.30)); q = (math.pi / 2, 0, 0) if s < 0 else (-math.pi / 2, 0, 0)
            parts.append(lathe([(wheel_r - 0.085, -0.05), (wheel_r + 0.055, -0.055), (wheel_r + 0.06, -0.03), (wheel_r, -0.015), (wheel_r - 0.008, 0.075), (wheel_r - 0.03, 0.085), (wheel_r - 0.085, 0.07), (wheel_r - 0.085, -0.05)], ir, 96, c, q))
            parts.append(lathe([(0, -0.05), (0.12, -0.05), (0.12, 0.06), (0.085, 0.10), (0.06, 0.13), (0, 0.135)], ir, 48, c, q))
            for i in range(6):
                a = math.pi * i / 3 + 0.25; parts.append(cube((0.075, 0.05, wheel_r - 0.10), c + Vector((math.sin(a) * 0.20, s * 0.012, math.cos(a) * 0.20)), (0, a, 0), ir, 0.014))
    parts.append(torus(0.10, 0.028, (L + 0.30, 0, -0.10), (math.pi / 2, 0, 0), ir, 48, 12)); parts.append(torus(0.10, 0.028, (-L - 0.30, 0, -0.10), (math.pi / 2, 0, 0), ir, 48, 12))
    # the load: raw gold, with a few lumps of quartz rock
    rock = surf("quartz", (0.48, 0.42, 0.35), 0.6, grime=(0.10, 0.07, 0.04), ao=0.08, mottle=[((0.72, 0.66, 0.58), 3, 0.45, 0.6), ((1.0, 0.62, 0.18), 6, 0.60, 0.64)], bumps=[("noise", 9, 0.03)])
    kinds = [_rough_lump(s, (rnd.uniform(0.95, 1.3), rnd.uniform(0.8, 1.1), rnd.uniform(0.7, 1.0)), 0.055, 6, 0.55) for s in range(31, 38)]
    for i, o in enumerate(kinds): o.data.materials.append(rock if i == 6 else PEBBLE())
    spots = []; tries = 0
    while len(spots) < 105 and tries < 9000:
        tries += 1; x, y = rnd.uniform(-1, 1), rnd.uniform(-1, 1); s = rnd.uniform(0.19, 0.29) if len(spots) < 34 else rnd.uniform(0.10, 0.16)
        z = H - 0.02 + 0.46 * (1 - abs(x) ** 2.2) * (1 - 0.7 * abs(y) ** 2.4); c = Vector((x * (L + 0.02), y * (D + 0.02), z))
        if all((c - q).length > (s + u) * 0.76 for q, u in spots): spots.append((c, s))
    for i, k in enumerate(kinds): parts += copies(k, [(c, (rnd.uniform(-0.8, 0.8), rnd.uniform(-0.8, 0.8), rnd.uniform(0, 6.28)), s) for c, s in spots[i::len(kinds)]])
    for k in range(3):          # smaller stuff between the big pieces
        g = _rough_lump(51 + k, (1.2, 1.0, 0.8), 0.09, 5, 0.5); g.data.materials.append(PEBBLE()); grit = []
        for _ in range(130):
            x, y = rnd.uniform(-1.04, 1.04), rnd.uniform(-1.04, 1.04); s = rnd.uniform(0.07, 0.15)
            z = H - 0.10 + 0.46 * max(0, 1 - abs(x) ** 2.2) * (1 - 0.7 * min(1, abs(y)) ** 2.4); grit.append(((x * L, y * D, z), (rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(0, 6)), s))
        parts += copies(g, grit)
    turned(parts, 13, 0, -30)


@symbol("high5", 0.97)
def pocket_watch():
    br = BR(); face = (math.pi / 2, 0, 0); parts = []
    enamel = surf("dial_enamel", (0.93, 0.89, 0.79), 0.25, coat=0.6, mottle=[((0.84, 0.77, 0.62), 2, 0.5, 0.85)]); ink = surf("dial_ink", (0.012, 0.011, 0.013), 0.4); blue = surf("blued_steel", (0.02, 0.05, 0.20), 0.25, 0.9)
    parts.append(lathe([(0, -0.22), (0.70, -0.20), (0.92, -0.13), (1.02, -0.02), (1.05, 0.05), (1.02, 0.12), (0.98, 0.16), (0.93, 0.150), (0.88, 0.130), (0.862, 0.105), (0.86, 0.06)], br, 200, rot=face))
    coin = lathe([(1.03, 0.005), (1.062, 0.02), (1.062, 0.08), (1.03, 0.095)], br, 720, rot=face); bend(coin, lambda p: Vector((p.x * (1 + 0.008 * math.cos(120 * math.atan2(p.y, p.x))), p.y * (1 + 0.008 * math.cos(120 * math.atan2(p.y, p.x))), p.z))); parts.append(coin)
    parts.append(lathe([(0, 0.078), (0.20, 0.078), (0.82, 0.074), (0.86, 0.06)], enamel, 160, rot=face)); y = -0.082
    def mark(r0, r1, a, w, m, yy=y): return plate([(-w, r0), (w, r0), (w, r1), (-w, r1)], 0.008, m, 0.002, y=yy), a
    for i in range(60):
        a = 2 * math.pi * i / 60
        if i % 5: o, a = mark(0.755, 0.795, a, 0.005, ink)
        elif i == 30: continue
        else: o, a = mark(0.565, 0.72, a, 0.026 if i % 15 else 0.040, ink)
        o.rotation_euler = (math.pi / 2, a, 0); parts.append(o)
    for i in range(0, 60, 5): parts.append(ball(0.014, (0.776 * math.sin(math.pi * i / 30), y, 0.776 * math.cos(math.pi * i / 30)), (1, 0.4, 1), br, 16))
    for r in (0.745, 0.805): parts.append(torus(r, 0.0035, (0, y, 0), material=ink, seg=160, ring=8))
    s = (0, -0.42); parts.append(lathe([(0, 0.080), (0.20, 0.080), (0.215, 0.092), (0.23, 0.080)], enamel, 96, (s[0], 0.004, s[1]), face)); parts.append(torus(0.185, 0.004, (0, y - 0.004, s[1]), material=ink, seg=96, ring=8))
    for i in range(12): o, a = mark(0.150 if i % 3 else 0.130, 0.182, 2 * math.pi * i / 12, 0.0045, ink, y - 0.004); o.rotation_euler = (math.pi / 2, a, 0); o.location.z = s[1]; parts.append(o)
    def hand(length, ang, w, eye_at, yy, m=blue, pos=(0, 0)):
        o = [plate([(-w, -0.10 * length), (w, -0.10 * length), (w * 0.55, length * 0.93), (0, length), (-w * 0.55, length * 0.93)], 0.014, m, 0.005)]
        if eye_at: o.append(torus(w * 2.4, w * 0.75, (0, 0, length * eye_at), material=m, seg=40, ring=10))
        g = group(o, loc=(pos[0], yy, pos[1]), rot=(0, math.radians(ang), 0)); parts.append(g)
    hand(0.46, 305, 0.020, 0.70, -0.105); hand(0.72, 52, 0.016, 0.76, -0.122); hand(0.155, 200, 0.007, 0, -0.10, pos=s); parts.append(ball(0.040, (0, -0.128, 0), (1, 0.6, 1), br, 32)); parts.append(ball(0.016, (0, -0.105, s[1]), (1, 0.6, 1), br, 16))
    # crown and bow
    parts.append(lathe([(0.10, 1.00), (0.12, 1.04), (0.085, 1.08), (0.085, 1.13), (0.11, 1.15)], br, 48))
    crown = lathe([(0.08, 1.14), (0.135, 1.16), (0.15, 1.19), (0.15, 1.27), (0.13, 1.31), (0.07, 1.335), (0, 1.34)], br, 320); bend(crown, lambda p: Vector((p.x * (1 + 0.06 * math.cos(22 * math.atan2(p.y, p.x)) * smoothstep(0.12, 0.15, math.hypot(p.x, p.y))), p.y * (1 + 0.06 * math.cos(22 * math.atan2(p.y, p.x)) * smoothstep(0.12, 0.15, math.hypot(p.x, p.y))), p.z))); parts.append(crown)
    parts.append(torus(0.25, 0.042, (0, 0, 1.30), material=br)); parts[-1].scale = (1.12, 1, 1)
    # the lid, swung open on its hinge at the left; inside, engine-turned
    turn = surf("engine_turned", (0.95, 0.66, 0.27), 0.30, 1.0, rough_var=0.05)
    lid = lathe([(0, 0.13), (0.5, 0.125), (0.80, 0.10), (0.96, 0.05), (1.03, 0.0), (1.05, -0.02), (1.02, -0.045), (0.99, -0.03), (0.93, 0.02), (0.78, 0.07)] + [(0.78 * (1 - i / 160), 0.075 + 0.030 * (i / 160)) for i in range(1, 160)] + [(0, 0.105)], turn, 256, smooth=80)
    def guilloche(p):
        r = math.hypot(p.x, p.y)
        if p.z > 0.06 and r < 0.74 and p.z < 0.107: p.z += 0.010 * math.sin(r * 62 + 1.6 * math.sin(math.atan2(p.y, p.x) * 14)) * smoothstep(0.03, 0.10, r)
        return p
    bend(lid, guilloche); lid.data.transform(Matrix.Rotation(-math.pi / 2, 4, "X")); lid.data.transform(Matrix.Translation((-1.05, 0, 0)))     # inside of the lid faces the camera when flat open
    lid.location = (-1.06, 0.0, 0.0); lid.rotation_euler = (0, 0, math.radians(50)); parts.append(lid)
    for z in (-0.12, 0, 0.12): parts.append(cylinder(0.045, 0.11, (-1.06, -0.03, z), material=br, bevel=0.012))
    # chain
    path = smooth([(0.10, 0.0, 1.50), (0.45, -0.04, 1.58), (0.84, -0.02, 1.36), (1.07, 0.0, 0.98), (1.21, 0.02, 0.45), (1.21, 0.02, -0.10), (1.24, 0.0, -0.55), (1.12, -0.02, -0.95)], 40); run_ = 0.0; last = path[0]; n = 0
    for a, b in zip(path, path[1:]):
        run_ += (b - a).length
        if run_ >= 0.128:
            run_ = 0; o = torus(0.062, 0.019, b, (0, 0, 0), br, 32, 10); o.scale = (1.0, 1.55, 1.0); d = (b - a).normalized()
            o.rotation_euler = (Matrix.Rotation(-math.atan2(d.x, d.z), 3, "Y").inverted() @ Matrix.Rotation(math.pi / 2, 3, "X") @ Matrix.Rotation(math.radians(20 if n % 2 else 85), 3, "Y")).to_euler(); parts.append(o); n += 1
    turned(parts, 6, 0, 8)


if __name__ == "__main__": run("klondike")
