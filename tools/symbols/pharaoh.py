# Slot symbols, theme "pharaoh": Egyptian goldsmith's work. Old gold, lapis, turquoise, carnelian, alabaster.
# The first half is a small kit (organic meshes, inlay, rope, layered materials) that klondike, deepwater and orchard import;
# imported, this file registers and renders nothing of its own.
import os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from studio import *
from studio import _finish
import numpy as np
from mathutils import geometry

if __name__ != "__main__":
    def symbol(*_, **__): return lambda f: f


# ------------------------------------------------------------------ kit: materials
def surf(name, color=(0.5, 0.5, 0.5), rough=0.4, metal=0.0, coat=0.0, coat_rough=0.05, paint=False, mottle=(), grime=None, ao=0.12,
         ao_range=(0.3, 0.9), edge=None, edge_size=0.03, bumps=(), sss=0.0, sss_radius=(1.0, 0.3, 0.1), sss_scale=0.1, rough_var=0.0, sheen=0.0):
    """A layered material. paint: colour comes from paint(); mottle: [(colour, noise scale, from, to)]; grime: colour that settles in the
    hollows; edge: colour worn onto the edges; bumps: [(kind, scale, distance)], kind = noise | cells | grain (stretched along z) | strata (layers across z)."""
    if name in bpy.data.materials: return bpy.data.materials[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; N, L = nt.nodes, nt.links
    p = N["Principled BSDF"]; co = N.new("ShaderNodeTexCoord").outputs["Object"]

    def ramp(src, a, b):
        r = N.new("ShaderNodeMapRange"); r.interpolation_type = "SMOOTHSTEP"; r.inputs["From Min"].default_value = a; r.inputs["From Max"].default_value = b
        L.new(src, r.inputs["Value"]); return r.outputs["Result"]

    def noise_tex(scale, detail=6, kind="noise"):
        if kind == "cells":
            t = N.new("ShaderNodeTexVoronoi"); t.feature = "SMOOTH_F1"; out = t.outputs["Distance"]
        else:
            t = N.new("ShaderNodeTexNoise"); t.inputs["Detail"].default_value = detail; out = t.outputs["Fac"]
        t.inputs["Scale"].default_value = scale; src = co
        if kind in ("grain", "strata"):
            k = N.new("ShaderNodeMapping"); k.inputs["Scale"].default_value = (1, 1, 0.07) if kind == "grain" else (0.35, 0.35, 2.2); k.inputs["Rotation"].default_value = (0, 0.12 if kind == "strata" else 0, 0); L.new(co, k.inputs["Vector"]); src = k.outputs["Vector"]
        L.new(src, t.inputs["Vector"]); return out

    def mix(a, b, f):
        x = N.new("ShaderNodeMix"); x.data_type = "RGBA"; L.new(f, x.inputs[0])
        if isinstance(a, tuple): x.inputs[6].default_value = (*a, 1)
        else: L.new(a, x.inputs[6])
        if isinstance(b, tuple): x.inputs[7].default_value = (*b, 1)
        else: L.new(b, x.inputs[7])
        return x.outputs[2]

    c = color
    if paint:
        a = N.new("ShaderNodeVertexColor"); a.layer_name = "Col"; c = a.outputs["Color"]
    for entry in mottle:
        col, scale, lo, hi = entry[:4]; c = mix(c, col, ramp(noise_tex(scale, kind=entry[4] if len(entry) > 4 else "noise"), lo, hi))
    if grime:
        g = N.new("ShaderNodeAmbientOcclusion"); g.inputs["Distance"].default_value = ao; g.samples = 12; c = mix(grime, c, ramp(g.outputs["AO"], *ao_range))
    if edge:
        g = N.new("ShaderNodeAmbientOcclusion"); g.inside = True; g.inputs["Distance"].default_value = edge_size; g.samples = 12
        c = mix(edge, c, ramp(g.outputs["AO"], 0.35, 0.75))
    if isinstance(c, tuple): p.inputs["Base Color"].default_value = (*c, 1)
    else: L.new(c, p.inputs["Base Color"])
    p.inputs["Roughness"].default_value = rough; p.inputs["Metallic"].default_value = metal
    if rough_var:
        r = N.new("ShaderNodeMapRange"); r.inputs["From Min"].default_value = 0.3; r.inputs["From Max"].default_value = 0.7
        r.inputs["To Min"].default_value = max(rough - rough_var, 0.02); r.inputs["To Max"].default_value = rough + rough_var
        L.new(noise_tex(5), r.inputs["Value"]); L.new(r.outputs["Result"], p.inputs["Roughness"])
    p.inputs["Coat Weight"].default_value = coat; p.inputs["Coat Roughness"].default_value = coat_rough; p.inputs["Sheen Weight"].default_value = sheen
    if sss:
        p.inputs["Subsurface Weight"].default_value = sss; p.inputs["Subsurface Radius"].default_value = sss_radius; p.inputs["Subsurface Scale"].default_value = sss_scale
    last = None
    for kind, scale, distance in bumps:
        b = N.new("ShaderNodeBump"); b.inputs["Strength"].default_value = 1.0; b.inputs["Distance"].default_value = distance
        L.new(noise_tex(scale, 8, kind), b.inputs["Height"])
        if last: L.new(last, b.inputs["Normal"])
        last = b.outputs["Normal"]
    if last: L.new(last, p.inputs["Normal"])
    return m


def thin_glass(name="thin_glass", tint=(1, 1, 1), body=0.0, body_color=(1, 1, 1)):
    """Window glass that lets the picture's transparency through: a clear sheet with real reflections, and a little dust (`body`)."""
    if name in bpy.data.materials: return bpy.data.materials[name]
    bpy.context.scene.cycles.film_transparent_glass = True
    m = bpy.data.materials.new(name); m.use_nodes = True; N, L = m.node_tree.nodes, m.node_tree.links; N.remove(N["Principled BSDF"])
    t = N.new("ShaderNodeBsdfTransparent"); t.inputs[0].default_value = (*tint, 1); g = N.new("ShaderNodeBsdfGlossy"); g.inputs["Roughness"].default_value = 0.03
    d = N.new("ShaderNodeBsdfDiffuse"); d.inputs[0].default_value = (*body_color, 1)
    f = N.new("ShaderNodeFresnel"); f.inputs["IOR"].default_value = 1.5
    a = N.new("ShaderNodeMixShader"); a.inputs[0].default_value = body; L.new(t.outputs[0], a.inputs[1]); L.new(d.outputs[0], a.inputs[2])
    b = N.new("ShaderNodeMixShader"); L.new(f.outputs[0], b.inputs[0]); L.new(a.outputs[0], b.inputs[1]); L.new(g.outputs[0], b.inputs[2])
    L.new(b.outputs[0], N["Material Output"].inputs["Surface"]); return m


# ------------------------------------------------------------------ kit: lines and outlines, as lists of points
def smooth(pts, n=10, closed=False):
    """A flowing (Catmull-Rom) line through the points, 2D or 3D."""
    P = [Vector(p) for p in pts]; k = len(P); out = []
    for i in range(k if closed else k - 1):
        a, b, c, d = (P[(i + j - 1) % k] if closed else P[min(max(i + j - 1, 0), k - 1)] for j in range(4))
        for s in range(n):
            t = s / n; out.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    if not closed: out.append(P[-1].copy())
    return out


def lerp_list(vals, t):
    x = min(max(t, 0), 1) * (len(vals) - 1); i = min(int(x), len(vals) - 2); t = x - i; a, b, c, d = vals[max(i - 1, 0)], vals[i], vals[i + 1], vals[min(i + 2, len(vals) - 1)]
    return max(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3), min(b, c) * 0.9)


