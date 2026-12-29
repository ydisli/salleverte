# Midnight: the classic American fruit machine (sevens, bars, bells) in chrome, black and red enamel.
# The first half is a small kit of shapes the other themes import as well.
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from studio import *
import studio, random
import numpy as np
from mathutils.geometry import delaunay_2d_cdt


# ------------------------------------------------------------------ outlines (lists of (x, z))
def bez(p0, p1, p2, p3, n=20):
    return [tuple((1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b + 3 * (1 - t) * t * t * c + t ** 3 * d for a, b, c, d in zip(p0, p1, p2, p3))
            for t in [i / n for i in range(n)]]


def spline(points, n=10, closed=False):
    """Catmull-Rom through the points (2D or 3D)."""
    P = [Vector(p) for p in points]; k = len(P); out = []
    for i in range(k if closed else k - 1):
        a, b, c, d = (P[(i - 1) % k], P[i], P[(i + 1) % k], P[(i + 2) % k]) if closed else (P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, k - 1)])
        for j in range(n):
            t = j / n
            out.append(tuple(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3)))
    if not closed: out.append(tuple(P[-1]))
    return out


def area2(pts): return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))
def ccw(pts): return list(pts) if area2(pts) > 0 else list(pts)[::-1]


def inset(pts, d):
    """Move a closed outline inwards by d (outwards if negative), mitred at the corners."""
    if abs(d) < 1e-9: return list(pts)
    P = np.array(pts, float); prev, nxt = np.roll(P, 1, 0), np.roll(P, -1, 0)
    def nrm(e): e = e / np.maximum(np.linalg.norm(e, axis=1, keepdims=True), 1e-9); return np.stack([-e[:, 1], e[:, 0]], 1)
    a, b = nrm(P - prev), nrm(nxt - P); m = a + b; l = np.maximum((m * m).sum(1, keepdims=True) / 2, 0.15)
    return [tuple(v) for v in P + m / l * d]


def resample(pts, step, closed=True):
    P = np.array(list(pts) + ([pts[0]] if closed else []), float); seg = np.linalg.norm(np.diff(P, axis=0), axis=1); out = []
    for a, b, l in zip(P, P[1:], seg):
        k = max(1, int(round(l / step)))
        if l < step * 0.35 and out and np.linalg.norm(a - np.array(out[-1])) < step * 0.35: continue
        out += [tuple(a + (b - a) * j / k) for j in range(k)]
    return out


def star(R, r, n=5, turn=math.pi / 2):
    return [((R if k % 2 == 0 else r) * math.cos(turn + math.pi * k / n), (R if k % 2 == 0 else r) * math.sin(turn + math.pi * k / n)) for k in range(2 * n)]


def roundrect(w, h, r, n=8):
    out = []
    for cx, cz, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        out += [(cx + r * math.cos(math.radians(a0 + 90 * k / n)), cz + r * math.sin(math.radians(a0 + 90 * k / n))) for k in range(n + 1)]
    return out


# ------------------------------------------------------------------ meshes
def mould(outline, profile, material=None, cap=False, smooth=30.0):
    """Run a moulding round a closed outline. profile: (distance in from the outline, height towards the camera)."""
    pts = ccw(outline); n = len(pts); bm = bmesh.new()
    rows = [[bm.verts.new((x, -h, z)) for x, z in inset(pts, d)] for d, h in profile]
    for a, b in zip(rows, rows[1:]):
        for k in range(n): bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if cap: bm.faces.new(rows[-1])
    return studio._finish(bm, material, smooth)


def half_round(w, h, base=0.0, back=None, n=10):
    """Profile for `mould`: a half-round rim w wide and h high, with an optional side wall going back."""
    p = [(w / 2 - w / 2 * math.cos(math.pi * k / n), base + h * math.sin(math.pi * k / n)) for k in range(n + 1)]
    return ([(0.0, back)] if back is not None else []) + p


def _dist(Q, loops):
    d = np.full(len(Q), 1e9); inside = np.zeros(len(Q), bool)
    for L in loops:
        A = np.array(L, float); B = np.roll(A, -1, 0); E = B - A; ee = np.maximum((E * E).sum(1), 1e-12)
        for s in range(0, len(Q), 4000):
            q = Q[s:s + 4000, None, :]; t = np.clip(((q - A) * E).sum(2) / ee, 0, 1); g = q - (A + t[..., None] * E)
            d[s:s + 4000] = np.minimum(d[s:s + 4000], np.sqrt((g * g).sum(2)).min(1))
            y0, y1 = A[:, 1], B[:, 1]; c = (y0 > q[..., 1]) != (y1 > q[..., 1])
            xi = A[:, 0] + (q[..., 1] - y0) * E[:, 0] / np.where(np.abs(E[:, 1]) < 1e-12, 1e-12, E[:, 1])
            inside[s:s + 4000] ^= ((c & (q[..., 0] < xi)).sum(1) % 2).astype(bool)
    return d, inside


