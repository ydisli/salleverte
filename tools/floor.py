# The casino round the roulette table: a run of salons in one style (green silk, mahogany, black
# marble, crystal), joined by tall openings so each room looks through into the next. Executed by
# blender_scene.py at the end of the scene build, in its namespace (box, cyl, materials, table and
# machine builders...). Blender coordinates: x to the right, y away from the entrance, z up; the felt
# is z = 0, the carpet z = FLOOR. The playable tables stand where scene_spec.json puts them.
#
#   y 26          +----------------------+--------------------------+
#                 |  salon prive (poker) |                          |
#   y 12 +--------+--------[ arch ]------+   salle des machines     |
#        | salon  |  grand salon          |   x 9..33  y -7..26      |
#        | des    |  (wheels, dice)       |                          |
#        | cartes |  x -9..9  y -5..12     |                          |
#   y -5 +--------+----[ arch ]----------+                          |
#      x -27..-9  |  foyer, cage  |        +--------------------------+ y -7
#   y -15         +---[doors]-----+

# rooms: x0, x1, y0, y1, ceiling height above the carpet, coffer inset (None = flat ceiling)
ROOMS = {
    "grand":    (-9.0, 9.0, -5.0, 12.0, 5.6, 1.8),
    "cartes":   (-27.0, -9.0, -5.0, 12.0, 4.8, 1.6),
    "prive":    (-9.0, 9.0, 12.0, 26.0, 4.8, 1.6),
    "machines": (9.0, 33.0, -7.0, 26.0, 5.0, 2.2),
    "foyer":    (-8.0, 8.0, -15.0, -5.0, 4.6, 1.6),
}
COFFER_RISE = 0.7
T = 0.2                                          # half a wall's thickness


def room_at(x, y):
    for n, (x0, x1, y0, y1, h, c) in ROOMS.items():
        if x0 <= x <= x1 and y0 <= y <= y1:
            return n
    return None


def ceil_at(x, y):
    n = room_at(x, y)
    if n is None:
        return FLOOR + 5.6
    x0, x1, y0, y1, h, c = ROOMS[n]
    z = FLOOR + h
    if c is not None and x0 + c <= x <= x1 - c and y0 + c <= y <= y1 - c:
        z += COFFER_RISE
    return z


def slab(name, x0, x1, y0, y1, z0, z1, mat, bevel=0.0):
    return box(name, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)), mat, bevel=bevel)


crystal = emissive("crystal", (1.0, 0.85, 0.65), 11.0)
ceiling = principled("ceiling_dark", (0.020, 0.015, 0.011), rough=0.7)
plaster = principled("ceiling_plaster", (0.035, 0.028, 0.02), rough=0.8)
cardstock = principled("cardstock_fl", (0.80, 0.78, 0.74), rough=0.55)
deckback = principled("deck_back_fl", (0.32, 0.03, 0.03), rough=0.4)
foyer_marble = principled("foyer_marble", (0.30, 0.26, 0.21), rough=0.12, coat=0.6)
cove = emissive("cove", (1.0, 0.62, 0.32), 0.9)
lamp_shade = emissive("lamp_shade", (1.0, 0.66, 0.36), 7.0)
WARMS = (1.0, 0.7, 0.42)

# ---------------------------------------------------------------- room dressing switches
# marble: polished black marble walkways round carpet islands; mirrors: aged glass in alternate wall panels;
# drapes: velvet curtains tied back at every opening; carpet: the woven regency lattice (tools/gen_carpet.swift);
# palms: kentia palms in brass urns by the arches and in the corners. ROOM_RICH picks a set for previews.
RICH = set(os.environ.get("ROOM_RICH", "marble,mirrors,drapes,carpet,palms").split(","))

if "carpet" in RICH and os.path.exists(os.path.join(ROOT, "build_assets", "carpet.png")):
    _n = carpet.node_tree.nodes; _l = carpet.node_tree.links
    for _k in list(_n):
        if _k.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"): _n.remove(_k)
    _tc = _n.new("ShaderNodeTexCoord"); _mp = _n.new("ShaderNodeMapping"); _mp.inputs["Scale"].default_value = (1 / 0.9, 1 / 0.9, 1)
    _im = _n.new("ShaderNodeTexImage"); _im.image = bpy.data.images.load(os.path.join(ROOT, "build_assets", "carpet.png")); _im.interpolation = "Cubic"
    _l.new(_tc.outputs["Object"], _mp.inputs["Vector"]); _l.new(_mp.outputs["Vector"], _im.inputs["Vector"])
    _dk = _n.new("ShaderNodeMix"); _dk.data_type = "RGBA"; _dk.blend_type = "MULTIPLY"; _dk.inputs[0].default_value = 1.0
    _dk.inputs[7].default_value = (0.50, 0.44, 0.44, 1)
    _l.new(_im.outputs["Color"], _dk.inputs[6]); _l.new(_dk.outputs[2], _n["Principled BSDF"].inputs["Base Color"])
    _pile = _n.new("ShaderNodeTexNoise"); _pile.inputs["Scale"].default_value = 900.0; _pile.inputs["Detail"].default_value = 2.0
    _bp = _n.new("ShaderNodeBump"); _bp.inputs["Strength"].default_value = 0.25
    _l.new(_tc.outputs["Object"], _pile.inputs["Vector"]); _l.new(_pile.outputs["Fac"], _bp.inputs["Height"])
    _l.new(_bp.outputs["Normal"], _n["Principled BSDF"].inputs["Normal"])
    _n["Principled BSDF"].inputs["Sheen Weight"].default_value = 0.0; _n["Principled BSDF"].inputs["Roughness"].default_value = 0.95

# polished black marble with pale veins: noise-warped bands, thin and sparse
floor_marble = principled("floor_marble", (0.010, 0.009, 0.008), rough=0.06, coat=0.7)
_n = floor_marble.node_tree.nodes; _l = floor_marble.node_tree.links
_tc = _n.new("ShaderNodeTexCoord"); _wv = _n.new("ShaderNodeTexWave"); _wv.inputs["Scale"].default_value = 0.35
_wv.inputs["Distortion"].default_value = 14.0; _wv.inputs["Detail"].default_value = 6.0; _wv.inputs["Detail Scale"].default_value = 1.6
_l.new(_tc.outputs["Object"], _wv.inputs["Vector"])
_vr = _n.new("ShaderNodeValToRGB"); _e = _vr.color_ramp.elements
_e[0].position = 0.0; _e[0].color = (0.20, 0.19, 0.17, 1); _e[1].position = 0.035; _e[1].color = (0.010, 0.009, 0.008, 1)
_l.new(_wv.outputs["Fac"], _vr.inputs["Fac"]); _l.new(_vr.outputs["Color"], _n["Principled BSDF"].inputs["Base Color"])
aged_mirror = principled("aged_mirror", (0.36, 0.32, 0.27), rough=0.03, metal=1.0)
_n = aged_mirror.node_tree.nodes; _l = aged_mirror.node_tree.links
_fx = _n.new("ShaderNodeTexNoise"); _fx.inputs["Scale"].default_value = 6.0; _fx.inputs["Detail"].default_value = 10.0
_fr = _n.new("ShaderNodeValToRGB"); _fr.color_ramp.elements[0].position = 0.45; _fr.color_ramp.elements[0].color = (0.36, 0.32, 0.27, 1)
_fr.color_ramp.elements[1].position = 0.75; _fr.color_ramp.elements[1].color = (0.10, 0.085, 0.065, 1)      # foxing at the silvering
_l.new(_fx.outputs["Fac"], _fr.inputs["Fac"]); _l.new(_fr.outputs["Color"], _n["Principled BSDF"].inputs["Base Color"])
velvet = principled("velvet_drape", (0.15, 0.012, 0.014), rough=0.75, sheen=1.0)