def ribbon(line, widths, t0=0.0, t1=1.0, inset=0.0):
    """The outline of a brush stroke along a dense 2D line; widths (half widths) are spread over its length."""
    P = [Vector(p) for p in line]; k = len(P); i0, i1 = round(t0 * (k - 1)), round(t1 * (k - 1)); left, right = [], []
    for i in range(i0, i1 + 1):
        d = (P[min(i + 1, k - 1)] - P[max(i - 1, 0)]).normalized(); n = Vector((-d.y, d.x)); w = max(lerp_list(widths, i / (k - 1)) - inset, 0.002)
        left.append(P[i] + n * w); right.append(P[i] - n * w)
    return left + right[::-1]


def smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0); return t * t * (3 - 2 * t)


def fbm(p, octaves=4, scale=1.0):
    v, a = 0.0, 0.5; q = Vector(p) * scale
    for _ in range(octaves): v += a * noise.noise(q); a *= 0.5; q = q * 2.03 + Vector((3.1, 1.7, 9.2))
    return v


# ------------------------------------------------------------------ kit: meshes
def pillow(outline, h=0.06, w=None, material=None, y=0.0, holes=(), step=0.05, skirt=0.04, shape=None):
    """A cushion of any outline [(x, z), ...]: rises `h` towards the camera within `w` of its edge. shape(x, z, d) may give the height itself."""
    loops = [[(p[0], p[1]) for p in l] for l in (outline, *holes)]; pts, edges = [], []
    for l in loops:
        b = len(pts); pts += l; edges += [(b + i, b + (i + 1) % len(l)) for i in range(len(l))]
    B = np.array(pts); E = np.array(edges); A0, A1 = B[E[:, 0]], B[E[:, 1]]

    def inside(q):
        x, z = q[:, 0:1], q[:, 1:2]; c = (A0[None, :, 1] > z) != (A1[None, :, 1] > z)
        with np.errstate(divide="ignore", invalid="ignore"): xi = A0[None, :, 0] + (z - A0[None, :, 1]) * (A1 - A0)[None, :, 0] / (A1 - A0)[None, :, 1]
        return (np.where(c, x < xi, False).sum(1) % 2) == 1

    def dist(q):
        d = A1 - A0; t = np.clip(((q[:, None] - A0[None]) * d[None]).sum(2) / np.maximum((d * d).sum(1), 1e-12)[None], 0, 1)
        return np.sqrt((((A0[None] + t[..., None] * d[None]) - q[:, None]) ** 2).sum(2)).min(1)
    lo, hi = B.min(0), B.max(0); gx = np.arange(lo[0], hi[0], step); gz = np.arange(lo[1], hi[1], step * 0.866)
    G = np.array([(x + (step / 2 if j % 2 else 0), z) for j, z in enumerate(gz) for x in gx]) if len(gx) and len(gz) else np.zeros((0, 2))
    if len(G): G = G[inside(G)]
    if len(G): G = G[dist(G) > step * 0.45]
    vs, _, fs, *_ = geometry.delaunay_2d_cdt([Vector(p) for p in pts] + [Vector(p) for p in G], edges, [], 0, 1e-6)
    q = np.array([tuple(v) for v in vs]); d = dist(q); w = w or max(float(d.max()), 1e-4)
    F = [f for f, ok in zip(fs, inside(np.array([q[list(f)].mean(0) for f in fs]))) if ok]
    bm = bmesh.new()
    def height(i):
        if shape: return shape(q[i][0], q[i][1], d[i])
        t = min(d[i] / w, 1.0); return h * math.sqrt(max(1 - (1 - t) ** 2, 0))
    used = sorted({i for f in F for i in f}); V = {i: bm.verts.new((q[i][0], y - height(i), q[i][1])) for i in used}
    for f in F: bm.faces.new([V[i] for i in f])
    if skirt:
        r = bmesh.ops.extrude_edge_only(bm, edges=[e for e in bm.edges if e.is_boundary])
        for v in r["geom"]:
            if isinstance(v, bmesh.types.BMVert): v.co.y = y + skirt
    o = _finish(bm, material, 50); return o


