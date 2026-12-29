# The app icon: a clay chip on green baize, in a mahogany and brass tray. Writes build_assets/icon/icon.png (1024, transparent).
#   Blender -b --factory-startup -P tools/icon.py
import sys, os, math
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "symbols"))
from midnight import *
import studio
studio._SYMBOLS.clear(); studio.SIZE = 1024; studio.SAMPLES = 256


def squircle(h, n=5.0, k=200):
    p = []
    for i in range(k):
        a = 2 * math.pi * i / k; c, s = math.cos(a), math.sin(a)
        p.append((h * math.copysign(abs(c) ** (2 / n), c), h * math.copysign(abs(s) ** (2 / n), s)))
    return p


def wedge(r0, r1, a0, a1, k=12):
    out = [(r1 * math.cos(a0 + (a1 - a0) * i / k), r1 * math.sin(a0 + (a1 - a0) * i / k)) for i in range(k + 1)]
    return out + [(r0 * math.cos(a1 + (a0 - a1) * i / k), r0 * math.sin(a1 + (a0 - a1) * i / k)) for i in range(k + 1)]


def spade(s):
    p = []
    for i in range(41):                       # the leaf, from the tip down the right side
        t = i / 40; a = math.pi * t
        p.append((s * 0.78 * math.sin(a) ** 1.0 * (0.35 + 0.65 * t) * 1.05, s * (1.0 - 1.42 * t) + s * 0.10 * math.sin(a * 2)))
    right = [q for q in p if q[1] > -0.40 * s]
    stem = [(0.10 * s, -0.36 * s), (0.14 * s, -0.66 * s), (0.36 * s, -0.95 * s)]
    half = right + stem
    return half + [(-x, z) for x, z in reversed(half)][:-1]


@symbol("icon", 0.805)
def icon():
    metal_cards(0.7)
    wood = mat("walnut", (0.2, 0.1, 0.05), 0.34, coat=0.35); nt = wood.node_tree; p = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(os.path.join(studio.ROOT, "Assets", "textures", "walnut_straight.jpg")); t.projection = "BOX"; t.projection_blend = 0.2; t.extension = "MIRROR"
    c = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (0.42,) * 3
    h = nt.nodes.new("ShaderNodeMix"); h.data_type = "RGBA"; h.blend_type = "MULTIPLY"; h.inputs[0].default_value = 1.0; h.inputs[7].default_value = (0.52, 0.42, 0.36, 1)
    nt.links.new(c.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], t.inputs["Vector"]); nt.links.new(t.outputs["Color"], h.inputs[6]); nt.links.new(h.outputs[2], p.inputs["Base Color"])
    felt = mat("baize", (0.006, 0.105, 0.048), 1.0, bump=0.22, bump_scale=420)
    cream, green = mat("clay_cream", (0.74, 0.67, 0.52), 0.55, bump=0.05, bump_scale=60), mat("clay_green", (0.012, 0.070, 0.036), 0.50, bump=0.05, bump_scale=60)
    plate(squircle(1.0), 0.30, wood, 0.045, holes=[squircle(0.865)], y=0.0)
    plate(squircle(0.878), 0.06, BRASS(), 0.016, holes=[squircle(0.838)], y=-0.135)
    plate(squircle(0.875), 0.05, felt, 0.005, y=0.06)
    R = 0.64; o = []
    o.append(plate(circle(R), 0.15, green, 0.022))
    for k in range(8):
        a = 2 * math.pi * k / 8; o.append(plate(wedge(R * 0.76, R + 0.0015, a - 0.17, a + 0.17), 0.156, cream, 0.018))
    o.append(plate(circle(R * 0.70), 0.160, cream, 0.012))
    o.append(plate(circle(R * 0.655), 0.172, BRASS(), 0.006, holes=[circle(R * 0.625)]))
    o.append(plate(spade(R * 0.42), 0.180, green, 0.008))
    group(o, loc=(0, -0.13, 0), rot=(math.radians(-7), 0, math.radians(9)))


run("../../build_assets/icon")
