# Coupe Rouge (machine id "emperor"): a road rally of the fifties in chrome, red enamel, black and porcelain.
#   Blender -b --factory-startup -P tools/symbols/emperor.py -- [name ...]
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from midnight import *          # the kit: outlines, mouldings, cloth, reflector cards, CHROME, BLACK, RED
import studio
studio._SYMBOLS.clear()

TAU = 2 * math.pi
FACE = (math.pi / 2, 0, 0)       # a lathe turned to face the camera: its heights come towards the lens


def GLASS(name="glass", tint=(0.96, 0.96, 0.94)): return mat(name, tint, 0.02, 0.0, transmission=1.0, ior=1.5)
def PORCELAIN(): return mat("porcelain", (0.86, 0.85, 0.81), 0.10, coat=0.8)
def LEATHER(name, c): return mat(name, c, 0.48, coat=0.15, bump=0.25, bump_scale=60)
def WALNUT(): return mat("walnut_rim", (0.20, 0.075, 0.025), 0.30, coat=0.8, bump=0.15, bump_scale=14)


def chequer(n_u, n_v):
    """Black and white squares laid out by the cloth's own (u, v), kept in the "paint" attribute."""
    m = mat("chequer", (0.8, 0.8, 0.8), 0.55); nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    p.inputs["Sheen Weight"].default_value = 0.4; p.inputs["Sheen Roughness"].default_value = 0.4
    a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = "paint"; sp = nt.nodes.new("ShaderNodeSeparateXYZ"); nt.links.new(a.outputs["Vector"], sp.inputs[0])
    def op(kind, x, y=None):
        q = nt.nodes.new("ShaderNodeMath"); q.operation = kind
        nt.links.new(x, q.inputs[0]) if not isinstance(x, (int, float)) else None
        if isinstance(x, (int, float)): q.inputs[0].default_value = x
        if y is not None:
            if isinstance(y, (int, float)): q.inputs[1].default_value = y
            else: nt.links.new(y, q.inputs[1])
        return q.outputs[0]
    u = op("FLOOR", op("MULTIPLY", sp.outputs[0], n_u)); v = op("FLOOR", op("MULTIPLY", sp.outputs[1], n_v))
    k = op("MODULO", op("ADD", u, v), 2.0)
    r = nt.nodes.new("ShaderNodeValToRGB"); r.color_ramp.interpolation = "CONSTANT"; e = r.color_ramp.elements
    e[0].position = 0.0; e[0].color = (0.012, 0.012, 0.014, 1); e[1].position = 0.5; e[1].color = (0.80, 0.79, 0.76, 1)
    nt.links.new(k, r.inputs["Fac"]); nt.links.new(r.outputs["Color"], p.inputs["Base Color"])
    return m


@symbol("wild", 0.96)
def wild():
    """The cup the rally is run for: a two-handled coupe on a black plinth, a band of red enamel round the bowl."""
    metal_cards(1.1); S = CHROME(); g = []
    bowl = [(0.12, -0.18), (0.30, -0.12), (0.48, 0.0), (0.60, 0.18), (0.66, 0.40), (0.69, 0.60), (0.72, 0.70)]
    pr = [(0, -1.0), (0.50, -1.0), (0.53, -0.97), (0.53, -0.91), (0.49, -0.88), (0.30, -0.83), (0.19, -0.75), (0.12, -0.63), (0.10, -0.46), (0.15, -0.41),
          (0.165, -0.35), (0.15, -0.29), (0.10, -0.25)] + bowl + [(0.74, 0.73), (0.73, 0.755), (0.70, 0.76), (0.66, 0.72), (0.62, 0.46), (0.44, 0.17), (0, 0.10)]
    g.append(lathe(spline(pr, 4), S, 160, smooth=30))
    zs, rs = zip(*[(z, r) for r, z in bowl])
    band = [(float(np.interp(z, zs, rs)) + 0.004, z) for z in np.linspace(0.24, 0.44, 12)]
    g.append(lathe([(band[0][0], band[0][1] - 0.004)] + [(r + 0.016 * math.sin(math.pi * i / 11) ** 0.3, z) for i, (r, z) in enumerate(band)] + [(band[-1][0], band[-1][1] + 0.004)], RED(), 160))
    for s in (-1, 1):
        g.append(tube([(s * 0.66, 0, 0.56), (s * 0.92, 0, 0.62), (s * 1.06, 0, 0.44), (s * 0.98, 0, 0.16), (s * 0.70, 0, 0.02), (s * 0.52, 0, 0.02)], 0.048, S, taper=[0.9, 1.0, 1.1, 1.05, 0.95, 0.85]))
    g.append(cube((1.20, 1.0, 0.20), (0, 0, -1.11), material=BLACK(), bevel=0.02)); g.append(cube((1.36, 1.12, 0.16), (0, 0, -1.29), material=BLACK(), bevel=0.02))
    g.append(cube((0.56, 0.02, 0.10), (0, -0.505, -1.11), material=S, bevel=0.008))
    group(g, rot=(math.radians(6), 0, math.radians(-12)))