def wire(points, r=0.03, material=None, closed=True, y=None):
    """A round wire through dense points; 2D points (x, z) lie at depth y."""
    P = [Vector((p[0], y or 0.0, p[1])) if len(p) == 2 else Vector(p) for p in points]
    cu = bpy.data.curves.new("wire", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = 4; cu.use_fill_caps = True
    s = cu.splines.new("POLY"); s.points.add(len(P) - 1); s.use_cyclic_u = closed
    for i, p in enumerate(P): s.points[i].co = (*p, 1)
    o = bpy.data.objects.new("wire", cu); bpy.context.scene.collection.objects.link(o); bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o); me.materials.clear()
    return add(me, material, 80)


def inlay(outline, stone, metal, r=0.03, y=0.0, h=0.05, step=0.05):
    """Cloisonne: a domed stone in a raised gold wire on a gold back."""
    return [pillow(outline, h, None, stone, y, step=step, skirt=0.03), wire(outline, r, metal, y=y - 0.004), pillow(outline, 0.001, None, metal, y + 0.02, step=0.3, skirt=0.06)]


def sweep(path, radii, material=None, seg=24, cap=True, flat=1.0):
    """A round bar along a dense 3D line with a radius at every point (radii: list spread over the length)."""
    P = [Vector(p) for p in path]; k = len(P); t = (P[1] - P[0]).normalized(); u = t.orthogonal().normalized(); bm = bmesh.new(); rings = []
    for i in range(k):
        t2 = (P[min(i + 1, k - 1)] - P[max(i - 1, 0)]).normalized(); u = (t.rotation_difference(t2) @ u).normalized(); t = t2; v = t.cross(u); r = lerp_list(radii, i / (k - 1))
        rings.append([bm.verts.new(P[i] + (u * math.cos(a) + v * math.sin(a) * flat) * r) for a in (2 * math.pi * j / seg for j in range(seg))])
    for a, b in zip(rings, rings[1:]):
        for j in range(seg): bm.faces.new((a[j], a[(j + 1) % seg], b[(j + 1) % seg], b[j]))
    if cap: bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    return _finish(bm, material, 40)


def rope(path, r=0.06, pitch=None, material=None, strands=3):
    """Laid rope: strands twisted round a dense 3D line."""
    P = [Vector(p) for p in path]; pitch = pitch or r * 7; dense = [P[0]]
    for a, b in zip(P, P[1:]):
        n = max(1, math.ceil((b - a).length / (r * 0.5))); dense += [a.lerp(b, (i + 1) / n) for i in range(n)]
    out = []; t = (dense[1] - dense[0]).normalized(); u0 = t.orthogonal().normalized()
    for s in range(strands):
        u, tt, run_, line = u0.copy(), t.copy(), 0.0, []
        for i, p in enumerate(dense):
            t2 = (dense[min(i + 1, len(dense) - 1)] - dense[max(i - 1, 0)]).normalized(); u = (tt.rotation_difference(t2) @ u).normalized(); tt = t2
            if i: run_ += (p - dense[i - 1]).length
            a = 2 * math.pi * (run_ / pitch + s / strands); line.append(p + (u * math.cos(a) + tt.cross(u) * math.sin(a)) * r * 0.5)
        out.append(sweep(line, [r * 0.56, r * 0.56], material, 12))
    return out


def baked(o):
    """The object's mesh with modifiers and transform applied; the object goes."""
    bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get(); e = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(e); me.transform(o.matrix_world); bpy.data.objects.remove(o); return me


def blend(objs, voxel=0.03, iterations=8, material=None):
    """Melt overlapping parts into one skin, as if modelled in clay."""
    bm = bmesh.new()
    for o in objs: bm.from_mesh(baked(o))
    o = _finish(bm, None, 180); m = o.modifiers.new("r", "REMESH"); m.mode = "VOXEL"; m.voxel_size = voxel; m.use_smooth_shade = True
    s = o.modifiers.new("s", "SMOOTH"); s.factor = 0.5; s.iterations = iterations
    me = baked(o); me.materials.clear(); return add(me, material, 180)


def push(o, f):
    """Move every vertex along its normal by f(co, normal)."""
    me = o.data; new = [v.co + v.normal * f(v.co, v.normal) for v in me.vertices]
    for v, c in zip(me.vertices, new): v.co = c
    me.update(); return o


def bend(o, f):
    """Move every vertex to f(co)."""
    for v in o.data.vertices: v.co = f(v.co.copy())
    o.data.update(); return o


def paint(o, f):
    """Colour every vertex with f(co, normal) -> (r, g, b); used by surf(paint=True)."""
    me = o.data; a = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    a.data.foreach_set("color", [c for v in me.vertices for c in (*f(v.co, v.normal), 1.0)]); return o


def mixc(a, b, t):
    t = min(max(t, 0.0), 1.0); return tuple(x + (y - x) * t for x, y in zip(a, b))


def turned(objs, x=0.0, y=0.0, z=0.0, **k): return group(objs, rot=(math.radians(x), math.radians(y), math.radians(z)), **k)


def copies(o, places, scale=1.0):
    """Linked copies of one mesh at [(x, y, z), ...] or [(loc, rot, scale), ...]; the original goes."""
    out = []
    for p in places:
        loc, rot, s = p if len(p) == 3 and not isinstance(p[0], (int, float)) else (p, (0, 0, 0), scale)
        n = bpy.data.objects.new("copy", o.data); bpy.context.scene.collection.objects.link(n); n.location = loc; n.rotation_euler = rot
        n.scale = (s,) * 3 if isinstance(s, (int, float)) else s; out.append(n)
    bpy.data.objects.remove(o); return out