# ---------------------------------------------------------------- floors and ceilings
ISLAND = {"grand": (2.2, 2.2, 3.4, 1.6), "cartes": (1.6,) * 4, "prive": (1.6,) * 4, "machines": (1.5,) * 4}   # left, right, front, back     # marble walkway round each room's carpet
for n, (x0, x1, y0, y1, h, c) in ROOMS.items():
    if "marble" in RICH:
        slab(f"floor_{n}", x0 - T, x1 + T, y0 - T, y1 + T, FLOOR - 0.1, FLOOR, foyer_marble if n == "foyer" else floor_marble)
        if n != "foyer":
            il, ir, i_f, ib = ISLAND[n]; cx0, cx1, cy0, cy1 = x0 + il, x1 - ir, y0 + i_f, y1 - ib
            slab(f"carpet_{n}", cx0, cx1, cy0, cy1, FLOOR - 0.01, FLOOR + 0.006, carpet)
            for (a0, a1, b0, b1) in [(cx0 - 0.04, cx1 + 0.04, cy0 - 0.04, cy0), (cx0 - 0.04, cx1 + 0.04, cy1, cy1 + 0.04),
                                     (cx0 - 0.04, cx0, cy0, cy1), (cx1, cx1 + 0.04, cy0, cy1)]:
                slab(f"carpet_edge_{n}_{a0:.1f}_{b0:.1f}", a0, a1, b0, b1, FLOOR - 0.01, FLOOR + 0.008, aged_brass)
    else:
        slab(f"floor_{n}", x0 - T, x1 + T, y0 - T, y1 + T, FLOOR - 0.1, FLOOR, foyer_marble if n == "foyer" else carpet)
    zc = FLOOR + h
    if c is None:
        slab(f"ceil_{n}", x0, x1, y0, y1, zc, zc + 0.1, ceiling)
        continue
    # a ring of flat ceiling round a raised coffer with a cornice, a hidden cove light and a beam grid
    for (a0, a1, b0, b1, k) in [(x0, x1, y0, y0 + c, "s"), (x0, x1, y1 - c, y1, "n"), (x0, x0 + c, y0 + c, y1 - c, "w"), (x1 - c, x1, y0 + c, y1 - c, "e")]:
        slab(f"ceil_{n}_{k}", a0, a1, b0, b1, zc, zc + 0.1, ceiling)
    cx0, cx1, cy0, cy1 = x0 + c, x1 - c, y0 + c, y1 - c
    zt = zc + COFFER_RISE
    slab(f"coffer_top_{n}", cx0, cx1, cy0, cy1, zt, zt + 0.1, plaster)
    for (k, a0, a1, b0, b1) in [("s", cx0, cx1, cy0 - 0.06, cy0), ("n", cx0, cx1, cy1, cy1 + 0.06), ("w", cx0 - 0.06, cx0, cy0, cy1), ("e", cx1, cx1 + 0.06, cy0, cy1)]:
        slab(f"coffer_{n}_{k}", a0, a1, b0, b1, zc, zt, ceiling)
    for (k, a0, a1, b0, b1) in [("s", cx0, cx1, cy0, cy0 + 0.3), ("n", cx0, cx1, cy1 - 0.3, cy1), ("w", cx0, cx0 + 0.3, cy0, cy1), ("e", cx1 - 0.3, cx1, cy0, cy1)]:
        slab(f"coffer_ledge_{n}_{k}", a0, a1, b0, b1, zc - 0.03, zc + 0.12, mahogany, bevel=0.01)
        slab(f"coffer_cove_{n}_{k}", a0, a1, b0, b1, zc + 0.12, zc + 0.13, cove)
    nx, ny = max(2, int((cx1 - cx0) / 2.4)), max(2, int((cy1 - cy0) / 2.4))
    for i in range(nx + 1):
        x = cx0 + i * (cx1 - cx0) / nx
        slab(f"beam_x_{n}_{i}", x - 0.09, x + 0.09, cy0, cy1, zt - 0.28, zt, mahogany)
    for j in range(ny + 1):
        y = cy0 + j * (cy1 - cy0) / ny
        slab(f"beam_y_{n}_{j}", cx0, cx1, y - 0.09, y + 0.09, zt - 0.27, zt, mahogany)   # a little shallower: no shared face where they cross
    for i in range(nx + 1):                     # a turned boss where the beams cross
        for j in range(ny + 1):
            x, y = cx0 + i * (cx1 - cx0) / nx, cy0 + j * (cy1 - cy0) / ny
            slab(f"beam_boss_{n}_{i}_{j}", x - 0.15, x + 0.15, y - 0.15, y + 0.15, zt - 0.32, zt - 0.27, mahogany, bevel=0.02)



# ---------------------------------------------------------------- mouldings
def _P(u, v, z, along_x):
    return (u, v, z) if along_x else (v, u, z)


def _arc(cx, cz, r, a0, a1, n=6):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * k / n)), cz + r * math.sin(math.radians(a0 + (a1 - a0) * k / n))) for k in range(n + 1)]


def _finish(name, bm, mat, sharp=35):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(sharp):
            e.smooth = False
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return obj_from_mesh(name, me, mat)


def moulding(name, u0, u1, at, along_x, prof, mat, sides=(-1, 1), z0=0.0, face=None):
    """A straight run of moulding on a wall. prof is its cross-section as (projection from the wall face,
    height) pairs, from the top at the wall round to the bottom at the wall; ends are capped."""
    for side in sides:
        bm = bmesh.new()
        fv = (at + side * T) if face is None else face
        r0 = [bm.verts.new(_P(u0, fv + side * d, z0 + z, along_x)) for (d, z) in prof]
        r1 = [bm.verts.new(_P(u1, fv + side * d, z0 + z, along_x)) for (d, z) in prof]
        for k in range(len(prof) - 1):
            bm.faces.new((r0[k], r0[k + 1], r1[k + 1], r1[k]))
        bm.faces.new(r0)
        bm.faces.new(r1[::-1])
        _finish(f"{name}_{side}", bm, mat)


def wall_frame(name, u0, u1, z0, z1, fv, side, along_x, prof, mat):
    """A mitred picture-frame moulding round a rectangle on a wall face: prof is (inset, projection)
    pairs from the outer edge at the wall over to the inner edge at the wall."""
    bm = bmesh.new()
    loops = []
    for (w, d) in prof:
        v = fv + side * d
        loops.append([bm.verts.new(_P(a, v, b, along_x)) for (a, b) in
                      ((u0 + w, z0 + w), (u1 - w, z0 + w), (u1 - w, z1 - w), (u0 + w, z1 - w))])
    for A, Bv in zip(loops, loops[1:]):
        for k in range(4):
            bm.faces.new((A[k], A[(k + 1) % 4], Bv[(k + 1) % 4], Bv[k]))
    _finish(name, bm, mat)