@symbol("scatter", 0.94)
def scatter():
    """The chequered flag, out on a chrome staff."""
    metal_cards(0.9); S = CHROME()
    L, H, nu, nv = 1.85, 1.30, 60, 42; x0, ztop = -0.86, 1.02; rows, uvs = [], []
    for j in range(nv + 1):
        v = j / nv; row, c = [], []
        for i in range(nu + 1):
            u = i / nu
            y = 0.17 * math.sin(TAU * (1.25 * u) - 0.6 + 0.5 * v) * u ** 0.8 + 0.04 * math.sin(TAU * 2.6 * u + 1.1) * u
            z = ztop - H * (1 - v) - 0.16 * u ** 1.6 * (1 - v * 0.4) - 0.05 * math.sin(math.pi * u) * (1 - v)
            row.append((x0 + L * u * (1 - 0.06 * math.sin(math.pi * v) * u), y, z)); c.append((u, v, 0))
        rows.append(row); uvs.append(c)
    sheet(rows, chequer(7, 5), 0.012, 1, uvs)
    cylinder(0.04, 2.35, (x0 - 0.035, 0, -0.10), material=S)
    ball(0.085, (x0 - 0.035, 0, 1.10), material=S); torus(0.055, 0.02, (x0 - 0.035, 0, 0.98), (0, 0, 0), S); torus(0.055, 0.02, (x0 - 0.035, 0, -0.30), (0, 0, 0), S)
    lathe([(0, -1.36), (0.065, -1.36), (0.075, -1.33), (0.05, -1.26), (0.045, -1.20), (0, -1.20)], BLACK(), 64, (x0 - 0.035, 0, 0))
    group([o for o in bpy.context.scene.objects if o.type == "MESH"], rot=(math.radians(4), 0, math.radians(-14)))


@symbol("high1", 0.96)
def high1():
    """The car: a red cigar-bodied racer of the fifties, wire wheels, a chrome grille, a white roundel on its flank."""
    metal_cards(1.1); S = CHROME(); R = RED(); g = []
    tyre = mat("tyre", (0.018, 0.018, 0.02), 0.62, bump=0.2, bump_scale=40)
    pr = [(0.0, -1.14), (0.09, -1.12), (0.16, -1.02), (0.22, -0.82), (0.265, -0.52), (0.285, -0.20), (0.285, 0.20), (0.27, 0.52),
          (0.235, 0.80), (0.19, 1.00), (0.15, 1.10), (0.13, 1.13), (0.0, 1.13)]
    body = lathe(spline(pr, 4), R, 160, (0, 0, 0), (0, math.pi / 2, 0), smooth=30); body.scale = (0.86, 1.0, 1.0); g.append(body)
    g.append(torus(0.135, 0.022, (1.125, 0, 0), (0, math.pi / 2, 0), S, 96, 16))                       # grille ring
    for k in range(-3, 4): g.append(cube((0.01, 0.012, 0.21 - 0.012 * k * k), (1.12, 0.035 * k, 0), (0, 0, 0), S, 0.003))
    g.append(cylinder(0.125, 0.02, (1.105, 0, 0), (0, math.pi / 2, 0), BLACK()))
    g.append(ball(0.20, (0.05, 0, 0.17), (1.45, 0.82, 0.42), BLACK(), 48))                              # the cockpit opening
    g.append(ball(0.13, (-0.28, 0, 0.21), (2.2, 0.62, 0.95), R, 48))                                   # head fairing
    g.append(cube((0.012, 0.26, 0.085), (0.31, 0, 0.29), (0, math.radians(-35), 0), GLASS("screen", (0.98, 0.98, 0.97)), 0.004))
    for yy in (-0.13, 0.13): g.append(cube((0.016, 0.012, 0.10), (0.31, yy, 0.285), (0, math.radians(-35), 0), S, 0.003))
    for side in (-1, 1):
        g.append(cylinder(0.13, 0.012, (0.02, side * 0.283, 0.0), FACE, PORCELAIN()))                   # the roundel
        g.append(torus(0.13, 0.008, (0.02, side * 0.29, 0.0), FACE, S, 64, 10))
        for x, y0 in ((0.70, 0.36), (-0.64, 0.36)):
            c = (x, side * y0, -0.11)
            g.append(torus(0.19, 0.075, c, FACE, tyre, 96, 24))
            g.append(lathe([(0, 0.06), (0.05, 0.06), (0.19, 0.01), (0.19, -0.03), (0, -0.03)], S, 72, c, FACE))
            for k in range(24):                                                                         # wire spokes
                a = TAU * k / 24; g.append(cube((0.17, 0.006, 0.006), (c[0] + 0.095 * math.cos(a), c[1] - side * 0.035, c[2] + 0.095 * math.sin(a)), (0, -a, 0), S, 0.0))
            g.append(cube((0.03, 0.24, 0.03), (x, side * 0.20, -0.08), (0, 0, 0), S, 0.008))            # axle arm
    g.append(tube([(0.25, -0.27, -0.08), (-0.40, -0.30, -0.10), (-1.05, -0.24, -0.12)], 0.028, S))     # exhaust along the flank
    group(g, rot=(math.radians(24), 0, math.radians(-40)))