# ------------------------------------------------------------------ the treasury
def AU(): return surf("egypt_gold", (0.98, 0.64, 0.24), 0.33, 1.0, grime=(0.42, 0.20, 0.05), ao=0.06, rough_var=0.07, bumps=[("noise", 9, 0.012)])
def LAPIS(): return surf("lapis", (0.006, 0.026, 0.20), 0.26, coat=0.5, mottle=[((0.012, 0.070, 0.36), 6, 0.42, 0.68), ((0.10, 0.17, 0.36), 11, 0.64, 0.80), ((0.75, 0.50, 0.18), 30, 0.67, 0.71)])
def TURQUOISE(): return surf("turquoise", (0.012, 0.25, 0.25), 0.30, coat=0.4, mottle=[((0.035, 0.37, 0.33), 5, 0.4, 0.7), ((0.06, 0.06, 0.03), 10, 0.62, 0.70)])
def CARNELIAN(): return surf("carnelian", (0.30, 0.018, 0.006), 0.18, coat=0.7, sss=0.2, sss_radius=(1, 0.25, 0.08), mottle=[((0.47, 0.055, 0.012), 5, 0.42, 0.72)])
def ALABASTER():
    return surf("alabaster", (0.72, 0.52, 0.31), 0.30, coat=0.35, sss=0.45, sss_radius=(1, 0.7, 0.4), sss_scale=0.10,
                mottle=[((0.86, 0.74, 0.55), 1.7, 0.38, 0.60), ((0.50, 0.28, 0.12), 2.4, 0.56, 0.72, "strata"), ((0.90, 0.82, 0.68), 3.3, 0.58, 0.70, "strata")])


@symbol("wild", 0.94)
def eye_of_horus():
    au, blue = AU(), LAPIS()
    def stroke(line, widths, y=0.0, stone=blue, rim=0.058):
        c = smooth(line, 12); o = ribbon(c, widths); pillow(ribbon(c, widths, inset=-rim * 0.6), 0.05, 0.06, au, y + 0.05, skirt=0.16)
        inlay(o, stone, au, rim, y, 0.055, 0.04)
    stroke([(-1.32, 0.50), (-0.95, 0.80), (-0.25, 1.00), (0.55, 0.92), (1.42, 0.52)], [0.05, 0.13, 0.15, 0.12, 0.02])          # brow
    up = [(-1.30, -0.06), (-0.85, 0.32), (-0.10, 0.60), (0.55, 0.45), (1.02, 0.12)]; low = [(1.02, 0.12), (0.5, -0.14), (-0.15, -0.26), (-0.8, -0.20), (-1.30, -0.06)]
    white = smooth(up, 12)[:-1] + smooth(low, 12)[:-1]
    pillow(white, 0.10, 0.5, surf("eye_white", (0.80, 0.72, 0.58), 0.25, coat=0.6, sss=0.2, sss_radius=(1, .7, .4), mottle=[((0.66, 0.54, 0.38), 5, 0.5, 0.8)]), 0.02)
    pillow(white, 0.001, None, au, 0.05, skirt=0.15, step=0.3)
    stroke([(1.60, 0.02), (1.02, 0.02), (0.5, -0.22), (-0.15, -0.34), (-0.8, -0.25), (-1.36, -0.08)], [0.01, 0.07, 0.075, 0.08, 0.06, 0.02], -0.02)
    stroke([(-1.40, -0.06), (-0.88, 0.36), (-0.10, 0.66), (0.55, 0.52), (1.02, 0.22), (1.62, 0.10)], [0.02, 0.07, 0.10, 0.09, 0.08, 0.03], -0.05)
    ball(0.37, (-0.05, 0.02, 0.16), (1, 0.42, 1), surf("obsidian", (0.012, 0.014, 0.022), 0.05, coat=1.0)); torus(0.37, 0.045, (-0.05, -0.04, 0.16), material=au)
    tear = smooth([(-0.62, -0.42), (-0.30, -0.44), (-0.12, -0.42), (-0.18, -0.75), (-0.42, -1.22), (-0.52, -0.80)], 8, True)
    inlay(tear, blue, au, 0.058, 0.0, 0.07, 0.04); pillow([Vector(p) for p in tear], 0.0, None, au, 0.05, skirt=0.16, step=0.3)
    stroke([(0.02, -0.42), (0.22, -0.72), (0.55, -1.00), (0.95, -1.12), (1.30, -1.00), (1.42, -0.70), (1.22, -0.48), (0.96, -0.58), (0.94, -0.80)],
           [0.09, 0.085, 0.085, 0.085, 0.08, 0.075, 0.065, 0.055, 0.045], rim=0.05)