def plan_extrude(name, pts, z0, z1, cu, fv, side, along_x, mat):
    """A vertical prism from a plan section given as (offset along the wall, projection) pairs."""
    bm = bmesh.new()
    lo = [bm.verts.new(_P(cu + a, fv + side * d, z0, along_x)) for (a, d) in pts]
    hi = [bm.verts.new(_P(cu + a, fv + side * d, z1, along_x)) for (a, d) in pts]
    for k in range(len(pts) - 1):
        bm.faces.new((lo[k], lo[k + 1], hi[k + 1], hi[k]))
    bm.faces.new(lo)
    bm.faces.new(hi[::-1])
    return _finish(name, bm, mat)


# cross-sections (metres)
def _cornice():
    p = [(0.0, 0.0), (0.30, 0.0), (0.30, -0.035), (0.275, -0.045)]
    p += _arc(0.275, -0.085, 0.04, 90, -30, 5)[1:]            # ovolo
    p += [(0.24, -0.12)]
    p += _arc(0.17, -0.12, 0.07, 0, -90, 6)[1:]               # cove (seen from below it reads as a hollow)
    p += [(0.16, -0.20), (0.14, -0.205)]
    p += _arc(0.14, -0.225, 0.02, 90, -90, 6)[1:]             # bead
    p += [(0.11, -0.245), (0.09, -0.25)]
    p += _arc(0.02, -0.25, 0.07, 0, -90, 6)[1:]               # bed cove into the frieze
    p += [(0.0, -0.32)]
    return p


CORNICE = _cornice()
DADO = [(0.0, 0.07), (0.012, 0.07), (0.018, 0.064)] + _arc(0.022, 0.035, 0.026, 80, -80, 8)[1:] + [(0.014, 0.004), (0.014, 0.0), (0.0, 0.0)]
SKIRT = [(0.0, 0.22), (0.008, 0.22), (0.012, 0.215)] + _arc(0.012, 0.19, 0.022, 90, 0, 4)[1:] + [(0.034, 0.17), (0.034, 0.03), (0.04, 0.02), (0.04, 0.0), (0.0, 0.0)]
PANEL = [(0.0, 0.0), (0.0, 0.008), (0.008, 0.016)] + [(0.008 + 0.022 * (1 - math.cos(math.radians(a))), 0.016 + 0.012 * math.sin(math.radians(a))) for a in range(15, 181, 15)] + [(0.05, 0.006), (0.055, 0.0)]
SMALL = [(0.0, 0.0), (0.0, 0.006), (0.006, 0.012), (0.014, 0.014), (0.02, 0.01), (0.024, 0.004), (0.026, 0.0)]


def _flutes(width=0.26, proj=0.06, n=5, fw=0.034, depth=0.012):
    pts = [(-width / 2, 0.0), (-width / 2, proj)]
    fill = (width - n * fw) / (n + 1)
    x = -width / 2 + fill
    for k in range(n):
        pts.append((x, proj))
        for a in range(10, 171, 20):
            t = math.radians(a)
            pts.append((x + fw / 2 - fw / 2 * math.cos(t), proj - depth * math.sin(t)))
        pts.append((x + fw, proj))
        x += fw + fill
    pts += [(width / 2, proj), (width / 2, 0.0)]
    return pts


FLUTED = _flutes()
PIL_BASE = [(0.0, 0.26), (0.085, 0.26)] + _arc(0.085, 0.24, 0.02, 90, -90, 6)[1:] + [(0.10, 0.2), (0.10, 0.0), (0.0, 0.0)]
PIL_CAP = [(0.0, 0.0), (0.12, 0.0), (0.12, -0.03), (0.105, -0.035)] + _arc(0.105, -0.075, 0.04, 90, 180, 5)[1:] + [(0.065, -0.11), (0.075, -0.12), (0.075, -0.14), (0.0, -0.14)]


def pilaster(name, p, at, along_x, z0, z1, sides=(-1, 1)):
    """A fluted mahogany pilaster with a moulded base and a brass capital."""
    for side in sides:
        fv = at + side * T
        plan_extrude(f"{name}_shaft_{side}", FLUTED, z0 + 0.26, z1 - 0.14, p, fv, side, along_x, mahogany)
        moulding(f"{name}_base", p - 0.16, p + 0.16, at, along_x, PIL_BASE, mahogany, sides=(side,), z0=z0)
        moulding(f"{name}_cap", p - 0.17, p + 0.17, at, along_x, PIL_CAP, aged_brass, sides=(side,), z0=z1)


# the silk: a tone-on-tone regency stripe, satin bands alternating with a matte ground
_sn = cream.node_tree.nodes; _sl = cream.node_tree.links
_tc = _sn.new("ShaderNodeTexCoord"); _sx = _sn.new("ShaderNodeSeparateXYZ")
_sl.new(_tc.outputs["Object"], _sx.inputs["Vector"])
_su = _sn.new("ShaderNodeMath"); _su.operation = "ADD"
_sl.new(_sx.outputs["X"], _su.inputs[0]); _sl.new(_sx.outputs["Y"], _su.inputs[1])
_sw = _sn.new("ShaderNodeMath"); _sw.operation = "PINGPONG"; _sw.inputs[1].default_value = 0.032
_sl.new(_su.outputs[0], _sw.inputs[0])
_ss = _sn.new("ShaderNodeMapRange"); _ss.inputs["From Min"].default_value = 0.014; _ss.inputs["From Max"].default_value = 0.018
_sl.new(_sw.outputs[0], _ss.inputs["Value"])
_rr = _sn.new("ShaderNodeMapRange"); _rr.inputs["To Min"].default_value = 0.55; _rr.inputs["To Max"].default_value = 0.42
_sl.new(_ss.outputs["Result"], _rr.inputs["Value"])
_sl.new(_rr.outputs["Result"], _sn["Principled BSDF"].inputs["Roughness"])
_sc = _sn.new("ShaderNodeMix"); _sc.data_type = "RGBA"
_sc.inputs[6].default_value = (0.029, 0.044, 0.033, 1); _sc.inputs[7].default_value = (0.032, 0.048, 0.036, 1)
_sl.new(_ss.outputs["Result"], _sc.inputs[0])
_sl.new(_sc.outputs[2], _sn["Principled BSDF"].inputs["Base Color"])

def drape(name, edge, out, v, side, along_x, top):
    """A velvet curtain hanging beside an opening: 1.1 m of cloth from a brass pole at `top`, deep vertical folds,
    gathered by a tie-back at 1.05 m into the jamb, flaring again to the floor. `edge` is the opening's edge
    along the wall, `out` the direction away from the opening, `v` the line it hangs on."""
    nu, nv, W = 44, 60, 1.10
    bm = bmesh.new(); grid = []
    for j in range(nv + 1):
        t = j / nv; z = top - (top - FLOOR) * t
        tie = FLOOR + 1.05
        if z >= tie: g = 1.0 - 0.68 * ((top - z) / (top - tie)) ** 1.6       # narrows down to the tie-back
        else: g = 0.32 + 0.26 * ((tie - z) / (tie - FLOOR)) ** 1.2              # and flares below it
        row = []
        for i in range(nu + 1):
            s_ = i / nu
            u = edge - out * 0.22 + out * W * s_ * g
            depth = (0.045 + 0.05 * (1 - g)) * math.sin(2 * math.pi * s_ * 7.0 + 0.4 * t)
            vv = v + side * (0.06 + depth)
            row.append(bm.verts.new(_P(u, vv, z, along_x)))
        grid.append(row)
    for j in range(nv):
        for i in range(nu):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    for poly in me.polygons: poly.use_smooth = True
    o = obj_from_mesh(name, me, velvet)
    sm = o.modifiers.new("thick", "SOLIDIFY"); sm.thickness = 0.012
    sb = o.modifiers.new("sub", "SUBSURF"); sb.levels = 1; sb.render_levels = 1
    # tie-back cord and the pole
    tu = edge - out * 0.04
    tube(f"{name}_tie", [_P(tu - 0.20 * out, v + side * 0.05, FLOOR + 1.05, along_x), _P(tu, v + side * 0.16, FLOOR + 1.03, along_x),
                         _P(tu + 0.22 * out, v + side * 0.04, FLOOR + 1.06, along_x)], 0.012, aged_brass, closed=False)
    a0, a1 = sorted((edge - out * 0.28, edge + out * 1.2))
    rod(f"{name}_pole", _P(a0, v + side * 0.08, top + 0.03, along_x), _P(a1, v + side * 0.08, top + 0.03, along_x), 0.022, aged_brass)