@symbol("high2", 0.94)
def high2():
    """A headlamp: red enamel bucket, chrome rim, fluted glass, the reflector glinting behind it."""
    metal_cards(1.2); S = CHROME(); g = []
    g.append(lathe([(0, -0.55), (0.30, -0.53), (0.55, -0.42), (0.72, -0.22), (0.80, 0.0), (0.83, 0.10)], RED(), 160, rot=FACE))
    g.append(lathe([(0.82, 0.09), (0.83, 0.10), (0.88, 0.14), (0.89, 0.20), (0.86, 0.245), (0.80, 0.255), (0.76, 0.22),
                    (0.74, 0.12), (0.50, -0.02), (0.22, -0.20), (0, -0.25)], S, 160, rot=FACE))
    lens = [(0, 0.29)] + [(r, 0.29 - 0.09 * (r / 0.76) ** 2 + 0.008 * abs(math.sin(r * 34))) for r in np.linspace(0.02, 0.76, 60)] + [(0.765, 0.15), (0, 0.15)]
    g.append(lathe(lens, GLASS("lens"), 160, rot=FACE))
    g.append(ball(0.09, (0, 0.05, 0), material=mat("bulb", (0.95, 0.92, 0.85), 0.05, transmission=0.8, emission=0.0)))
    g.append(lathe([(0.0, -0.5), (0.12, -0.5), (0.12, -0.95), (0.16, -1.0), (0.20, -1.08), (0.0, -1.08)], S, 64, (0, 0.10, 0)))
    group(g, rot=(math.radians(10), 0, math.radians(-50)))


@symbol("high3", 0.96)
def high3():
    """Driving goggles: chrome rims, amber lenses, tan leather cups and strap."""
    metal_cards(1.15); S = CHROME(); g = []; red = LEATHER("tan_leather", (0.34, 0.16, 0.06)); smoke = GLASS("amber", (0.90, 0.55, 0.16))
    for s in (-1, 1):
        x = s * 0.52
        g.append(lathe([(0.40, 0.05), (0.44, 0.0), (0.46, -0.15), (0.44, -0.28), (0.30, -0.32), (0, -0.32)], red, 96, (x, 0, 0), FACE))
        g.append(lathe([(0, 0.12), (0.30, 0.105), (0.40, 0.07), (0.40, 0.03), (0, 0.05)], smoke, 96, (x, 0, 0), FACE))
        g.append(torus(0.41, 0.05, (x, -0.065, 0), material=S, seg=128, ring=20))
        g.append(horn([(s * 0.92, 0.02, 0.0), (s * 1.10, 0.16, 0.01), (s * 1.22, 0.42, 0.02), (s * 1.22, 0.78, 0.03)], lambda t: (0.022, 0.13), red, 16, up=(0, 0, 1)))
    g.append(tube([(-0.14, -0.02, 0.05), (0, 0.0, 0.12), (0.14, -0.02, 0.05)], 0.035, S))
    group(g, rot=(math.radians(16), 0, math.radians(-8)))