@symbol("scatter", 0.94)
def pyramid():
    rnd = random.Random(4); H, B, n = 2.30, 1.38, 14; parts = []; stone = []
    sand = surf("sandstone", rough=0.85, paint=True, grime=(0.16, 0.08, 0.03), ao=0.05, bumps=[("noise", 7, 0.05), ("noise", 40, 0.02)])
    for k in range(n - 3):
        z0 = H * k / n; h = H / n; half = B * (1 - k / n); m = max(3, round(half * 2 / 0.27)); shift = 0.5 if k % 2 else 0.0
        parts.append(cube((half * 1.9, half * 1.9, h), (0, 0, z0 + h / 2), bevel=0))
        cuts = [-half] + [-half + (i + shift) * 2 * half / m for i in range(1 if not shift else 0, m)] + [half]
        for side in range(4):
            for a, b in zip(cuts, cuts[1:]):
                if b - a < 0.02: continue
                d = 0.20; out = half + rnd.uniform(-0.012, 0.012); t = rnd.random()
                o = cube((b - a - 0.008, d, h - 0.006), ((a + b) / 2, -out + d / 2, z0 + h / 2 + rnd.uniform(-0.003, 0.003)), bevel=0.016)
                me = baked(o); me.transform(Matrix.Rotation(side * math.pi / 2, 4, "Z")); o = add(me, sand, 40)
                c = mixc((0.50, 0.29, 0.12), (0.70, 0.46, 0.22), t); push(o, lambda p, _: 0.02 * fbm(p, 2, 9))
                paint(o, lambda p, _: mixc(c, (0.50, 0.27, 0.11), 0.6 * smoothstep(0.0, 0.5, fbm(p, 3, 2.5) + 0.1))); parts.append(o)
    paint(parts[0], lambda p, _: (0.4, 0.25, 0.1))
    for o in parts:
        if not o.data.materials: o.data.materials.append(sand)
    z0 = H * (n - 3) / n; b = B * 3 / n * 1.10; leaf = surf("capstone", (1.0, 0.68, 0.26), 0.42, 1.0, rough_var=0.08, bumps=[("noise", 5, 0.03), ("cells", 9, 0.012)])
    parts.append(cylinder(b * math.sqrt(2), H * 3 / n * 1.15, (0, 0, z0 + H * 0.575 * 3 / n), (0, 0, math.pi / 4), leaf, 0.004, 4, 0.025))
    parts.append(cube((b * 2.10, b * 2.10, 0.06), (0, 0, z0 + 0.01), material=leaf, bevel=0.02))
    turned(parts, 8, 0, -27)
    lathe([(0, 0.13), (0.3, 0.125), (0.6, 0.10), (0.94, 0.05), (1.02, 0)], CARNELIAN(), loc=(0, 1.9, 1.42), rot=(math.pi / 2, 0, 0))
    lathe([(0.98, 0), (1.0, 0.09), (1.05, 0.13), (1.13, 0.13), (1.19, 0.08), (1.20, 0.0), (1.1, -0.05), (0, -0.05)], leaf, loc=(0, 1.93, 1.42), rot=(math.pi / 2, 0, 0))
    copies(ball(0.036, material=AU(), seg=16), [(1.09 * math.cos(a), 1.78, 1.42 + 1.09 * math.sin(a)) for a in (2 * math.pi * i / 60 for i in range(60))])


@symbol("high1", 0.96)
def winged_scarab():
    au = AU(); stones = [LAPIS(), TURQUOISE(), CARNELIAN()]
    spine = smooth([(0.22, 0.34), (0.56, 0.60), (0.92, 0.74), (1.22, 0.98), (1.40, 1.32)], 12)
    def feather(root, ang, length, w, stone, y):
        d = Vector((math.cos(ang), math.sin(ang))); n = Vector((-d.y, d.x)); pts = [root - n * w * 0.55, root + d * length * 0.55 - n * w]
        e = w * 1.22; tip = root + d * (length - e); pts += [tip + (d * math.sin(a) - n * math.cos(a)) * e for a in (math.pi * i / 10 for i in range(11))]
        pts += [root + d * length * 0.55 + n * w, root + n * w * 0.55]; return inlay(pts, stone, au, 0.017, y, 0.035, 0.05)
    for side in (1, -1):
        parts = []; N = 14
        for row, (share, y, stone) in enumerate([(1.0, 0.10, stones[0]), (0.66, 0.045, stones[1]), (0.36, -0.01, stones[2])]):
            for i in range(N):
                t = i / (N - 1); r = spine[round(t * (len(spine) - 1))]; a = math.radians(-97 + 128 * t ** 1.15)
                parts += feather(r, a, share * (0.80 + 0.38 * math.sin(math.pi * min(t * 0.9 + 0.1, 1))), 0.078, stone, y + 0.012 * (i % 2))
        parts.append(sweep([(p.x, -0.05, p.y) for p in spine], [0.10, 0.10, 0.085, 0.06, 0.03], au))
        parts += [torus(0.105 - 0.05 * t, 0.018, (spine[int(t * 48)].x, -0.05, spine[int(t * 48)].y), (math.pi / 2, math.radians(65), 0), au, 32, 10) for t in (0.2, 0.35, 0.5, 0.65, 0.8)]
        g = group(parts, scale=(side, 1, 1)); g.rotation_euler = (0, 0, math.radians(-9 * side))
    # the beetle
    before = set(bpy.context.scene.objects)
    for s in (1, -1):
        e = ball(1, seg=96); e.data.materials.append(stones[0])
        bend(e, lambda p: Vector((max(p.x, 0.0) * 0.40 + 0.012 if p.x > 0 else 0.012 + p.x * 0.05, p.y * 0.34, p.z * 0.62)))
        push(e, lambda p, n: -0.014 * (max(0, math.cos(p.x / 0.40 * 5.2 * math.pi)) ** 6) if n.y < -0.15 else 0)
        e.location = (0, -0.05, -0.20); e.scale = (s, 1, 1)
    wire(ribbon(smooth([(0, 0.40), (0, -0.84)], 24), [0.38, 0.415, 0.425, 0.40, 0.30, 0.08]), 0.03, au, y=0.02)
    wire([(0, -0.30, 0.36), (0, -0.40, 0.1), (0, -0.40, -0.3), (0, -0.30, -0.62), (0, -0.05, -0.83)], 0.026, au, False)
    th = ball(1, (0, -0.08, 0.46), (0.42, 0.29, 0.20), stones[0]); torus(0.40, 0.032, (0, -0.10, 0.32), (0, 0, 0), au).scale = (1.02, 0.72, 1); torus(0.29, 0.03, (0, -0.12, 0.62), (0, 0, 0), au).scale = (1, 0.72, 1)
    head = ball(1, (0, -0.10, 0.70), (0.25, 0.20, 0.17), au)
    for a in (-50, -25, 0, 25, 50): ball(0.05, (0.23 * math.sin(math.radians(a)), -0.12, 0.70 + 0.17 * math.cos(math.radians(a))), (0.8, 0.8, 1.2), au, 24)
    for s in (1, -1):
        ball(0.055, (0.17 * s, -0.25, 0.70), material=stones[2], seg=32)
        sweep(smooth([(0.30 * s, -0.1, 0.55), (0.50 * s, -0.16, 0.72), (0.44 * s, -0.16, 0.93), (0.30 * s, -0.12, 1.06)], 8), [0.05, 0.055, 0.045, 0.03], au, 16)
        sweep(smooth([(0.34 * s, 0.0, 0.05), (0.60 * s, -0.14, -0.02), (0.66 * s, -0.16, -0.28), (0.58 * s, -0.14, -0.44)], 8), [0.05, 0.055, 0.045, 0.025], au, 16)
        sweep(smooth([(0.30 * s, 0.0, -0.40), (0.50 * s, -0.12, -0.55), (0.48 * s, -0.14, -0.82), (0.32 * s, -0.12, -1.0)], 8), [0.05, 0.055, 0.045, 0.025], au, 16)
    lathe([(0, 0.10), (0.12, 0.092), (0.22, 0.06), (0.285, 0)], stones[2], loc=(0, -0.08, 1.20), rot=(math.pi / 2, 0, 0)); torus(0.29, 0.045, (0, -0.07, 1.20), material=au)
    group([o for o in bpy.context.scene.objects if o not in before], loc=(0, -0.05, -0.02), scale=1.18)