# ---------------------------------------------------------------- walls
def wall(name, a, b, at, along_x, top, openings=(), sconces=(1, 1)):
    """A wall on the line y = at (along_x) or x = at, from a to b: dark wood wainscot with a brass
    rail, green silk above in mahogany-framed panels between pilasters, a frieze and a crown.
    Openings are (start, end, height) along the wall, each with a mahogany architrave.
    sconces: (front, back) faces that get wall lights; front is the side towards smaller x or y."""
    def r(u0, u1, v0, v1):                                # along u, across v -> x0, x1, y0, y1
        return (u0, u1, v0, v1) if along_x else (v0, v1, u0, u1)

    zt = top
    cuts = sorted(openings)
    segs, u = [], a
    for (o0, o1, oh) in cuts:
        segs.append((u, o0)); u = o1
    segs.append((u, b))
    for k, (u0, u1) in enumerate(segs):
        if u1 - u0 < 0.01:
            continue
        slab(f"{name}_low_{k}", *r(u0, u1, at - T, at + T), FLOOR, FLOOR + 1.15, dark_wood)
        slab(f"{name}_up_{k}", *r(u0, u1, at - T, at + T), FLOOR + 1.15, zt, cream)
        moulding(f"{name}_dado_{k}", u0, u1, at, along_x, DADO, mahogany, z0=FLOOR + 1.10)
        moulding(f"{name}_dadobrass_{k}", u0, u1, at, along_x, [(0.0, 0.012), (0.024, 0.012), (0.024, 0.0), (0.0, 0.0)], aged_brass, z0=FLOOR + 1.095)
        moulding(f"{name}_skirt_{k}", u0, u1, at, along_x, SKIRT, mahogany, z0=FLOOR)
        moulding(f"{name}_cornice_{k}", u0, u1, at, along_x, CORNICE, mahogany, z0=zt)
        moulding(f"{name}_frieze_{k}", u0, u1, at, along_x, [(0.0, 0.05), (0.02, 0.05)] + _arc(0.02, 0.025, 0.025, 90, -90, 6)[1:] + [(0.0, 0.0)], mahogany, z0=zt - 0.92)
        n = max(1, int((u1 - u0) / 3.0))
        for i in range(n + 1):
            p = min(max(u0 + (u1 - u0) * i / n, u0 + 0.14), u1 - 0.14)
            pilaster(f"{name}_pil_{k}_{i}", p, at, along_x, FLOOR, zt - 0.92)
        for i in range(n):
            p0, p1 = u0 + (u1 - u0) * i / n + 0.45, u0 + (u1 - u0) * (i + 1) / n - 0.45
            if p1 - p0 < 0.4:
                continue
            z0, z1 = FLOOR + 1.55, zt - 1.25
            for side in (-1, 1):
                fv = at + side * T
                wall_frame(f"{name}_pf_{k}_{i}_{side}", p0, p1, z0, z1, fv, side, along_x, PANEL, mahogany)
                # the wainscot below: a raised and fielded panel in a small moulding
                q0, q1, w0, w1 = p0 - 0.15, p1 + 0.15, FLOOR + 0.34, FLOOR + 0.98
                wall_frame(f"{name}_wf_{k}_{i}_{side}", q0, q1, w0, w1, fv, side, along_x, SMALL, mahogany)
                uc, zc_, hu, hz_ = (q0 + q1) / 2, (w0 + w1) / 2, (q1 - q0) / 2 - 0.05, (w1 - w0) / 2 - 0.05
                rbox(f"{name}_wp_{k}_{i}_{side}", (hu, 0.009, hz_), 0.007, n=2, mat=mahogany, sub=0,
                     deform=lambda x, y, z, uc=uc, zc_=zc_, fv=fv, side=side: _P(uc + x, fv + side * (0.004 + y), zc_ + z, along_x))
            if "mirrors" in RICH and (i + k) % 2 == 0:
                for side, on in zip((-1, 1), sconces):
                    if on:                        # aged glass inside the moulded frame, the sconce mounted on it
                        fv = at + side * (T + 0.006)
                        slab(f"{name}_mir_{k}_{i}_{side}", *r(p0 + 0.07, p1 - 0.07, fv - 0.004, fv + 0.004), FLOOR + 1.62, zt - 1.32, aged_mirror)
            pm = (p0 + p1) / 2                    # a sconce in the middle of each lit panel
            for side, on in zip((-1, 1), sconces):
                if not on:
                    continue
                v = at + side * T
                x, y = (pm, v) if along_x else (v, pm)
                nx, ny = (0.0, side) if along_x else (side, 0.0)
                if name == "p_grand_prive" and side < 0 and x > 3.5:
                    continue                      # the back bar stands there
                hang_sconce(f"{name}_sc_{k}_{i}_{side}", x, y, FLOOR + 1.88, nx, ny, 16, WARMS)
    for k, (o0, o1, oh) in enumerate(cuts):
        slab(f"{name}_lintel_{k}", *r(o0, o1, at - T, at + T), FLOOR + oh, zt, cream)
        moulding(f"{name}_lcornice_{k}", o0, o1, at, along_x, CORNICE, mahogany, z0=zt)
        for (p0, p1) in ((o0 - 0.3, o0), (o1, o1 + 0.3)):  # architrave: jambs and a head, proud of both faces
            slab(f"{name}_jamb_{k}_{p0}", *r(p0, p1, at - T - 0.06, at + T + 0.06), FLOOR, FLOOR + oh + 0.3, mahogany, bevel=0.01)
        slab(f"{name}_head_{k}", *r(o0 - 0.45, o1 + 0.45, at - T - 0.09, at + T + 0.09), FLOOR + oh, FLOOR + oh + 0.42, mahogany, bevel=0.015)
        slab(f"{name}_headbrass_{k}", *r(o0 - 0.45, o1 + 0.45, at - T - 0.1, at + T + 0.1), FLOOR + oh + 0.42, FLOOR + oh + 0.46, aged_brass)
        if "drapes" in RICH and name != "w_foyer_front":
            for side in (-1, 1):
                for end, sgn in ((o0, -1), (o1, 1)):
                    drape(f"{name}_dr_{k}_{side}_{sgn}", end, sgn, at + side * (T + 0.13), side, along_x, FLOOR + oh - 0.02)