def pillow(outline, height=0.2, width=0.3, material=None, step=0.035, holes=(), y=0.0, back=0.12, relief=None, bend=None, colour=None, smooth=50.0, flat=False):
    """A cushioned sheet: it rises from its outline to `height` over `width`. relief(x, z, d) adds carving, bend(x, y, z) moves the points
    afterwards, colour(x, z, d) -> (n, 3) paints the points (attribute "paint")."""
    loops = [ccw(resample(outline, step))] + [ccw(resample(h, step))[::-1] for h in holes]
    P = [np.array(l) for l in loops]
    lo, hi = P[0].min(0), P[0].max(0); gx = np.arange(lo[0], hi[0], step); gz = np.arange(lo[1], hi[1], step * 0.866)
    G = np.array([(x + (step / 2 if j % 2 else 0), z) for j, z in enumerate(gz) for x in gx])
    d, ins = _dist(G, loops); near = min(width * 0.5, step * 3) if not flat else 0
    G = G[ins & (d > max(step * 0.55, near))]
    rows = []
    if near:
        for f in (0.04, 0.16, 0.38, 0.7):
            for l in loops:
                q = np.array(inset(l, near * f)); dd, ii = _dist(q, loops); rows.append(q[ii & (dd > near * f * 0.93)])
    Q = np.concatenate(P + rows + [G]); nb = sum(len(p) for p in P)
    edges = []; s = 0
    for p in P: edges += [(s + i, s + (i + 1) % len(p)) for i in range(len(p))]; s += len(p)
    v, _, f, ov, _, _ = delaunay_2d_cdt([Vector(q) for q in Q], edges, [], 0, 1e-6)
    V = np.array([tuple(q) for q in v]); c = np.array([V[list(t)].mean(0) for t in f]); _, ok = _dist(c, loops)
    f = [t for t, k in zip(f, ok) if k]
    d, _ = _dist(V, loops); isb = np.array([any(i < nb for i in o) for o in ov]); d[isb] = 0
    t = np.clip(d / width, 0, 1); h = height * (t if flat else np.sqrt(np.maximum(1 - (1 - t) ** 2, 0)))
    if relief is not None: h = h + relief(V[:, 0], V[:, 1], d) * np.clip(d / (step * 1.5), 0, 1)
    X = np.stack([V[:, 0], y - h, V[:, 1]], 1)
    if bend: X = np.stack(bend(X[:, 0], X[:, 1], X[:, 2]), 1)
    bm = bmesh.new(); lay = bm.verts.layers.float_color.new("paint") if colour is not None else None; vs = [bm.verts.new(p) for p in X]
    for tr in f:
        try: bm.faces.new([vs[i] for i in tr])
        except ValueError: pass
    if colour is not None:
        C = colour(V[:, 0], V[:, 1], d)
        for q, k in zip(vs, C): q[lay] = (*k, 1)
    for q in [q for q in bm.verts if not q.link_faces]: bm.verts.remove(q)
    if back:
        r = bmesh.ops.extrude_edge_only(bm, edges=[e for e in bm.edges if e.is_boundary])
        for q in [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]: q.co.y += back
    return studio._finish(bm, material, smooth)


def loft(rings, material=None, caps=True, smooth=40.0, closed=False):
    bm = bmesh.new(); R = [[bm.verts.new(p) for p in r] for r in rings]; n = len(R[0])
    for a, b in zip(R, R[1:] + (R[:1] if closed else [])):
        for k in range(n): bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if caps and not closed: bm.faces.new(R[0]); bm.faces.new(R[-1])
    return studio._finish(bm, material, smooth)


def horn(path, size, material=None, n=20, up=(0, -1, 0), ridge=0.0):
    """Sweep an ellipse along a path. size(t) -> (half width in the picture plane, half thickness). ridge > 0 pinches it into a keel."""
    P = [Vector(p) for p in path]; rings = []; m = len(P) - 1
    for i, p in enumerate(P):
        t = (P[min(i + 1, m)] - P[max(i - 1, 0)]).normalized(); u = Vector(up); u = (u - t * u.dot(t)).normalized(); s = t.cross(u)
        a, b = size(i / m); ring = []
        for k in range(n):
            q = 2 * math.pi * k / n; c, h = math.cos(q), math.sin(q)
            if ridge: h = math.copysign(abs(h) ** (1 + ridge), h)
            ring.append(p + s * a * c + u * b * h)
        rings.append(ring)
    return loft(rings, material, True, 50)


def sheet(rows, material=None, thickness=0.02, sub=1, colours=None):
    """Cloth or a petal: a grid of points with a little thickness."""
    bm = bmesh.new(); lay = bm.verts.layers.float_color.new("paint") if colours else None; R = [[bm.verts.new(p) for p in r] for r in rows]
    if colours:
        for r, c in zip(R, colours):
            for q, k in zip(r, c): q[lay] = (*k, 1)
    for a, b in zip(R, R[1:]):
        for k in range(len(a) - 1): bm.faces.new((a[k], a[k + 1], b[k + 1], b[k]))
    o = studio._finish(bm, material, 180)
    if thickness:
        m = o.modifiers.new("t", "SOLIDIFY"); m.thickness = thickness; m.offset = 0
    if sub: subdivide(o, sub)
    return o


def beads(points, r, material):
    """Many little balls as one mesh. points: 3D, r: a number or one per point."""
    bm = bmesh.new()
    for i, p in enumerate(points):
        bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=r if isinstance(r, (int, float)) else r[i], matrix=Matrix.Translation(p))
    return studio._finish(bm, material, 180)