def _cells(line, widths, spans, stones, y, gap=0.03, h=0.05):
    for i, (a, b) in enumerate(spans): pillow(ribbon(line, widths, a, b, inset=gap), h, 0.06, stones[i % len(stones)], y, step=0.05)


@symbol("high2", 0.94)
def ankh():
    au = AU(); L, T, C = LAPIS(), TURQUOISE(), CARNELIAN()
    ring = smooth([(0, 0.02), (0.30, 0.30), (0.56, 0.72), (0.52, 1.14), (0.24, 1.38), (0, 1.43), (-0.24, 1.38), (-0.52, 1.14), (-0.56, 0.72), (-0.30, 0.30)], 14, True)
    def closed_ribbon(w):
        k = len(ring); out, inn = [], []
        for i, p in enumerate(ring):
            d = (ring[(i + 1) % k] - ring[i - 1]).normalized(); n = Vector((d.y, -d.x)); out.append(p + n * w); inn.append(p - n * w)
        return out, inn[::-1]
    out, inn = closed_ribbon(0.21)
    pillow(out, 0.05, 0.05, au, 0.0, [inn], 0.045, 0.24); wire(out, 0.042, au, y=-0.035); wire(inn, 0.042, au, y=-0.035)
    k = len(ring); line = ring + [ring[0]]; n = 16
    _cells(line, [0.21, 0.21], [(0.055 + 0.89 * i / n, 0.055 + 0.89 * (i + 0.90) / n) for i in range(n)], [L, T, L, C], -0.035, 0.045, 0.05)
    limbs = [([(0.0, 0.0), (1.02, 0.0)], [0.17, 0.19, 0.25, 0.34]), ([(0.0, 0.0), (-1.02, 0.0)], [0.17, 0.19, 0.25, 0.34]), ([(0.0, 0.1), (0.0, -1.32)], [0.18, 0.19, 0.21, 0.25, 0.36])]
    for pts, w in limbs:
        c = smooth(pts, 60); o = ribbon(c, w); pillow(o, 0.05, 0.05, au, -0.01, step=0.05, skirt=0.25); wire(o, 0.042, au, y=-0.045)
        m = 5 if len(w) == 5 else 3; a0 = 0.30 if m == 5 else 0.34
        _cells(c, w, [(a0 + (0.965 - a0) * i / m, a0 + (0.965 - a0) * (i + 0.86) / m) for i in range(m)], [L, T, L, C, L] if m == 5 else [L, C, L], -0.045, 0.055)
    lathe([(0, 0.17), (0.10, 0.16), (0.18, 0.115), (0.235, 0.03), (0.24, 0)], C, loc=(0, -0.09, 0), rot=(math.pi / 2, 0, 0)); torus(0.25, 0.05, (0, -0.10, 0), material=au)
    lathe([(0.34, 0), (0.33, 0.06), (0.0, 0.08)], au, loc=(0, -0.02, 0), rot=(math.pi / 2, 0, 0))
    copies(ball(0.028, material=au, seg=16), [(0.318 * math.cos(a), -0.09, 0.318 * math.sin(a)) for a in (2 * math.pi * i / 26 for i in range(26))])