G, C, P, M, F = (ROOMS[k][4] for k in ("grand", "cartes", "prive", "machines", "foyer"))
# outer walls, lit on the inside face
wall("w_cartes_front", -27.0, -9.0 - T, -5.0, True, C, sconces=(0, 1))
wall("w_machines_front", 9.0 + T, 33.0, -7.0, True, M, sconces=(0, 1))
wall("w_left", -5.0, 12.0 + T, -27.0, False, C, sconces=(0, 1))
wall("w_cartes_back", -27.0, -9.0 - T, 12.0, True, C, sconces=(1, 0))
wall("w_prive_left", 12.0 + T, 26.0, -9.0, False, P, sconces=(0, 1))
wall("w_back_prive", -9.0, 9.0 - T, 26.0, True, P, sconces=(1, 0))
wall("w_back_machines", 9.0 + T, 33.0, 26.0, True, M, sconces=(1, 0))
wall("w_right", -7.0, 26.0, 33.0, False, M, sconces=(1, 0))
wall("w_foyer_left", -15.0, -5.0 - T, -8.0, False, F, sconces=(0, 1))
wall("w_foyer_right", -15.0, -5.0 - T, 8.0, False, F, sconces=(1, 0))
wall("w_foyer_front", -8.0, 8.0, -15.0, True, F, openings=[(-2.4, 2.4, 3.4)], sconces=(0, 1))
# between the rooms: tall openings, lit on both faces
wall("p_grand_front", -9.0, 9.0, -5.0, True, G, openings=[(-3.5, 3.5, 4.2)])
wall("p_grand_cartes", -5.0 + T, 12.0 - T, -9.0, False, G, openings=[(-3.8, 0.2, 3.8), (6.5, 10.5, 3.8)])
wall("p_grand_machines", -7.0, 12.0 - T, 9.0, False, G, openings=[(-4.2, -0.4, 3.8), (6.0, 10.0, 3.8)])
wall("p_grand_prive", -9.0, 9.0, 12.0, True, G, openings=[(-3.0, 3.0, 4.4)])
wall("p_prive_machines", 12.0 + T, 26.0, 9.0, False, P, openings=[(17.0, 21.0, 3.6)])

# the foyer doors: tall glazed doors, the night outside lit by the porte-cochere
night = emissive("night", (0.10, 0.12, 0.18), 1.6)
slab("doors_glass", -2.4, 2.4, -15.12, -15.1, FLOOR, FLOOR + 3.4, night)
for k in range(5):
    x = -2.4 + k * 1.2
    slab(f"door_mullion_{k}", x - 0.05, x + 0.05, -15.14, -15.02, FLOOR, FLOOR + 3.4, aged_brass)

# ---------------------------------------------------------------- columns
# plain polished shafts: a few long quiet highlights (fluted ones broke every lamp into dashes)
column_marble = principled("column_marble", (0.016, 0.014, 0.012), rough=0.20)
for (x, y) in [(-7.6, -2.0), (7.6, -2.0), (-7.6, 5.0), (7.6, 5.0), (-7.6, 10.2), (7.6, 10.2),
               (-4.4, -7.0), (4.4, -7.0), (-4.0, 13.4), (4.0, 13.4)]:
    top = ceil_at(x, y)
    z0s, z1s = FLOOR + 0.42, top - 0.46

    shaft = [(0, z1s)] + [(0.34 - 0.03 * max(0.0, (z - z0s) / (z1s - z0s)) ** 1.5, z) for z in [z1s - (z1s - z0s) * k / 40 for k in range(41)]] + [(0, z0s)]
    lathe(f"col_{x}_{y}", shaft, column_marble, segs=192, deform=lambda px, py, pz, x=x, y=y: (px + x, py + y, pz), sub=0)
    base = [(0, FLOOR + 0.42), (0.36, FLOOR + 0.42)] + [(0.36 + 0.035 * math.sin(math.radians(a)), FLOOR + 0.38 + 0.04 * math.cos(math.radians(a))) for a in range(20, 181, 20)]
    base += [(0.38, FLOOR + 0.33), (0.37, FLOOR + 0.3)] + [(0.37 + 0.06 * math.sin(math.radians(a)), FLOOR + 0.24 + 0.06 * math.cos(math.radians(a))) for a in range(20, 181, 20)]
    base += [(0.46, FLOOR + 0.18), (0.46, FLOOR), (0, FLOOR)]
    lathe(f"col_base_{x}_{y}", base, aged_brass, segs=96, deform=lambda px, py, pz, x=x, y=y: (px + x, py + y, pz), sub=0)
    cap = [(0, top), (0.47, top), (0.47, top - 0.08), (0.44, top - 0.09)] + [(0.33 + 0.11 * math.cos(math.radians(a)), top - 0.09 - 0.16 * math.sin(math.radians(a))) for a in range(10, 91, 10)]
    cap += [(0.33, top - 0.27), (0.35, top - 0.29), (0.35, top - 0.32), (0.32, top - 0.34)] + [(0.32, top - 0.46), (0, top - 0.46)]
    lathe(f"col_cap_{x}_{y}", cap, aged_brass, segs=96, deform=lambda px, py, pz, x=x, y=y: (px + x, py + y, pz), sub=0)


# ---------------------------------------------------------------- light from above
def downlight_at(name, x, y, power):
    z = ceil_at(x, y)
    cyl(f"dl_{name}", (x, y, z - 0.005), 0.07, 0.01, downlight, verts=20)
    s = bpy.data.lights.new(f"dl_{name}", "SPOT")
    s.energy = power
    s.color = (1.0, 0.78, 0.55)
    s.spot_size = math.radians(50)
    s.spot_blend = 0.5
    s.shadow_soft_size = 0.05
    so = bpy.data.objects.new(f"dl_{name}", s)
    so.location = (x, y, z - 0.05)
    scene.collection.objects.link(so)


for n, (x0, x1, y0, y1, h, c) in ROOMS.items():
    step = 2.6
    for i in range(int((x1 - x0) / step)):
        for j in range(int((y1 - y0) / step)):
            x, y = x0 + step / 2 + i * step, y0 + step / 2 + j * step
            if c is not None and x0 + c <= x <= x1 - c and y0 + c <= y <= y1 - c:
                continue                          # the coffers have the chandeliers
            downlight_at(f"{n}_{i}_{j}", x, y, {"machines": 0.028, "cartes": 0.2}.get(n, 0.12) * h * h)


def chandelier(name, cx, cy, size=1.0, power=150):
    """A crystal chandelier (tools/furniture.py) on a chain from the ceiling above."""
    hang_chandelier(name, cx, cy, ceil_at(cx, cy), size, power)


for (cx, cy, sz, pw) in [(0.0, 4.6, 1.4, 480), (-4.6, 7.4, 0.85, 170), (4.6, 7.4, 0.85, 170), (-4.6, -2.2, 0.85, 170),
                         (4.6, -2.2, 0.85, 170)]:
    chandelier(f"chand_g_{cx}_{cy}", cx, cy, sz, pw)
chandelier("chand_foyer", 0.0, -10.0, 1.2, 320)
for (cx, cy) in [(-15.5, 2.8), (-20.5, 2.8), (-15.5, 8.2), (-20.5, 8.2)]:
    chandelier(f"chand_c_{cx}_{cy}", cx, cy, 0.8, 230)