@symbol("high4", 0.94)
def high4():
    """A stopwatch: chrome case and crown, porcelain dial, a red sweep hand under a domed glass."""
    metal_cards(1.1); S = CHROME(); g = []
    g.append(lathe([(0, -0.18), (0.70, -0.18), (0.78, -0.12), (0.82, -0.02), (0.80, 0.06), (0.76, 0.10), (0.73, 0.11), (0.74, 0.16), (0.71, 0.195), (0.67, 0.18), (0.67, 0.10), (0, 0.10)], S, 160, rot=FACE))
    g.append(lathe([(0, 0.105), (0.67, 0.105), (0.67, 0.09), (0, 0.09)], PORCELAIN(), 128, rot=FACE))
    g.append(lathe([(0, 0.25), (0.35, 0.24), (0.60, 0.20), (0.67, 0.165), (0.67, 0.13), (0, 0.13)], GLASS(), 128, rot=FACE))
    ink = mat("dial_ink", (0.012, 0.012, 0.014), 0.4)
    for k in range(60):
        a = TAU * k / 60; big = k % 5 == 0; L = 0.085 if big else 0.04; r = 0.60 - L / 2
        g.append(cube((L, 0.008, 0.020 if big else 0.010), (r * math.cos(a), -0.112, r * math.sin(a)), (0, -a, 0), ink if k else RED(), 0.002))
    for a, L, m, w in ((math.radians(40), 0.62, RED(), 0.014), (math.radians(160), 0.36, ink, 0.022)):
        g.append(cube((L, 0.008, w), ((L / 2 - 0.08) * math.cos(a), -0.122, (L / 2 - 0.08) * math.sin(a)), (0, -a, 0), m, 0.003))
    g.append(cylinder(0.035, 0.03, (0, -0.13, 0), FACE, S))
    g.append(lathe([(0.06, 0.80), (0.06, 0.90), (0.12, 0.92), (0.125, 0.98), (0.12, 1.04), (0.09, 1.06), (0, 1.06)], S, 64))
    g.append(torus(0.17, 0.035, (0, 0, 1.22), FACE, S, 64, 14))
    for s in (-1, 1):
        a = math.radians(90 + s * 40); g.append(cylinder(0.05, 0.16, (0.86 * math.cos(a), 0, 0.86 * math.sin(a)), (0, -a + math.pi / 2, 0), S, bevel=0.01))
    group(g, rot=(math.radians(8), 0, math.radians(12)))


@symbol("high5", 0.94)
def high5():
    """A racing wheel: polished walnut rim, three drilled chrome spokes, a red horn button."""
    metal_cards(1.1); S = CHROME(); W = WALNUT(); g = []
    g.append(torus(0.94, 0.085, (0, 0.0, 0), material=W, seg=160, ring=28))
    for k in range(36):       # finger grips on the back of the rim
        a = TAU * k / 36; g.append(ball(0.05, (0.94 * math.cos(a), 0.065, 0.94 * math.sin(a)), (1, 1, 1), W, 16))
    for a in (0, math.pi, -math.pi / 2):
        c, s = math.cos(a), math.sin(a)
        def P(r, w): return (r * c - w * s, r * s + w * c)
        out = ccw([P(0.20, -0.11), P(0.60, -0.085), P(0.90, -0.07), P(0.90, 0.07), P(0.60, 0.085), P(0.20, 0.11)])
        holes = [circle(0.038, 32, *P(r, 0)) for r in (0.42, 0.56, 0.70)]
        g.append(plate(out, 0.035, S, 0.012, holes=holes, y=-0.02))
    hub = [(0, 0.17), (0.10, 0.165), (0.18, 0.14), (0.24, 0.09), (0.27, 0.03), (0.27, -0.06), (0, -0.06)]
    g.append(lathe(hub, S, 128, (0, -0.02, 0), FACE))
    g.append(lathe([(0, 0.215), (0.09, 0.21), (0.125, 0.19), (0.13, 0.14), (0, 0.14)], RED(), 96, (0, -0.02, 0), FACE))
    group(g, rot=(math.radians(14), 0, math.radians(-10)))


if __name__ == "__main__": run("emperor")