@symbol("high3", 0.96)
def canopic_jar():
    au, L, T, C = AU(), LAPIS(), TURQUOISE(), CARNELIAN()
    prof = smooth([(0.50, -1.25), (0.545, -1.22), (0.58, -1.05), (0.72, -0.60), (0.86, -0.15), (0.88, 0.08), (0.78, 0.28), (0.62, 0.38), (0.57, 0.42)], 10)
    jar = lathe([(0, -1.25)] + [tuple(p) for p in prof] + [(0, 0.42)], ALABASTER(), 160)
    lathe([(0.50, -1.33), (0.60, -1.32), (0.625, -1.27), (0.60, -1.21), (0.55, -1.19)], au, 128)
    # the inlaid collar round the shoulder: gold rings, staves of stone
    def rad(z): return min(((abs(p.y - z), p.x) for p in prof))[1]
    for z, r in ((0.245, 0.028), (-0.065, 0.028), (0.10, 0.02)): torus(rad(z) + 0.004, r, (0, 0, z), (0, 0, 0), au)
    for zc, h, cyc in ((0.172, 0.12, [L, T]), (0.018, 0.14, [C, L, T, L])):
        r = rad(zc); n = 56; tilt = math.atan2(rad(zc - 0.05) - rad(zc + 0.05), 0.10); q = math.pi * r / n * 0.92
        for j, st in enumerate(cyc):
            copies(lathe([(q * 0.5, -h / 2), (q * 0.9, -h / 2 + 0.01), (q, -h * 0.25), (q, h * 0.25), (q * 0.9, h / 2 - 0.01), (q * 0.5, h / 2)], st, 20),
                   [((r * math.sin(a), -r * math.cos(a), zc), (-tilt, 0, a), 1.0) for a in (2 * math.pi * i / n for i in range(j, n, len(cyc)))])
    lathe([(0.60, 0.40), (0.66, 0.42), (0.67, 0.47), (0.62, 0.51), (0.0, 0.51)], au, 128)
    # falcon stopper: a banded headcloth of gold and lapis, gold face
    outline = smooth([(0.63, 0.50), (0.64, 0.70), (0.61, 0.92), (0.55, 1.12), (0.42, 1.29), (0.22, 1.39), (0.02, 1.42)], 40); bands = 15; k = len(outline) - 1; head = []
    for i in range(bands):
        seg = outline[round(k * i / bands):round(k * (i + 1) / bands) + 1]; m = len(seg) - 1; prof = []
        for j, p in enumerate(seg):
            d = (seg[min(j + 1, m)] - seg[max(j - 1, 0)]).normalized(); q = p + Vector((d.y, -d.x)) * 0.020 * math.sqrt(max(math.sin(math.pi * j / m), 0)); prof.append((max(q.x, 0.0), q.y))
        o = lathe(prof, au if i % 2 == 0 else L, 128); o.location.y = 0.08; head.append(o)
    face = blend([ball(0.40, (0, -0.27, 0.98), (0.92, 1.0, 0.92)), ball(0.36, (0, -0.24, 0.74), (0.95, 0.95, 0.8)),
                  sweep(smooth([(0, -0.42, 1.05), (0, -0.68, 1.02), (0, -0.86, 0.90), (0, -0.89, 0.72)], 8), [0.21, 0.155, 0.095, 0.012])]
                 + [sweep(smooth([(0.10 * s, -0.60, 1.18), (0.26 * s, -0.48, 1.20), (0.36 * s, -0.24, 1.14)], 8), [0.05, 0.075, 0.04]) for s in (1, -1)], 0.014, 7, au)
    head.append(face); jet = surf("obsidian", (0.012, 0.014, 0.022), 0.05, coat=1.0)
    for s in (1, -1):
        head += [ball(0.095, (0.285 * s, -0.485, 1.05), material=jet, seg=48), torus(0.105, 0.026, (0.305 * s, -0.505, 1.05), (math.pi / 2, 0, math.radians(52 * s)), L, 48, 12)]
        head.append(sweep(smooth([(0.335 * s, -0.47, 0.95), (0.365 * s, -0.42, 0.82), (0.36 * s, -0.36, 0.66)], 8), [0.045, 0.055, 0.012], L, 16))
        head.append(sweep(smooth([(0.375 * s, -0.40, 1.03), (0.40 * s, -0.26, 1.00), (0.385 * s, -0.12, 0.98)], 8), [0.03, 0.035, 0.012], L, 16))
    turned(head, 0, 0, -52)