for (cx, cy, sz, pw) in [(0.0, 19.0, 1.15, 320), (-4.6, 21.0, 0.7, 110), (4.6, 21.0, 0.7, 110)]:
    chandelier(f"chand_p_{cx}_{cy}", cx, cy, sz, pw)


# ---------------------------------------------------------------- furniture
def sideboard(x, y, along_x):
    """A mahogany sideboard against a wall with two silk-shaded lamps (the warm bokeh of r8)."""
    w, d = (1.6, 0.45) if along_x else (0.45, 1.6)
    box(f"sideboard_{x}_{y}", (x, y, FLOOR + 0.42), (w, d, 0.84), mahogany, bevel=0.01)
    box(f"sideboard_top_{x}_{y}", (x, y, FLOOR + 0.855), (w + 0.04, d + 0.04, 0.03), black_marble, bevel=0.005)
    for k in (-1, 1):
        lx, ly = (x + k * 0.5, y) if along_x else (x, y + k * 0.5)
        cyl(f"lamp_base_{x}_{y}_{k}", (lx, ly, FLOOR + 1.03), 0.05, 0.32, brass, verts=16)
        o = bpy.data.objects.new(f"lamp_shade_{x}_{y}_{k}", bpy.data.meshes.new(f"ls_{x}_{y}_{k}"))
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=False, segments=32, radius1=0.20, radius2=0.12, depth=0.24)
        bm.to_mesh(o.data); bm.free()
        o.data.materials.append(lamp_shade)
        o.location = (lx, ly, FLOOR + 1.3)
        scene.collection.objects.link(o)
        point_light(f"lamp_l_{x}_{y}_{k}", (lx, ly, FLOOR + 1.28), 25, (1.0, 0.68, 0.40), 0.08)


WS = T + 0.25                                    # a sideboard's centre off the wall line
sideboard(-9.0 + WS, 3.4, False)                 # grand salon, between the arches to the cartes
sideboard(-6.2, 12.0 - WS, True)                 # grand salon, left of the arch to the prive
for y in (1.5, 8.0):
    sideboard(-27.0 + WS, y, False)              # salon des cartes, far wall
for x in (-5.5, 5.5):
    sideboard(x, 26.0 - WS, True)                # salon prive
for y in (-12.0, -8.0):
    sideboard(8.0 - WS, y, False)                # foyer

# the bar, in the grand salon's far right corner, with backlit shelves
box("bar_counter", (6.0, 10.6, FLOOR + 0.55), (4.4, 0.7, 1.1), mahogany, bevel=0.02)
box("bar_top", (6.0, 10.6, FLOOR + 1.12), (4.5, 0.8, 0.05), black_marble)
# the back bar: a mahogany case with an aged mirror, three glass shelves on brass, turned bottles, and three small
# picture lamps under the cornice that light it from above (nothing in it glows by itself)
_m = principled("bar_mirror", (0.26, 0.23, 0.19), rough=0.34, metal=1.0)
_g = principled("bar_glass", (0.05, 0.07, 0.06), rough=0.05, coat=0.6)
box("bar_low", (6.0, 11.60, FLOOR + 0.55), (4.5, 0.62, 1.1), mahogany, bevel=0.015)
box("bar_low_top", (6.0, 11.58, FLOOR + 1.12), (4.6, 0.68, 0.05), black_marble)
box("bar_mirror", (6.0, 11.80, FLOOR + 2.0), (4.2, 0.02, 1.72), _m)
for k, x in enumerate((3.84, 5.28, 6.72, 8.16)):
    box(f"bar_post_{k}", (x, 11.68, FLOOR + 2.0), (0.12, 0.34, 1.76), mahogany, bevel=0.012)
box("bar_cornice", (6.0, 11.62, FLOOR + 2.96), (4.66, 0.50, 0.16), mahogany, bevel=0.03)
box("bar_cornice_lip", (6.0, 11.60, FLOOR + 3.06), (4.80, 0.60, 0.05), mahogany, bevel=0.012)
for k in range(3):
    z = FLOOR + 1.32 + k * 0.48
    box(f"bar_shelf_{k}", (6.0, 11.66, z), (4.2, 0.26, 0.014), _g)
    box(f"bar_shelf_lip_{k}", (6.0, 11.528, z), (4.2, 0.008, 0.022), brass)
_glass = [principled(f"bottle_glass_{k}", c, rough=0.04, coat=1.0) for k, c in enumerate(
    [(0.16, 0.055, 0.012), (0.012, 0.045, 0.018), (0.30, 0.29, 0.25), (0.055, 0.012, 0.008), (0.20, 0.10, 0.025), (0.010, 0.020, 0.035)])]
_label = [principled(f"bottle_label_{k}", c, rough=0.7) for k, c in enumerate([(0.62, 0.55, 0.42), (0.10, 0.09, 0.08), (0.42, 0.06, 0.05), (0.60, 0.56, 0.48)])]
_shapes = [[(0, .30), (.013, .30), (.013, .235), (.018, .215), (.036, .185), (.037, .01), (.030, 0), (0, 0)],                 # bordeaux
           [(0, .31), (.012, .31), (.013, .25), (.022, .20), (.040, .13), (.041, .01), (.032, 0), (0, 0)],                    # burgundy
           [(0, .25), (.016, .25), (.016, .195), (.022, .185), (.044, .170), (.045, .008), (.040, 0), (0, 0)],                # whisky
           [(0, .27), (.011, .27), (.012, .19), (.030, .165), (.052, .11), (.050, .03), (.036, 0), (0, 0)],                   # cognac
           [(0, .33), (.013, .33), (.013, .27), (.030, .245), (.032, .01), (.027, 0), (0, 0)]]                                # tall liqueur
_rnd = random.Random(7) if "random" in globals() else __import__("random").Random(7)
for k in range(3):
    x = 3.98
    while x < 8.02:
        if min(abs(x - q) for q in (5.28, 6.72)) > 0.11:
            sh, gl = _rnd.randrange(len(_shapes)), _rnd.choice(_glass); at = (x, 11.65 + _rnd.uniform(-0.02, 0.03), FLOOR + 1.328 + k * 0.48)
            prof = _shapes[sh]; r = max(q[0] for q in prof)
            o = lathe(f"bottle_{k}_{x:.2f}", prof, gl, segs=24, sub=0); o.location = at
            o = lathe(f"bottle_l_{k}_{x:.2f}", [(r + .0008, .105), (r + .0008, .035)], _rnd.choice(_label), segs=24, sub=0); o.location = at
        x += _rnd.uniform(0.098, 0.135)
for k, x in enumerate((4.56, 6.0, 7.44)):
    _l = area_light(f"bar_lamp_{k}", (x, 11.44, FLOOR + 2.86), 0.5, 7.0, (1.0, 0.78, 0.52)); aim(_l, (x, 11.70, FLOOR + 1.7)); _l.visible_glossy = False; _l.visible_camera = False
for k in range(5):
    x = 4.2 + k * 0.9
    seat_facing(BAR_STOOL, (x, 9.9), (x, 12.0), f"bar_stool_{k}")

# the cashier's cage along the foyer's left wall: counter, brass bars, a lit back wall
slab("cage_counter", -6.4, -5.8, -13.5, -7.5, FLOOR, FLOOR + 1.1, mahogany, bevel=0.01)
slab("cage_top", -6.45, -5.75, -13.6, -7.4, FLOOR + 1.1, FLOOR + 1.15, black_marble, bevel=0.005)
for k in range(55):
    cyl(f"cage_bar_{k}", (-6.1, -13.4 + k * 0.11, FLOOR + 1.85), 0.008, 1.4, aged_brass, verts=8)