def threads(paths, r, material, res=1):
    cu = bpy.data.curves.new("threads", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = res; cu.resolution_u = 6
    for pts in paths:
        s = cu.splines.new("NURBS"); s.points.add(len(pts) - 1); s.order_u = min(4, len(pts)); s.use_endpoint_u = True
        for i, p in enumerate(pts): s.points[i].co = (*p, 1)
    o = bpy.data.objects.new("threads", cu); bpy.context.scene.collection.objects.link(o); bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); bpy.data.objects.remove(o); me.materials.clear()
    return add(me, material, 180)


# ------------------------------------------------------------------ cut stones: real facet planes, so light bounces as it does in a stone
def _solid(planes, material, loc, rot, stretch):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=6.0)
    for n, d in planes:
        n = Vector(n).normalized() if not isinstance(n, Vector) else n
        r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=2e-5, plane_co=n * d, plane_no=n, clear_outer=True)
        e = [g for g in r["geom_cut"] if isinstance(g, bmesh.types.BMEdge) and g.is_boundary]
        if len(e) >= 3: bmesh.ops.edgeloop_fill(bm, edges=e)
    o = studio._finish(bm, material, None, "gem"); o.location = loc; o.rotation_euler = rot; o.scale = stretch
    return o


def facets(outline, n=8, table=0.56, crown=0.30, depth=0.86, girdle=0.04):
    """Facet planes of a brilliant with any smooth convex outline: outline(a) -> (x, y) for an angle a."""
    out = []; TAU = 2 * math.pi
    def P(a): return Vector((*outline(a), 0))
    def T(a): return (P(a + 1e-3) - P(a - 1e-3)).normalized()
    def face(a, q, *more):
        n_ = (more[0] - a).cross(q - a) if more else T(a).cross(q - P(a))
        p = a if more else P(a); n_.normalize()
        if n_.dot(p - Vector((0, 0, 0.0))) < 0: n_ = -n_
        out.append((n_, n_.dot(p))); return n_, n_.dot(p)
    g = Vector((0, 0, girdle / 2))
    def shift(planes, dz):   # raise the crown, lower the pavilion, leaving a girdle between
        return [(n_, d + n_.z * dz) for n_, d in planes]
    angles = [TAU * k / n for k in range(n)]; mid = [TAU * (k + 0.5) / n for k in range(n)]; quarter = [TAU * (k + 0.5) / (2 * n) for k in range(2 * n)]
    main = [face(a, P(a) * table + Vector((0, 0, crown))) for a in angles]
    def z_at(pl, p): return min((d - n_.x * p.x - n_.y * p.y) / n_.z for n_, d in pl)
    Q = [P(a) * (0.5 + table / 2 + 0.015) for a in mid]; Q = [Vector((q.x, q.y, z_at(main, q))) for q in Q]
    for i, a in enumerate(quarter): face(a, Q[(i // 2) % n])
    for k in range(n): face(P(angles[k]) * table + Vector((0, 0, crown)), Q[k], P(angles[(k + 1) % n]) * table + Vector((0, 0, crown)))
    up = shift(out, girdle / 2); out.clear(); C = Vector((0, 0, -depth))
    low = [face(a, C) for a in angles]
    R = [P(a) * 0.24 for a in mid]; R = [Vector((q.x, q.y, max((d - n_.x * q.x - n_.y * q.y) / n_.z for n_, d in low))) for q in R]
    for i, a in enumerate(quarter): face(a, R[(i // 2) % n])
    down = shift(out, -girdle / 2); sides = []
    for k in range(48):
        a = TAU * k / 48; t = T(a); n_ = Vector((t.y, -t.x, 0)); n_ = n_ if n_.dot(P(a)) > 0 else -n_; sides.append((n_, n_.dot(P(a))))
    return sides + [(Vector((0, 0, 1)), crown + girdle / 2)] + up + down


def stone(material, outline=None, r=1.0, loc=(0, 0, 0), rot=(math.pi / 2, 0, 0), stretch=(1, 1, 1), **kw):
    s = Vector(stretch) * r
    return _solid(facets(outline or (lambda a: (math.cos(a), math.sin(a))), **kw), material, loc, rot, s)


def gem_mat(name, colour=(1, 1, 1), density=0.0, ior=1.76, fire=0.0):
    """Clear glass with colour that deepens along the path, and optionally split colours (fire) for diamonds."""
    if name in bpy.data.materials: return bpy.data.materials[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; out = nt.nodes["Material Output"]; nt.nodes.remove(nt.nodes["Principled BSDF"])
    def glass(c, i):
        g = nt.nodes.new("ShaderNodeBsdfGlass"); g.inputs["Color"].default_value = (*c, 1); g.inputs["Roughness"].default_value = 0; g.inputs["IOR"].default_value = i; return g.outputs[0]
    def plus(a, b):
        s = nt.nodes.new("ShaderNodeAddShader"); nt.links.new(a, s.inputs[0]); nt.links.new(b, s.inputs[1]); return s.outputs[0]
    surf = plus(plus(glass((1, 0, 0), ior - fire), glass((0, 1, 0), ior)), glass((0, 0, 1), ior + fire)) if fire else glass((1, 1, 1), ior)
    nt.links.new(surf, out.inputs["Surface"])
    if density:
        v = nt.nodes.new("ShaderNodeVolumeAbsorption"); v.inputs["Color"].default_value = (*colour, 1); v.inputs["Density"].default_value = density
        nt.links.new(v.outputs[0], out.inputs["Volume"])
    return m


def DIAMOND(): return gem_mat("diamond", ior=2.417, fire=0.035)


# ------------------------------------------------------------------ extra reflector cards (seen only by metal or only by stones)
def card(direction, size, light, colour=(1, 0.97, 0.93), kind="glossy", dist=7.0):
    """light: how bright the card looks (the key softbox is about 29)."""
    l = bpy.data.lights.new("card", "AREA"); l.shape = "RECTANGLE"; l.size, l.size_y = size; l.energy = light * math.pi * size[0] * size[1]; l.color = colour
    o = bpy.data.objects.new("card", l); o.location = Vector(direction).normalized() * dist; o.rotation_euler = (-o.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(o)
    o.visible_camera = o.visible_diffuse = o.visible_volume_scatter = False
    o.visible_glossy = kind == "glossy"; o.visible_transmission = kind == "stone"
    return o


def metal_cards(k=1.0, tent=1.0):
    """A photographer's tent: dim walls all round the front, brighter windows in them and dark gaps between, so polished metal shows its own colour."""
    t = 0.62 * tent * k
    card((-0.33, -1, 0), (4.4, 9.0), 0.95 * t); card((0.33, -1, 0), (4.4, 9.0), 0.45 * t); card((-1, -0.25, 0.1), (7.0, 9.0), 0.9 * t); card((1, -0.25, 0), (7.0, 9.0), 0.55 * t, (1, 0.94, 0.86))
    card((0, -0.35, 1), (9.0, 6.0), 1.2 * t); card((0, -0.35, -1), (9.0, 6.0), 0.6 * t, (1, 0.90, 0.78))
    card((-0.85, -1, 0.50), (4.2, 5.0), 1.7 * k); card((1.05, -1, 0.15), (1.7, 7.0), 1.6 * k, (1, 0.95, 0.88)); card((0.1, -0.8, -1.0), (6.0, 1.3), 0.9 * k, (1, 0.92, 0.82))


def stone_cards(k=1.0, warm=(1, 0.985, 0.96), back=0.0):
    """Bright and dark sectors in front of a stone: what makes its facets wink. Also lets the sparks through (the studio clamps them)."""
    c = bpy.context.scene.cycles; c.sample_clamp_indirect = 60; c.samples = 420
    for i in range(9):
        a = 2 * math.pi * (i + 0.3) / 9; e = math.radians(28)
        card((math.sin(e) * math.cos(a), -math.cos(e), math.sin(e) * math.sin(a)), (1.9, 1.9), (3.0, 0.9, 1.9)[i % 3] * k, warm, "stone")
    for i in range(11):
        a = 2 * math.pi * (i + 0.1) / 11; e = math.radians(56)
        card((math.sin(e) * math.cos(a), -math.cos(e), math.sin(e) * math.sin(a)), (2.6, 2.9), (2.4, 0.7, 3.2, 1.4)[i % 4] * k, warm, "stone")
    for i in range(7):
        a = 2 * math.pi * (i + 0.6) / 7; e = math.radians(42)
        card((math.sin(e) * math.cos(a), -math.cos(e), math.sin(e) * math.sin(a)), (0.45, 0.45), 60 * k, (1, 1, 1), "stone")
    card((-0.10, -1, 0.10), (2.0, 2.0), 1.1 * k, warm, "stone")
    if back:         # an even glow through the open back of the setting and between the cards, so no facet goes black
        card((0, 1, 0), (16, 16), 0.38 * back, warm, "stone"); card((-0.3, 1, 0.5), (3.0, 3.0), 0.25 * back, warm, "stone"); card((0.4, 1, -0.4), (3.0, 3.0), 0.2 * back, warm, "stone")
        for d in ((0, -1, 0), (1, -0.1, 0), (-1, -0.1, 0), (0, -0.1, 1), (0, -0.1, -1)): card(d, (13, 13), 0.34 * back, warm, "stone", 7.4)
    for i in range(6):
        a = 2 * math.pi * i / 6; card((math.cos(a), -0.12, math.sin(a)), (3.2, 3.2), 1.7 * k, warm, "stone")


def keep_stones_clear():
    """Call last: the metal cards no longer mirror in the stones' tables, which would lay a grey veil over the colour."""
    c = bpy.data.collections.new("stones")
    for o in bpy.context.scene.objects:
        if o.type == "MESH" and o.name.startswith("gem"): c.objects.link(o)
    for q in c.collection_objects: q.light_linking.link_state = "EXCLUDE"
    for o in bpy.context.scene.objects:
        if o.type == "LIGHT" and o.name.startswith("card") and o.visible_glossy: o.light_linking.receiver_collection = c


# ------------------------------------------------------------------ finishes
def random_tint(m, amount=0.35):
    """Every separate thread or bead a slightly different shade."""
    nt = m.node_tree; p = nt.nodes["Principled BSDF"]; c = tuple(p.inputs["Base Color"].default_value)[:3]
    g = nt.nodes.new("ShaderNodeNewGeometry"); r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].color = (*[v * (1 - amount) for v in c], 1); r.color_ramp.elements[1].color = (*[min(1, v * (1 + amount)) for v in c], 1)
    nt.links.new(g.outputs["Random Per Island"], r.inputs["Fac"]); nt.links.new(r.outputs["Color"], p.inputs["Base Color"]); return m


def painted(m, amount=1.0):
    """Take the colour from the "paint" attribute."""
    nt = m.node_tree; a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = "paint"
    nt.links.new(a.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"]); return m


def satin(name, colour):
    if name in bpy.data.materials: return bpy.data.materials[name]
    m = mat(name, colour, 0.34); p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Sheen Weight"].default_value = 0.5; p.inputs["Sheen Roughness"].default_value = 0.35; p.inputs["Sheen Tint"].default_value = (*[min(1, v * 1.6 + 0.12) for v in colour], 1)
    p.inputs["Anisotropic"].default_value = 0.5
    return m


def CHROME(): return mat("chrome", (0.86, 0.86, 0.88), 0.13, 1.0, bump=0.10, bump_scale=1.3, dark=0.85)
def BLACK(): return mat("black_enamel", (0.004, 0.004, 0.005), 0.22, coat=0.25)
def RED(): return mat("red_enamel", (0.42, 0.004, 0.008), 0.16, coat=1.0)


def bow(material, w=1.0, h=0.42, tail=0.8, spread=0.45):
    """A tied ribbon bow about 2w wide, knot at the origin."""
    parts = []
    for s in (-1, 1):
        rows = []
        for i in range(29):       # one loop: out in front, round the end, back behind
            t = i / 28; a = math.pi * 2 * t; q = math.sin(a / 2) ** 0.8
            x = s * w * q; y = -0.24 * math.sin(a) * (0.55 + 0.45 * q) - 0.03; wide = h * (0.26 + 0.74 * q ** 1.3); rise = 0.16 * q ** 1.5
            rows.append([(x * (1 - 0.10 * (2 * v - 1) ** 2), y + 0.05 * (1 - q * 0.75) * math.sin(5 * math.pi * v + s) - 0.05 * q * math.sin(math.pi * v),
                          rise + wide * (v - 0.5)) for v in [j / 12 for j in range(13)]])
        parts.append(sheet(rows, material, 0.022))
        rows = []
        for i in range(17):       # one tail
            t = i / 16; x = s * (0.05 + spread * t ** 0.9); z = -0.05 - tail * t; wd = 0.10 + 0.12 * min(1, t * 1.8)
            y = 0.02 - 0.07 * math.sin(t * 5.5 + s)
            row = []
            for v in [j / 8 for j in range(9)]:
                cut = 0.11 * (1 - abs(2 * v - 1)) * max(0, (t - 0.8) / 0.2)
                row.append((x + (v - 0.5) * 2 * wd * 0.9, y + 0.03 * math.sin(3 * math.pi * v) * (1 - 0.6 * t), z + (v - 0.5) * wd * s * 0.7 + cut))
            rows.append(row)
        parts.append(sheet(rows, material, 0.022))
    rows = []
    for i in range(17):
        a = 2 * math.pi * i / 16
        rows.append([(0.13 * math.cos(a) * (1 + 0.25 * (2 * v - 1) ** 2), -0.06 - 0.14 * math.sin(a) + 0.012 * math.sin(6 * math.pi * v), (v - 0.5) * 0.30) for v in [j / 10 for j in range(11)]])
    parts.append(sheet(rows, material, 0.03))
    return parts


def claws(r, count, material, turn=0.0, size=0.06, reach=0.13, z=0.10, stretch=(1, 1)):
    """Prongs that come up round a stone (stone faces +z before you tilt the group) and grip its edge."""
    parts = []
    for k in range(count):
        a = turn + 2 * math.pi * k / count; d = Vector((math.cos(a) * stretch[0], math.sin(a) * stretch[1], 0)); u = Vector((math.cos(a), math.sin(a), 0))
        path = spline([d * r + u * 0.05 + Vector((0, 0, -0.45)), d * r + u * 0.075 + Vector((0, 0, -0.1)), d * r + u * 0.05 + Vector((0, 0, z * 0.7)), d * r - u * reach + Vector((0, 0, z * 1.5))], 6)
        parts.append(horn(path, lambda t: (size, size * 0.85) if t < 0.95 else (size * 0.6, size * 0.5), material, 14, up=tuple(u)))
        parts.append(ball(size * 0.98, tuple(d * r - u * reach + Vector((0, 0, z * 1.45))), (1, 1, 0.8), material, 24))
    return parts


# ------------------------------------------------------------------ the symbols
@symbol("wild", 1.04)
def wild():
    metal_cards(); stone_cards()
    S = CHROME(); g = []
    out = ccw(star(1.25, 0.66))
    g.append(mould(out, [(0, -0.28), (0, 0.0)] + half_round(0.085, 0.06)[1:] + [(0.09, -0.06)], S))
    g.append(plate(inset(out, 0.08), 0.03, BLACK(), 0.004, holes=[circle(0.60)], y=0.05))
    # the raised star: ten flat facets running up to a ridge
    pts = star(1.06, 0.53); bm = bmesh.new(); lo = [bm.verts.new((x, 0.06, z)) for x, z in pts]; hi = [bm.verts.new((x, -0.03, z)) for x, z in pts]
    for k in range(10):
        j = (k + 1) % 10; bm.faces.new((lo[k], lo[j], hi[j], hi[k]))
        if k % 2 == 0: c = bm.verts.new((pts[k][0] * 0.5, -0.21, pts[k][1] * 0.5)); bm.faces.new((c, hi[k], hi[j])); bm.faces.new((c, hi[k - 1], hi[k]))
    o = studio._finish(bm, S, None); soften(o, 0.012, 3); g.append(o)
    g.append(lathe([(0.40, -0.1), (0.62, -0.1), (0.64, 0.20), (0.625, 0.27), (0.60, 0.29), (0.565, 0.27), (0.54, 0.20), (0.40, -0.05)], S, rot=(math.pi / 2, 0, 0)))
    g.append(beads([(0.665 * math.cos(2 * math.pi * k / 44), -0.13, 0.665 * math.sin(2 * math.pi * k / 44)) for k in range(44)], 0.036, S))
    g.append(stone(DIAMOND(), r=0.57, loc=(0, -0.27, 0), crown=0.32))
    c = claws(0.565, 5, S, math.radians(54), 0.05, 0.10, 0.10); e = group(c, (0, -0.27, 0), (math.pi / 2, 0, 0)); g.append(e)
    group(g, rot=(math.radians(5), math.radians(0), math.radians(-9))); keep_stones_clear()


@symbol("scatter", 0.92)
def scatter():
    metal_cards(); S = CHROME()
    R, r, cx = 1.0, 0.80, 0.40      # crescent: a circle with a circle taken away
    x = (R * R - r * r + cx * cx) / (2 * cx); a = math.acos(x / R); b = math.atan2(math.sqrt(R * R - x * x), x - cx)
    outer = [(R * math.cos(t), R * math.sin(t)) for t in np.linspace(a, 2 * math.pi - a, 120)]
    inner = [(cx + r * math.cos(t), r * math.sin(t)) for t in np.linspace(2 * math.pi - b, b, 90)][1:-1]
    rnd = random.Random(4); H = np.array([(rnd.uniform(-1, 1), rnd.uniform(-1, 1)) for _ in range(1100)])
    def hammered(X, Z, d):
        D = np.sqrt(((np.stack([X, Z], 1)[:, None] - H[None]) ** 2).sum(2)).min(1)      # planished: shallow round hammer marks
        groove = -0.020 * np.exp(-((d - 0.075) / 0.012) ** 2)
        return np.where(d > 0.09, (D ** 2) * 5.0 - 0.003, 0) + groove
    m = pillow(outer + inner, 0.30, 0.34, S, 0.0165, relief=hammered, back=0.14, smooth=80)
    group([m], rot=(0, math.radians(-22), 0))      # the moon alone: a star beside a crescent reads as a flag



def seven_outline():
    p = [(-0.90, 1.0)]
    p += bez((-0.90, 1.0), (-0.55, 0.90), (0.35, 0.90), (0.92, 1.0), 20)[1:]
    p += [(0.92, 1.0)]
    p += bez((0.92, 0.56), (0.60, 0.16), (0.36, -0.25), (0.33, -1.0), 24)
    p += [(0.33, -1.0)]
    p += bez((-0.48, -1.0), (-0.44, -0.35), (-0.18, 0.05), (0.20, 0.36), 24)
    p += bez((0.20, 0.36), (-0.10, 0.31), (-0.46, 0.34), (-0.56, 0.08), 14)
    p += [(-0.56, 0.08), (-0.90, 0.08)]
    return ccw(p)


@symbol("high1", 0.94)
def high1():
    metal_cards(0.7); G = GOLD(); o = seven_outline()
    g = [mould(o, [(0.03, -0.55), (0.0, -0.52), (0.0, -0.02), (0.012, 0.02), (0.045, 0.055), (0.085, 0.06), (0.115, 0.035), (0.125, -0.04)], G, smooth=28)]
    g.append(mould(o, [(0.12, -0.02), (0.15, -0.02)], BLACK()))
    g.append(mould(o, [(0.140, -0.04), (0.143, 0.012), (0.155, 0.026), (0.170, 0.026), (0.180, 0.0)], G, smooth=28))
    g.append(pillow(inset(o, 0.172), 0.085, 0.13, RED(), 0.03, y=0.01))
    group(g, rot=(math.radians(4), 0, math.radians(-17)))


@symbol("high2", 0.95)
def high2():
    metal_cards(1.35); S = CHROME(); g = []; W, H = 2.30, 0.76
    f = "/System/Library/Fonts/Supplemental/Arial Black.ttf"
    for i, z in enumerate((0.81, 0.0, -0.81)):
        o = roundrect(W, H, 0.10)
        p = [mould(o, [(0.02, -0.30), (0, -0.27), (0, 0.0), (0.02, 0.035), (0.05, 0.05), (0.075, 0.04), (0.09, 0.0), (0.095, -0.07)], S),
             pillow(inset(o, 0.085), 0.035, 0.10, BLACK(), 0.05, y=0.05),
             mould(inset(o, 0.120), half_round(0.018, 0.012, -0.018, -0.05), S)]
        for k, (ch, x) in enumerate((("B", -0.64), ("A", -0.015), ("R", 0.625))):
            t = text(ch, f, 0.72, 0.16, 0.034, mat("satin_silver", (0.93, 0.93, 0.94), 0.36, 1.0), y=-0.02, loc=(x, 0)); t.scale = (1.12, 1, 1); p.append(t)
            bb = [Vector(b) for b in t.bound_box]; t.location.z = -(min(b.y for b in bb) + max(b.y for b in bb)) / 2
        g.append(group(p, (0, 0, z), (0, 0, 0)))
    group(g, rot=(math.radians(-7), 0, math.radians(13)))


@symbol("high3", 1.06)
def high3():
    metal_cards(); G = GOLD(); parts = []
    pr = [(0.0, 0.62), (0.16, 0.615), (0.30, 0.58), (0.40, 0.52), (0.465, 0.44), (0.50, 0.34), (0.505, 0.335), (0.525, 0.325), (0.532, 0.305), (0.525, 0.285), (0.508, 0.275),
          (0.525, 0.12), (0.56, -0.06), (0.615, -0.22), (0.66, -0.31), (0.68, -0.32), (0.70, -0.34), (0.705, -0.36), (0.695, -0.385), (0.70, -0.39), (0.79, -0.50), (0.88, -0.575),
          (0.925, -0.60), (0.945, -0.63), (0.94, -0.665), (0.91, -0.685), (0.87, -0.67), (0.76, -0.56), (0.62, -0.36), (0.50, -0.05), (0.45, 0.30), (0.30, 0.50), (0.0, 0.54)]
    parts.append(lathe(pr, G, 160, smooth=28))
    parts.append(beads([(0.548 * math.cos(2 * math.pi * k / 56), 0.548 * math.sin(2 * math.pi * k / 56), 0.225) for k in range(56)], 0.026, G))
    parts.append(beads([(0.745 * math.cos(2 * math.pi * k / 70), 0.745 * math.sin(2 * math.pi * k / 70), -0.425) for k in range(70)], 0.024, G))
    parts.append(lathe([(0, 0.76), (0.08, 0.755), (0.12, 0.72), (0.09, 0.68), (0.13, 0.65), (0.20, 0.625), (0.20, 0.58), (0, 0.58)], G))
    parts.append(torus(0.13, 0.045, (0, 0, 0.86), (math.pi / 2, 0, 0.3), G))
    parts.append(cylinder(0.035, 0.7, (0, 0, -0.45), material=G)); parts.append(ball(0.20, (0, 0, -0.80), (1, 1, 0.95), G)); parts.append(cylinder(0.075, 0.08, (0, 0, -1.0), material=G, bevel=0.02))
    b = group(bow(satin("ribbon", (0.50, 0.006, 0.012)), 0.72, 0.46, 0.72, 0.52), (0.0, -0.30, 0.74), (math.radians(8), 0, 0)); parts.append(b)
    group(parts, rot=(math.radians(-17), math.radians(9), 0))


@symbol("high4", 0.98)
def high4():
    m = mat("cherry", (0.36, 0.004, 0.010), 0.13, coat=1.0, sss=0.12, sss_color=(1.0, 0.10, 0.05)); nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 2.2; n.inputs["Detail"].default_value = 6; r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = 0.35, 0.68
    r.color_ramp.elements[0].color = (0.20, 0.002, 0.008, 1); r.color_ramp.elements[1].color = (0.56, 0.010, 0.010, 1)
    nt.links.new(n.outputs["Fac"], r.inputs["Fac"]); nt.links.new(r.outputs["Color"], p.inputs["Base Color"])
    stem = mat("stem", (0.16, 0.22, 0.035), 0.42, bump=0.3, bump_scale=30); wood = mat("twig", (0.15, 0.075, 0.03), 0.6, bump=0.5, bump_scale=25)
    top = Vector((0.16, 0.0, 1.12))
    for (x, z, R, tilt, yy) in ((-0.56, -0.38, 0.60, 0.20, -0.08), (0.60, -0.52, 0.57, -0.24, 0.10)):
        prof = []
        for k in range(49):
            a = math.pi * k / 48; q = R * (1 + 0.05 * math.sin(a) ** 2)
            prof.append((q * math.sin(a), R * 0.95 * math.cos(a) - 0.24 * R * math.exp(-(a / 0.30) ** 2) + 0.03 * R * math.exp(-((math.pi - a) / 0.16) ** 2)))
        o = lathe(prof, m, 96, smooth=180)
        for v in o.data.vertices:         # the faint seam down one side
            c = math.atan2(v.co.y, v.co.x) + 1.15; k = 1 - 0.022 * math.exp(-(c / 0.10) ** 2); v.co.x *= k; v.co.y *= k
        o.location = (x, yy, z); o.rotation_euler = (math.radians(20), tilt, 0); bpy.context.view_layer.update()
        a = o.matrix_world @ Vector((0, 0, R * 0.70)); d = (o.matrix_world.to_3x3() @ Vector((0, 0, 1)))
        tube([a, a + d * 0.30, a + d * 0.62 + (top - a) * 0.10, (a + top) / 2 + d * 0.22, top + Vector((-0.04 if x < 0 else 0.04, 0, -0.16)), top], 0.036, stem, taper=[1.3, 1.0, 0.92, 0.95, 1.1, 1.7])
    horn(spline([top + Vector((-0.13, 0, 0.03)), top + Vector((0, -0.01, 0.045)), top + Vector((0.14, 0, 0.09))], 6), lambda t: (0.065 + 0.03 * math.sin(math.pi * t), 0.06), wood, 14)
    # leaf
    L = 1.18; half = [(0, 0), (0.10, 0.10), (0.30, 0.235), (0.55, 0.275), (0.80, 0.20), (1.02, 0.075), (L, 0.0)]
    up = spline(half, 14); up = [(x, z + (0.018 * ((i % 5) / 5.0) if 6 < i < len(up) - 5 else 0)) for i, (x, z) in enumerate(up)]
    out = up + [(x, -z) for x, z in up[-2:0:-1]]
    def vein(X, Z, d):
        v = 0.030 * np.exp(-(Z / 0.016) ** 2); s = (X - np.abs(Z) * 0.85) / 0.135; f = np.abs(s - np.round(s)) * 0.135
        return -v - 0.016 * np.exp(-(f / 0.011) ** 2) * np.clip(np.abs(Z) / 0.03, 0, 1) + 0.014 * np.cos(2 * np.pi * s) * -1
    def green(X, Z, d):
        s = (X - np.abs(Z) * 0.85) / 0.135; f = np.abs(s - np.round(s)) * 0.135; k = np.clip(np.exp(-(Z / 0.018) ** 2) + 0.55 * np.exp(-(f / 0.010) ** 2), 0, 1)[:, None]
        return np.array([0.035, 0.150, 0.018]) * (1 - k) + np.array([0.20, 0.36, 0.07]) * k
    lm = painted(mat("leaf", (0.05, 0.2, 0.03), 0.30, coat=0.35, sss=0.08, sss_color=(0.3, 0.7, 0.1)))
    lf = pillow(out, 0.03, 0.05, lm, 0.016, back=0.012, relief=vein, colour=green, smooth=80, bend=lambda x, y, z: (x, y - 0.22 * np.abs(z) ** 1.2 * 1.4 + 0.30 * (x / L) ** 2, z - 0.20 * (x / L) ** 2))
    lf.location = top + Vector((-0.02, -0.04, 0.02)); lf.rotation_euler = (math.radians(28), math.radians(4), math.radians(6)); lf.scale = (0.95, 0.95, 1.05)


@symbol("high5", 0.92)
def high5():
    metal_cards(1.1); S = mat("shoe", (0.80, 0.80, 0.82), 0.20, 1.0, bump=0.07, bump_scale=5, dark=0.85)
    half = [(0, -0.80), (0.36, -0.745), (0.66, -0.50), (0.785, -0.10), (0.755, 0.30), (0.63, 0.66), (0.525, 0.88)]
    c = spline([(-x, z) for x, z in half[:0:-1]] + half, 14); n = len(c); mids = []
    for i, p in enumerate(c):
        a, b = Vector(c[max(i - 1, 0)]), Vector(c[min(i + 1, n - 1)]); t = (b - a).normalized(); s = Vector((-t.y, t.x)); k = 1 - abs(2 * i / (n - 1) - 1)
        mids.append((Vector(p), t, 0.155 + 0.065 * min(1, k * 1.5) ** 0.8, s, i / (n - 1)))
    def section(m, t, w, s, f, thin=1.0):
        q = min(f, 1 - f); g = 0.075 * min(1, max(0, (q - 0.045) / 0.02)) * min(1, max(0, (abs(f - 0.5) - 0.075) / 0.02)); h = 0.10 * thin
        prof = [(-1, -0.22), (-1, h - 0.10)] + [(-1 + 0.36 * (1 - math.cos(a)) * 1.0, h - 0.10 + 0.10 * math.sin(a)) for a in np.linspace(0.2, math.pi / 2, 8)]
        prof += [(-0.44, h), (-0.41, h - g * 0.12), (-0.33, h - g * 0.9), (-0.30, h - g), (0.30, h - g), (0.33, h - g * 0.9), (0.41, h - g * 0.12), (0.44, h)]
        prof += [(-u, z) for u, z in prof[9::-1]]
        return [(m.x + s.x * w * u, -z, m.y + s.y * w * u) for u, z in prof]
    rings = []
    for q in np.linspace(math.pi / 2 * 0.96, 0.12, 9): m, t, w, s, f = mids[0]; rings.append(section(m - t * w * 0.8 * math.sin(q), t, w * math.cos(q) ** 0.8, s, f, 1 - 0.35 * math.sin(q) ** 4))
    rings += [section(*x) for x in mids]
    for q in np.linspace(0.12, math.pi / 2 * 0.96, 9): m, t, w, s, f = mids[-1]; rings.append(section(m + t * w * 0.8 * math.sin(q), t, w * math.cos(q) ** 0.8, s, f, 1 - 0.35 * math.sin(q) ** 4))
    o = loft(rings, S, True, 32); dark = mat("hole", (0.012, 0.011, 0.010), 0.7)
    for i in [int(f * (n - 1)) for f in (0.115, 0.195, 0.275, 0.355, 0.645, 0.725, 0.805, 0.885)]:
        m, t, w, s, f = mids[i]; h = ccw([tuple(m + t * a * 0.074 + s * b * 0.052) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        q = mould(h, [(-0.012, 0.018), (-0.006, 0.034), (0.004, 0.036), (0.012, 0.024)], S, smooth=20); r = mould(h, [(0.008, 0.0275), (0.012, 0.0275)], dark, cap=True); q.parent = r.parent = o
    o.rotation_euler = (math.radians(6), 0, math.radians(14))


if __name__ == "__main__": run("midnight")