@symbol("high4", 0.96)
def collar():
    au, L, T, C = AU(), LAPIS(), TURQUOISE(), CARNELIAN(); gap = math.radians(40)
    def depth(r): return -0.34 * (r - 0.6)
    def at(r, a, dy=0.0): return Vector((r * math.cos(a), depth(r) + dy, r * math.sin(a) * 0.97))
    def arc(r, n=120): return [math.pi / 2 + gap + (2 * math.pi - 2 * gap) * i / n for i in range(n + 1)]
    r = 0.60; tilt = math.atan(0.34)
    def place(o, r0, angs):
        out = []
        for a in angs:
            radial = (at(r0 + 0.01, a) - at(r0 - 0.01, a)).normalized(); tang = Vector((-math.sin(a), 0, math.cos(a))); m = Matrix((radial, tang, radial.cross(tang))).transposed()
            out.append((at(r0, a), m.to_euler(), 1.0))
        return copies(o, out)
    wire([at(r, a) for a in arc(r)], 0.035, au, False)
    for i, (h, cyc) in enumerate([(0.105, [T]), (0.105, [C]), (0.12, [L]), (0.12, [T]), (0.12, [C]), (0.12, [L, L, L, au])]):
        rc = r + 0.03 + h / 2; n = round((2 * math.pi - 2 * gap) * rc / 0.072); angs = [math.pi / 2 + gap + (2 * math.pi - 2 * gap) * (j + 0.5) / n for j in range(n)]
        for j, st in enumerate(cyc):
            b = lathe([(0.012, -h / 2), (0.026, -h / 2 + 0.004), (0.033, -h / 2 + 0.018), (0.034, 0), (0.033, h / 2 - 0.018), (0.026, h / 2 - 0.004), (0.012, h / 2)], st, 20)
            b.data.transform(Matrix.Rotation(math.pi / 2, 4, "Y")); place(b, rc, angs[j::len(cyc)])
        r += h + 0.045; m = round((2 * math.pi - 2 * gap) * r / 0.045)
        place(ball(0.023, material=au, seg=14), r, [math.pi / 2 + gap + (2 * math.pi - 2 * gap) * (j + 0.5) / m for j in range(m)])
    # drops round the hem
    n = 38; angs = [math.pi / 2 + gap + 0.03 + (2 * math.pi - 2 * gap - 0.06) * (j + 0.5) / n for j in range(n)]
    drop = [(0.0, 0.028), (0.08, 0.045), (0.16, 0.075), (0.23, 0.082), (0.29, 0.058), (0.315, 0.0)]; drop = smooth(drop + [(x, -z) for x, z in drop[-2::-1]], 4)
    for j, st in enumerate([T, L, C, L]):
        for part, mt in ((pillow(drop, 0.055, None, st, 0, step=0.03), st), (wire(drop, 0.014, au, y=0), au)):
            me = baked(part); me.transform(Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))); place(add(me, None, 60), r + 0.02, angs[j::4])
    # terminals: gold lunettes with an inlaid lotus fan
    for s in (1, -1):
        a = math.pi / 2 + s * gap; c = at(1.0, a); out = Vector((s * math.sin(gap) , math.cos(gap))); t = Vector((-out.y * s, out.x * s)) * -1; R = 0.47
        half = [Vector((c.x, c.z)) - Vector((-out.x, out.y)) * 0 + (Vector((-s * math.sin(gap), math.cos(gap))) * math.cos(b) + Vector((s * math.cos(gap), math.sin(gap))) * math.sin(b) * 0.62) * R for b in (math.pi * i / 28 for i in range(29))]
        pillow(half, 0.05, 0.06, au, c.y - 0.01, skirt=0.10); wire(half, 0.032, au, y=c.y - 0.04)
        o = Vector((c.x, c.z)); e1, e2 = Vector((-s * math.sin(gap), math.cos(gap))), Vector((s * math.cos(gap), math.sin(gap)))
        for i in range(7):
            b0, b1 = math.pi * (i + 0.14) / 7, math.pi * (i + 0.86) / 7
            def pt(b, q): return o + (e1 * math.cos(b) + e2 * math.sin(b) * 0.62) * R * q
            pillow([pt(b0, 0.36), pt(b0, 0.84), pt((b0 + b1) / 2, 0.87), pt(b1, 0.84), pt(b1, 0.36)], 0.03, None, [L, C, T][i % 3], c.y - 0.055, step=0.05)
        torus(0.08, 0.025, (o.x + e2.x * 0.07, c.y - 0.05, o.y + e2.y * 0.07), material=au, seg=40, ring=12); ball(0.075, (o.x + e2.x * 0.07, c.y - 0.05, o.y + e2.y * 0.07), (1, .7, 1), C, 32)


def _banded(path, r, bands, mats, collar_mat):
    """A rod in domed sleeves with a gold ring between them."""
    k = len(path) - 1
    for i in range(bands):
        a, b = round(k * i / bands), round(k * (i + 1) / bands); seg = path[a:b + 1]; m = 9
        seg = smooth(seg, 3); prof = [r * (0.93 + 0.10 * math.sin(math.pi * j / m)) for j in range(m + 1)]; sweep(seg, prof, mats[i % len(mats)], 32)
        d = (seg[-1] - seg[-2]).normalized(); t = torus(r * 0.96, r * 0.20, seg[-1], (0, 0, 0), collar_mat, 40, 12); t.rotation_euler = d.to_track_quat("Z", "Y").to_euler()


@symbol("high5", 0.95)
def crook_and_flail():
    au, L, T, C = AU(), LAPIS(), TURQUOISE(), CARNELIAN()
    crook = smooth([(0.86, 0.02, -1.25), (0.42, 0.02, -0.55), (-0.02, 0.02, 0.15), (-0.36, 0.02, 0.70), (-0.50, 0.02, 1.05), (-0.70, 0.02, 1.30), (-1.00, 0.02, 1.32), (-1.20, 0.02, 1.10), (-1.16, 0.02, 0.82), (-1.02, 0.02, 0.66), (-1.06, 0.02, 0.48), (-1.24, 0.02, 0.42)], 12)
    _banded(crook, 0.105, 22, [L, au], au); ball(0.125, crook[0], material=au, seg=40); ball(0.115, crook[-1], material=au, seg=40)
    rod = smooth([(-0.86, -0.24, -1.25), (-0.40, -0.24, -0.50), (0.10, -0.24, 0.31), (0.60, -0.24, 1.12)], 20)
    _banded(rod, 0.105, 13, [au, L], au); ball(0.125, rod[0], material=au, seg=40)
    top = rod[-1]; ball(0.16, top, material=au, seg=48); torus(0.13, 0.03, top, (math.pi / 2, 0, 0.5), au)
    for i, (dx, dz, dy) in enumerate([(0.06, -1.22, -0.10), (0.40, -1.16, 0.0), (0.72, -1.0, 0.10)]):
        d = Vector((dx, dy, dz)); L0 = 0.14; q = d.normalized().to_track_quat("Z", "Y").to_euler(); u = d.normalized(); s = top + u * 0.17
        sizes = [0.062, 0.070, 0.078, 0.086, 0.096]; mats = [L, C, T, C, L]; hh = 0.18
        for w, m in zip(sizes, mats):
            o = lathe([(w * 0.55, 0), (w * 0.72, 0.01), (w * 0.85, 0.05), (w, hh - 0.04), (w * 0.94, hh - 0.01), (w * 0.7, hh)], m, 40, s, q); s = s + u * hh
            t = torus(w * 0.84, w * 0.22, s + u * 0.012, (0, 0, 0), au, 36, 12); t.rotation_euler = q; s = s + u * 0.028
        o = lathe([(0.05, 0), (0.09, 0.03), (0.125, 0.18), (0.13, 0.24), (0.10, 0.28), (0, 0.29)], au, 40, s, q)


if __name__ == "__main__": run("pharaoh")