slab("cage_header", -6.45, -5.75, -13.6, -7.4, FLOOR + 2.55, FLOOR + 2.85, mahogany, bevel=0.01)
slab("cage_back", -7.78, -7.75, -13.5, -7.5, FLOOR + 0.9, FLOOR + 2.5, emissive("cage_back", (1.0, 0.75, 0.48), 1.2))
for k in range(3):
    point_light(f"cage_l_{k}", (-7.0, -12.5 + k * 2.2, 1.6), 30, (1.0, 0.75, 0.5), 0.15)
# a round banquette under the foyer chandelier
put(BANQUETTE, 0.0, -10.0, 0.0, "foyer_banquette")

# ---------------------------------------------------------------- dressed tables round the playable ones
# grand salon: tables either side of the entrance and by the bar, a second dice table
for (x, y) in [(-4.8, -2.6), (4.8, -2.6), (2.6, 7.6)]:
    gaming_table(f"gs_{x}_{y}", x, y, 2.4, 1.3, oval=True, lamp=True, chairs=6)
gaming_table("gs_side", 5.4, 5.0, 2.2, 1.2, oval=True, lamp=True, chairs=5)
# salon des cartes: half-moon tables in rows round the playable ones, 5 m apart
PLAYED = {(-13.0, 0.0), (-18.0, 0.0), (-13.0, 5.5), (-18.0, 5.5)}
CT = [(x, y) for y in (0.0, 5.5, 10.5) for x in (-13.0, -18.0, -23.0) if (x, y) not in PLAYED]
for k, (x, y) in enumerate(CT):
    half_table(f"ct_{k}", (x, 0.0, -y), "bj_felt.png", {"position": [x, 1.05, -y - 0.15], "blenderPowerW": 60.0, "radius": 0.12})
    # a hand in progress: bets and cards at some of the seats, the dealer's two cards
    for s, deg in enumerate((-56, -28, 0, 28, 56)):
        if (k + s) % 3 == 0:
            continue
        a = math.radians(deg)
        bx, by, _ = bjB(math.sin(a) * 0.74, -0.40 + math.cos(a) * 0.74, 0.0)
        for c, colr in enumerate(["green", "black", "red"][: 1 + (k + s) % 2]):
            chip_stack(bx + c * 0.045, by, 3 + (k * 5 + s * 3 + c) % 7, colr)
        cx_, cy_, _ = bjB(math.sin(a) * 0.55, -0.40 + math.cos(a) * 0.55, 0.0)
        for h in range(2):
            cd = box(f"ct_{k}_card_{s}_{h}", (cx_ + h * 0.025, cy_ + h * 0.012, 0.001 + h * 0.0006), (0.063, 0.088, 0.0012), cardstock)
            cd.rotation_euler = (0, 0, -a + 0.1 * (h - 0.5))
    for h in range(2):
        dx_, dy_, _ = bjB(-0.04 + h * 0.075, -0.12, 0.0)
        box(f"ct_{k}_dealer_{h}", (dx_, dy_, 0.001), (0.063, 0.088, 0.0012), cardstock if h == 0 else deckback)
# salon prive: two dressed poker tables with stacks and cards
for k, (x, y) in enumerate([(-6.0, 19.0), (6.0, 19.0)]):
    poker_table(f"pk_{k}", (x, 0.0, -y), 1.2, 0.7, {"position": [x, 1.08, -y], "blenderPowerW": 40.0, "radius": 0.2}, "holdem_felt.png")
    for s, deg in enumerate([0, -60, -120, 180, 120, 60]):
        ar = math.radians(deg)
        sx, sy = x + math.sin(ar) * 0.95, y - math.cos(ar) * 0.55
        for c, col in enumerate(["black", "green", "red"][: 1 + (k + s) % 3]):
            chip_stack(sx + c * 0.045 - 0.045, sy, 4 + (k * 3 + s * 5 + c * 7) % 11, col)
        if (k + s) % 3 != 0:
            cx_, cy_ = x + math.sin(ar) * 0.72, y - math.cos(ar) * 0.42
            for h in range(2):
                card = box(f"pk_{k}_card_{s}_{h}", (cx_ + h * 0.03, cy_, 0.001), (0.063, 0.088, 0.0012), deckback)
                card.rotation_euler = (0, 0, -ar + 0.12 * (h - 0.5))
    for b in range(3 + k % 3):
        box(f"pk_{k}_board_{b}", (x + (b - 2) * 0.075, y + 0.02, 0.001), (0.063, 0.088, 0.0012), cardstock)


# ---------------------------------------------------------------- the slot hall
def capture(build):
    """Run a builder and gather everything it made into a fresh collection (for instancing)."""
    before = set(bpy.data.objects)
    build()
    made = [o for o in bpy.data.objects if o not in before]
    col = bpy.data.collections.new(f"tpl_{len(bpy.data.collections)}")
    for o in made:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
    return col


def place(col, x, y, facing_left=True, name="inst"):
    e = bpy.data.objects.new(name, None)
    e.instance_type = "COLLECTION"
    e.instance_collection = col
    e.location = (x, y, 0.0)
    e.rotation_euler = (0, 0, 0.0 if facing_left else math.pi)
    scene.collection.objects.link(e)
    return e


# machine templates: built round a window at blender (0, 0); each faces -x (its player stands at -x)
def template(mid):
    def make():
        O = build_machine("tpl_" + mid, MBYID[mid], 0.0, 0.0)
        seat_facing(SLOT_STOOL, sB(O, 0.0, FF(O), 0.62), sB(O, 0.0, FF(O), 0.0), f"tpl_{mid}_stool")
    return capture(make)


# each bank mixes a few machines of one kind, as on a real floor; banks of the same kind are spread out
BANK_THEMES = [["emperor", "pharaoh"], ["classic", "doublegold"], ["midnight", "orchard"], ["vintage", "sevens"], ["jewels", "deepwater"], ["jacks", "deuces"],
               ["klondike", "emperor"], ["liberty", "drumpoker"], ["pharaoh", "jewels"], ["joker", "bonus"], ["classic", "vintage"], ["triple", "ddbonus"],
               ["deepwater", "klondike"], ["sevens", "doublegold"], ["orchard", "midnight"], ["keno", "jacks"]]
TPL = {}
def tpl(mid):
    if mid not in TPL: TPL[mid] = template(mid)
    return TPL[mid]


PITCH = 0.80
bank = [m["id"] for m in MJ["machines"]].index(MODE) if ON_STAGE else 0      # different company behind each machine


def machine_line(x_window, y0, y1, facing_left, tag):
    global bank
    n = int((y1 - y0) / PITCH)
    if n < 1:
        return
    theme = BANK_THEMES[bank % len(BANK_THEMES)]
    bank += 1
    for i in range(n):
        y = y0 + (i + 0.5) * (y1 - y0) / n
        place(tpl(theme[(i // 2) % len(theme)]), x_window, y, facing_left, f"{tag}_{i}")


PLAY_X = STAGE["x"]               # the playable bank is the west face of the first island
for k, xc in enumerate([PLAY_X + 0.58 + 3.6 * i for i in range(5)]):
    for (y0, y1) in [(-4.4, 9.6), (13.2, 24.6)]:
        if k == 0 and ON_STAGE:                   # the stage is cleared: the hall opens behind the machine being played
            continue
        machine_line(xc - 0.58, y0, y1, True, f"isl_{k}_{y0}_w")
        machine_line(xc + 0.58, y0, y1, False, f"isl_{k}_{y0}_e")
        # the island's spine between the backs of the machines
        slab(f"isl_spine_{k}_{y0}", xc - 0.02, xc + 0.02, y0, y1, FLOOR, FLOOR + 2.05, mahogany)
        slab(f"isl_rail_{k}_{y0}", xc - 0.035, xc + 0.035, y0, y1, FLOOR + 2.05, FLOOR + 2.09, aged_brass, bevel=0.01)
        for c in range(int((y1 - y0) / 1.0)):     # raised panels along both faces
            for sd in (-1, 1):
                slab(f"isl_panel_{k}_{y0}_{c}_{sd}", *sorted((xc + sd * 0.02, xc + sd * 0.032)), y0 + 0.07 + c, y0 + 0.93 + c, FLOOR + 1.62, FLOOR + 1.98, mahogany, bevel=0.008)
        for c in range(int((y1 - y0) / 1.5)):
            point_light(f"isl_l_{k}_{y0}_{c}", (xc, y0 + 0.75 + c * 1.5, 2.2), 20, (1.0, 0.78, 0.52), 0.3)
        # end caps: a tall sign on each end of the island
        for (ye, s) in [(y0 - 0.25, -1), (y1 + 0.25, 1)]:
            slab(f"isl_cap_{k}_{ye}", xc - 0.62, xc + 0.62, ye - 0.22, ye + 0.22, FLOOR, 0.55, mahogany, bevel=0.02)
            slab(f"isl_cap_trim_{k}_{ye}", xc - 0.63, xc + 0.63, ye - 0.23, ye + 0.23, 0.55, 0.58, aged_brass)
for (cx, cy) in [(x, y) for x in (PLAY_X + 2.38 + 7.2 * i for i in range(2)) for y in (2.6, 18.9)]:
    chandelier(f"chand_m_{cx:.1f}_{cy}", cx, cy, 0.9, 160)
# a line of machines along the right wall, facing the hall
machine_line(33.0 - T - 0.62, -6.0, 25.0, True, "wall_r")


# ---------------------------------------------------------------- every pendant hangs from the ceiling above it
for o in list(scene.objects):
    if o.type == "MESH" and ("_rod" in o.name or "lamp_rod" in o.name) and o.users_collection and o.users_collection[0] == scene.collection:
        bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
        bottom = min(v.z for v in bb)
        top = ceil_at(o.location.x, o.location.y)
        h = max(0.05, top - bottom)
        cur = max(v.z for v in bb) - bottom
        o.scale.z *= h / cur
        o.location.z = bottom + h / 2


# ---------------------------------------------------------------- palms
if "palms" in RICH:
    leaf = principled("palm_leaf", (0.030, 0.070, 0.024), rough=0.45, sheen=0.3)
    stem = principled("palm_stem", (0.050, 0.060, 0.025), rough=0.5)
    soil = principled("palm_soil", (0.012, 0.008, 0.006), rough=0.95)
    _prng = __import__("random").Random(11)

    def build_palm():
        """A kentia palm, about 2.3 m: a brass urn, a dozen arching fronds of drooping leaflets."""
        lathe("palm_urn", [(0.0, 0.62), (0.30, 0.62), (0.32, 0.60), (0.29, 0.56), (0.31, 0.40), (0.27, 0.20), (0.18, 0.10), (0.20, 0.04), (0.22, 0.0), (0.0, 0.0)], aged_brass, segs=64, sub=0)
        lathe("palm_soil", [(0.0, 0.585), (0.28, 0.585), (0.28, 0.56), (0.0, 0.56)], soil, segs=32, sub=0)
        bm = bmesh.new()
        for f in range(13):
            yaw = 2 * math.pi * f / 13 + _prng.uniform(-0.2, 0.2)
            reach, rise = _prng.uniform(0.75, 1.05), _prng.uniform(0.9, 1.6)
            cy_, sy_ = math.cos(yaw), math.sin(yaw)
            pts = []
            for k in range(14):
                t = k / 13
                rr_ = reach * t; zz = 0.58 + rise * math.sin(t * math.pi * 0.62) - 0.25 * t * t
                pts.append(Vector((rr_ * cy_, rr_ * sy_, zz)))
            tube(f"palm_rib_{f}", [tuple(p) for p in pts], 0.008, stem, closed=False, res=2)
            for k in range(3, 14):
                p = pts[k]; t = k / 13
                d = (pts[min(k + 1, 13)] - pts[k - 1]).normalized()
                side_v = Vector((-sy_, cy_, 0.0))
                L = 0.38 * math.sin(math.pi * min(1, (t - 0.15) / 0.85)) + 0.06
                for s_ in (-1, 1):
                    tip = p + side_v * s_ * L * 0.75 + Vector((0, 0, -L * 0.55)) + d * L * 0.25
                    w = side_v * 0.0 + d * 0.018
                    v1 = bm.verts.new(p - w); v2 = bm.verts.new(p + w)
                    mid = p.lerp(tip, 0.5) + Vector((0, 0, 0.03))
                    v3 = bm.verts.new(mid + d * 0.016); v4 = bm.verts.new(tip); v5 = bm.verts.new(mid - d * 0.016)
                    bm.faces.new((v1, v2, v3)); bm.faces.new((v1, v3, v5)); bm.faces.new((v5, v3, v4))
        me = bpy.data.meshes.new("palm_leaves"); bm.to_mesh(me); bm.free()
        for poly in me.polygons: poly.use_smooth = True
        o = obj_from_mesh("palm_leaves", me, leaf)
        o.modifiers.new("thick", "SOLIDIFY").thickness = 0.002

    PALM = _capture(build_palm)
    for k, (x, y) in enumerate([
            (-3.9, 11.35), (3.9, 11.35), (-8.35, 11.35), (-8.35, -4.35), (8.35, -4.35),          # grand salon: the arch to the prive, corners
            (-8.3, 1.0), (-8.3, 5.9), (8.3, 0.4), (8.3, 5.6),                                    # either side of the sideboards
            (-4.5, -4.35), (4.5, -4.35),                                                         # either side of the arch to the foyer
            (-26.35, -4.35), (-26.35, 11.35), (-9.65, 11.35),                    # salon des cartes corners
            (-8.35, 25.35), (8.35, 25.35), (-3.7, 12.65), (3.7, 12.65),                          # salon prive
            (9.65, 25.35), (32.35, 25.35), (32.35, -6.35),                        # salle des machines corners
            (-3.1, -14.35), (3.1, -14.35), (-7.35, -5.65), (7.35, -5.65)]):                      # foyer: by the doors, by the arch
        put(PALM, x, y, _prng.uniform(0, 2 * math.pi), f"palm_{k}")
    # the grand salon's centrepiece under the main chandelier: a round banquette, a tall palm rising from it
    put(BANQUETTE, 0.0, 4.3, 0.0, "borne_grand")
    _bp = put(PALM, 0.0, 4.3, 0.4, "borne_palm", z=FLOOR + 1.32); _bp.scale = (0.9, 0.9, 0.9)   # the urn sits on the column cap, over its finial
