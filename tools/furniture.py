# Modelled furniture for the salons: the table chair, the bar and slot stools, the foyer banquette.
# Exec'd from blender_scene.py right after the materials (bpy, bmesh, math, Vector, scene, the materials
# and FLOOR come from there). Each piece is built once into a collection that is not in the scene, then
# placed as collection instances, so hundreds of seats cost no more memory than one.
#
# Local frame of every piece: blender units, z up, the floor at z = 0, the sitter facing +y.


# ---------------------------------------------------------------- modelling tools
def _ease(u):
    """Grid coordinate remap: half linear, half sine, so cushions get more vertices at their rounded edges."""
    return 0.45 * u + 0.55 * math.sin(u * math.pi / 2)


def rbox(name, h, r, n=12, deform=None, mat=None, sub=1):
    """A rounded box: half extents h, edge radius r. Built from a grid-subdivided cube mapped onto the
    rounded shape (flat faces stay flat, edges and corners are true quarter rounds), then `deform(x, y, z)`
    bends it into a cushion, leg or back. Smooth shaded, with `sub` levels of subdivision."""
    hx, hy, hz = h
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=2.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=n - 1, use_grid_fill=True)
    ix, iy, iz = hx - r, hy - r, hz - r
    for v in bm.verts:
        P = Vector((_ease(v.co.x) * hx, _ease(v.co.y) * hy, _ease(v.co.z) * hz))
        inner = Vector((max(-ix, min(ix, P.x)), max(-iy, min(iy, P.y)), max(-iz, min(iz, P.z))))
        d = P - inner
        q = inner + d.normalized() * r if d.length > 1e-9 else P
        v.co = Vector(deform(q.x, q.y, q.z)) if deform else q
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    o = obj_from_mesh(name, me, mat)
    if sub:
        m = o.modifiers.new("sub", "SUBSURF")
        m.levels = 1
        m.render_levels = sub
    return o


def lathe(name, prof, mat, segs=64, deform=None, sub=1):
    """A turned surface: `prof` is a list of (radius, z) from the top centre down to the bottom centre
    (radius 0 at either end closes it)."""
    bm = bmesh.new()
    rings = []
    for (rad, z) in prof:
        if rad < 1e-6:
            rings.append([bm.verts.new(Vector(deform(0, 0, z)) if deform else (0, 0, z))])
            continue
        ring = []
        for k in range(segs):
            a = 2 * math.pi * k / segs
            x, y = math.cos(a) * rad, math.sin(a) * rad
            ring.append(bm.verts.new(Vector(deform(x, y, z)) if deform else (x, y, z)))
        rings.append(ring)
    for A, Bv in zip(rings, rings[1:]):
        if len(A) == 1 and len(Bv) == 1:
            continue
        for k in range(segs):
            k2 = (k + 1) % segs
            if len(A) == 1:
                bm.faces.new((A[0], Bv[k2], Bv[k]))
            elif len(Bv) == 1:
                bm.faces.new((A[k], A[k2], Bv[0]))
            else:
                bm.faces.new((A[k], A[k2], Bv[k2], Bv[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    o = obj_from_mesh(name, me, mat)
    if sub:
        m = o.modifiers.new("sub", "SUBSURF")
        m.levels = 1
        m.render_levels = sub
    return o


def tube(name, pts, radius, mat, closed=True, res=4):
    """A round section swept along a polyline: piping, footrings, rails."""
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = res
    cu.use_fill_caps = not closed
    sp = cu.splines.new("POLY")
    sp.points.add(len(pts) - 1)
    for k, p in enumerate(pts):
        sp.points[k].co = (p[0], p[1], p[2], 1)
    sp.use_cyclic_u = closed
    o = bpy.data.objects.new(name, cu)
    o.data.materials.append(mat)
    scene.collection.objects.link(o)
    return o


def rounded_rect(hx, hy, rc, per_corner=10):
    pts = []
    for (cx, cy, a0) in [(hx - rc, hy - rc, 0), (-hx + rc, hy - rc, 90), (-hx + rc, -hy + rc, 180), (hx - rc, -hy + rc, 270)]:
        for k in range(per_corner + 1):
            a = math.radians(a0 + 90 * k / per_corner)
            pts.append((cx + math.cos(a) * rc, cy + math.sin(a) * rc))
    return pts


def bend(Rb):
    """Wrap a flat piece round a vertical axis Rb in front of it: its ends come forward round the sitter."""
    def f(x, y, z):
        th = x / Rb
        d = Rb - y
        return (math.sin(th) * d, Rb - math.cos(th) * d, z)
    return f


def lean(t):
    """Tilt about the x axis: positive t leans the top back (towards -y)."""
    c, s = math.cos(t), math.sin(t)
    def f(x, y, z):
        return (x, y * c - z * s, y * s + z * c)
    return f


def rod(name, a, b, radius, mat, verts=16):
    a, b = Vector(a), Vector(b)
    o = cyl(name, (a + b) / 2, radius, (b - a).length, mat, verts=verts)
    o.rotation_euler = Vector((0, 0, 1)).rotation_difference(b - a).to_euler()
    return o


def _capture(build):
    before = set(bpy.data.objects)
    build()
    made = [o for o in bpy.data.objects if o not in before]
    col = bpy.data.collections.new(f"furn_{len(bpy.data.collections)}")
    for o in made:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
    return col


# ---------------------------------------------------------------- materials
def upholstery_leather(name, color, rough):
    """Seat leather: the rail leather's grain plus the soft creases a used cushion has."""
    m = real_leather(name, color, rough=rough)
    N, Lk = m.node_tree.nodes, m.node_tree.links
    p = N["Principled BSDF"]
    grain = p.inputs["Normal"].links[0].from_node
    tc = N.new("ShaderNodeTexCoord")
    mp = N.new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (1.0, 1.0, 2.5)
    Lk.new(tc.outputs["Object"], mp.inputs["Vector"])
    nz = N.new("ShaderNodeTexNoise"); nz.inputs["Scale"].default_value = 22.0
    nz.inputs["Detail"].default_value = 6.0; nz.inputs["Distortion"].default_value = 0.8
    Lk.new(mp.outputs["Vector"], nz.inputs["Vector"])
    rr = N.new("ShaderNodeMapRange"); rr.inputs["From Min"].default_value = 0.45; rr.inputs["From Max"].default_value = 0.55
    Lk.new(nz.outputs["Fac"], rr.inputs["Value"])
    cr = N.new("ShaderNodeBump"); cr.inputs["Strength"].default_value = 0.10; cr.inputs["Distance"].default_value = 0.002
    Lk.new(rr.outputs["Result"], cr.inputs["Height"])
    Lk.new(grain.outputs["Normal"], cr.inputs["Normal"])
    Lk.new(cr.outputs["Normal"], p.inputs["Normal"])
    return m


upholstery = upholstery_leather("upholstery_green", (0.014, 0.034, 0.026), 0.50)
upholstery_dark = upholstery_leather("upholstery_oxblood", (0.050, 0.010, 0.008), 0.42)
chair_wood = real_wood("chair_mahogany", (0.36, 0.15, 0.09), coat=0.55, gloss=0.07, scale=2.2, bevel=0.002)
# the same wood with the grain running vertically, for legs and posts
chair_wood_v = real_wood("chair_mahogany_v", (0.36, 0.15, 0.09), coat=0.55, gloss=0.07, scale=2.2, bevel=0.002, image="walnut_straight_v.jpg")


# ---------------------------------------------------------------- the table chair
# A salon chair in the European manner: mahogany frame on tapered legs with brass sabots, the back legs
# rising into posts that carry an arched mahogany shell, a channel-stitched leather insert in the shell,
# a crowned leather seat with piping round its edge. Seat height 0.50 m, for 0.78 m gaming tables.
def build_table_chair(L=None):
    L = L or upholstery
    W = chair_wood
    SEAT_Z, SH = 0.455, (0.235, 0.225, 0.045)

    def taper(y):                                     # the seat is narrower at the back
        return 0.90 + 0.10 * (y + SH[1]) / (2 * SH[1])

    def seat_def(x, y, z):
        x *= taper(y)
        if z > 0:                                     # a soft crown, highest a little forward of centre
            u, v = x / SH[0], (y - 0.03) / SH[1]
            z += 0.014 * max(0.0, 1 - u * u) * max(0.0, 1 - v * v) * (z / SH[2])
        if y > SH[1] - 0.05 and z > 0:                # the front edge rolls over (waterfall)
            z -= 0.006 * (y - (SH[1] - 0.05)) / 0.05 * (z / SH[2])
        return (x, y, z + SEAT_Z)
    rbox("ch_seat", SH, 0.034, n=18, deform=seat_def, mat=L, sub=2)
    # piping at the top edge of the seat
    inset = 0.034 * (1 - math.sin(math.radians(45)))
    zt = SEAT_Z + SH[2] - inset
    pts = [(x * taper(y), y, zt) for (x, y) in rounded_rect(SH[0] - inset, SH[1] - inset, 0.024)]
    tube("ch_piping", pts, 0.0042, L)
    # seat rail (apron) and legs
    rbox("ch_apron", (0.228, 0.214, 0.034), 0.010, n=10, mat=W, deform=lambda x, y, z: (x * taper(y), y, z + 0.392))

    def leg(name, x0, y0, top, splay_lo, splay_hi=0.0, post_top=None):
        hz = (post_top or top) / 2

        def f(x, y, z):
            zw = z + hz
            t = 0.72 + 0.28 * min(1.0, zw / top)      # tapers towards the floor
            x, y = x * t, y * t
            if zw <= top or post_top is None:
                dy = -splay_lo * max(0.0, top - zw) / top
            else:
                dy = -splay_hi * ((zw - top) / (2 * hz - top)) ** 1.15
            return (x + x0, y + y0 + dy, zw)
        rbox(name, (0.0175, 0.0185, hz), 0.006, n=10, deform=f, mat=chair_wood_v)
        # brass sabot at the foot
        fy = y0 - splay_lo
        rbox(name + "_sabot", (0.0138, 0.0146, 0.022), 0.003, n=6, mat=brass, deform=lambda x, y, z: (x + x0, y + fy, z + 0.022), sub=1)
    for s in (-1, 1):
        leg(f"ch_leg_f{s}", s * 0.205, 0.178, 0.40, -0.012)
        leg(f"ch_leg_r{s}", s * 0.188, -0.188, 0.40, 0.045, 0.105, post_top=0.93)
        # side stretcher
        rbox(f"ch_stretch_{s}", (0.008, 0.19, 0.011), 0.004, n=6, mat=W, deform=lambda x, y, z, s=s: (x + s * 0.198, y - 0.012, z + 0.13))
    rbox("ch_stretch_x", (0.19, 0.008, 0.011), 0.004, n=6, mat=W, deform=lambda x, y, z: (x, y - 0.03, z + 0.13))
    # the back: an arched mahogany shell between the posts with a channel-stitched insert
    tilt = math.radians(11.0)
    BZ, BY = 0.745, -0.248
    bendf, leanf = bend(0.62), lean(tilt)
    ARCH, SHX, SHZ = 0.036, 0.218, 0.175

    def place(x, y, z):
        x, y, z = bendf(x, y, z)
        x, y, z = leanf(x, y, z)
        return (x, y + BY, z + BZ)

    def arch(x):
        return ARCH * max(0.0, 1 - (x / SHX) ** 2)

    def shell(x, y, z):
        if z > 0:
            z += arch(x) * (z / SHZ)
        return place(x, y, z)
    rbox("ch_back_shell", (SHX, 0.015, SHZ), 0.012, n=16, deform=shell, mat=W, sub=2)
    nch, cw = 4, 0.044
    for k in range(nch):
        xc = (k - (nch - 1) / 2) * (2 * cw + 0.004)
        top = SHZ - 0.026 + arch(xc) * 0.9
        bot = -(SHZ - 0.026)
        hz, zc = (top - bot) / 2, (top + bot) / 2

        def ch(x, y, z, xc=xc, hz=hz, zc=zc):
            if y > 0:                                 # each channel puffs out most in its middle
                y += 0.007 * max(0.0, 1 - (z / hz) ** 2) * (y / 0.02)
            return place(x + xc, y + 0.026, z + zc)
        rbox(f"ch_back_channel_{k}", (cw, 0.020, hz), 0.019, n=14, deform=ch, mat=L, sub=2)


# ---------------------------------------------------------------- stools
def build_stool(seat_top=0.80, back=True, tag="st", L=None):
    """A bar / slot stool: turned brass pedestal on a trumpet base, a footring on three struts, a crowned
    round leather seat with piping, and a low wrap-round padded back on two brass arms."""
    L = L or upholstery
    R, T = 0.205, 0.085
    zs = seat_top - T
    col_top = zs - 0.02
    ped = [(0, col_top + 0.012), (0.05, col_top + 0.012), (0.052, col_top), (0.03, col_top - 0.02), (0.024, col_top - 0.06),
           (0.0235, 0.16), (0.03, 0.12), (0.06, 0.06), (0.14, 0.03), (0.215, 0.016), (0.222, 0.008), (0.222, 0.0), (0, 0)]
    lathe(f"{tag}_pedestal", ped, brass, segs=48)
    zr = min(0.32, seat_top * 0.42)
    ring = [(math.cos(a) * 0.185, math.sin(a) * 0.185, zr) for a in [2 * math.pi * k / 64 for k in range(64)]]
    tube(f"{tag}_footring", ring, 0.010, brass)
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 2
        rod(f"{tag}_strut_{k}", (math.cos(a) * 0.02, math.sin(a) * 0.02, zr - 0.02), (math.cos(a) * 0.18, math.sin(a) * 0.18, zr), 0.007, brass)
    # seat pan (brass bezel) and cushion
    lathe(f"{tag}_pan", [(0, zs + 0.004), (R - 0.01, zs + 0.004), (R - 0.004, zs), (R - 0.02, zs - 0.022), (0.05, zs - 0.03), (0, zs - 0.03)], brass, segs=64)
    rr = 0.034
    prof = [(0, T + 0.012)]
    for k in range(1, 9):                              # crowned top
        r_ = (R - rr) * k / 8
        prof.append((r_, T + 0.012 * (1 - (r_ / (R - rr)) ** 2)))
    for k in range(1, 9):                              # rounded edge
        a = math.pi / 2 * k / 8
        prof.append((R - rr + math.sin(a) * rr, T - rr + math.cos(a) * rr))
    prof += [(R, rr * 0.6), (R - 0.006, 0.0), (0, 0)]
    lathe(f"{tag}_cushion", prof, L, segs=72, deform=lambda x, y, z: (x, y, z + zs))
    pr = R - rr * (1 - math.sin(math.radians(45)))
    pz = zs + T - rr * (1 - math.cos(math.radians(45)))
    tube(f"{tag}_piping", [(math.cos(a) * pr, math.sin(a) * pr, pz) for a in [2 * math.pi * k / 96 for k in range(96)]], 0.004, L)
    if back:
        Rb, bz = 0.19, seat_top + 0.19
        bf = bend(Rb)
        rbox(f"{tag}_back", (0.20, 0.024, 0.062), 0.022, n=14, mat=L, sub=2,
             deform=lambda x, y, z: (lambda p: (p[0], p[1] - Rb, p[2] + bz))(bf(x, y, z)))
        for s in (-1, 1):
            a = s * 0.62
            bx, by = math.sin(a) * (Rb + 0.03), -math.cos(a) * (Rb + 0.03)
            rod(f"{tag}_backarm_{s}", (bx * 0.8, by * 0.8, zs - 0.01), (bx, by, bz - 0.03), 0.009, brass)


# ---------------------------------------------------------------- the foyer banquette
def build_banquette(R=1.3, tag="bq"):
    """A round button-tufted banquette with a tufted central column and a brass finial: the classic
    borne of a grand hotel lobby."""
    L = upholstery
    H, rr = 0.44, 0.06
    rows, per = 3, 36

    # plinth (dark wood, set back) and the seat drum
    lathe(f"{tag}_plinth", [(0, 0.08), (R - 0.05, 0.08), (R - 0.05, 0.0), (0, 0.0)], chair_wood, segs=128, sub=0)
    prof = [(0.0, H)]
    for k in range(1, 25):
        prof.append(((R - rr) * k / 24, H))
    for k in range(1, 9):
        a = math.pi / 2 * k / 8
        prof.append((R - rr + math.sin(a) * rr, H - rr + math.cos(a) * rr))
    for k in range(1, 10):
        prof.append((R, H - rr - (H - rr - 0.08) * k / 9))
    prof += [(R - 0.02, 0.07), (0, 0.07)]

    def seat_def(x, y, z):
        r = math.hypot(x, y)
        a = math.atan2(y, x)
        # button tufting on the top: rings of dimples, offset row to row
        if z > H - 0.01 and r > 0.5:
            best = 0.0
            for i, rc in enumerate((0.72, 0.92, 1.12)):
                n = int(2 * math.pi * rc / 0.2)
                off = (i % 2) * math.pi / n
                da = ((a - off) * n / (2 * math.pi)) % 1.0
                da = min(da, 1 - da) * 2 * math.pi * rc / n
                d2 = (r - rc) ** 2 + da ** 2
                best = max(best, math.exp(-d2 / 0.0035))
            z -= 0.034 * best
        return (x, y, z)
    lathe(f"{tag}_seat", prof, L, segs=256, deform=seat_def)
    pr = R - rr * (1 - math.sin(math.radians(45)))
    pz = H - rr * (1 - math.cos(math.radians(45)))
    tube(f"{tag}_piping", [(math.cos(t) * pr, math.sin(t) * pr, pz) for t in [2 * math.pi * k / 256 for k in range(256)]], 0.006, L)
    tube(f"{tag}_piping_lo", [(math.cos(t) * R, math.sin(t) * R, 0.085) for t in [2 * math.pi * k / 256 for k in range(256)]], 0.006, L)
    # buttons in the dimples
    for i, rc in enumerate((0.72, 0.92, 1.12)):
        n = int(2 * math.pi * rc / 0.2)
        off = (i % 2) * math.pi / n
        for k in range(n):
            a = off + 2 * math.pi * k / n
            sphere(f"{tag}_btn_{i}_{k}", (math.cos(a) * rc, math.sin(a) * rc, H - 0.03), 0.012, L)
    # the central tufted column and its brass cap
    cr, ch = 0.42, 0.78
    cprof = [(0, H + ch)]
    for k in range(1, 6):
        cprof.append((cr * k / 5, H + ch))
    for k in range(1, 21):
        cprof.append((cr, H + ch - ch * k / 20))
    cprof.append((0, H))

    def col_def(x, y, z):
        if 0.02 < z - H < ch - 0.02:
            a = math.atan2(y, x)
            best = 0.0
            for j, zc in enumerate((0.2, 0.4, 0.6)):
                n = 14
                off = (j % 2) * math.pi / n
                da = ((a - off) * n / (2 * math.pi)) % 1.0
                da = min(da, 1 - da) * 2 * math.pi * cr / n
                best = max(best, math.exp(-((z - H - zc) ** 2 + da ** 2) / 0.003))
            s = 1 - 0.09 * best
            x, y = x * s, y * s
        return (x, y, z)
    lathe(f"{tag}_column", cprof, L, segs=168, deform=col_def)
    for j, zc in enumerate((0.2, 0.4, 0.6)):
        off = (j % 2) * math.pi / 14
        for k in range(14):
            t = off + 2 * math.pi * k / 14
            sphere(f"{tag}_cbtn_{j}_{k}", (math.cos(t) * (cr * 0.92), math.sin(t) * (cr * 0.92), H + zc), 0.011, L)
    lathe(f"{tag}_cap", [(0, H + ch + 0.10), (0.06, H + ch + 0.10), (0.09, H + ch + 0.06), (cr + 0.03, H + ch + 0.02),
                         (cr + 0.035, H + ch), (cr - 0.01, H + ch - 0.01), (0, H + ch - 0.01)], brass, segs=96)
    lathe(f"{tag}_finial", [(0, H + ch + 0.36), (0.03, H + ch + 0.33), (0.045, H + ch + 0.26), (0.02, H + ch + 0.2), (0.03, H + ch + 0.14),
                            (0.016, H + ch + 0.1), (0, H + ch + 0.1)], brass, segs=48)


# ---------------------------------------------------------------- lamps
crystal_glass = principled("crystal_glass", (1.0, 1.0, 1.0), rough=0.0, emission=(1.0, 0.86, 0.66), strength=1.2)
crystal_glass.node_tree.nodes["Principled BSDF"].inputs["Transmission Weight"].default_value = 1.0
crystal_glass.node_tree.nodes["Principled BSDF"].inputs["IOR"].default_value = 1.52
flame = principled("flame_bulb", (0.0, 0.0, 0.0), emission=(1.0, 0.78, 0.50), strength=60.0)
candle_sleeve = principled("candle_sleeve", (0.80, 0.74, 0.62), rough=0.5, emission=(1.0, 0.8, 0.6), strength=0.4)
enamel_glow = principled("shade_enamel", (0.9, 0.85, 0.75), rough=0.4, emission=(1.0, 0.72, 0.45), strength=2.5)


def pendant_shade(tag, P, r=0.30):
    """A table pendant: a turned brass dome with a flared rim, white enamel inside, a frosted diffuser.
    P is the centre of the old shade (blender); the rod above is named *_rod so it stretches to the ceiling."""
    x, y, zc = P
    zt, zb = zc + 0.08, zc - 0.075
    out = [(0, zt + 0.03), (0.024, zt + 0.03), (0.026, zt + 0.004), (0.06, zt - 0.002)]
    for k in range(1, 11):                            # the dome's shoulder
        t = k / 10
        out.append((0.06 + (r * 0.93 - 0.06) * math.sin(t * math.pi / 2), zt - 0.002 - (zt - zb - 0.03) * (1 - math.cos(t * math.pi / 2))))
    out += [(r * 0.985, zb + 0.012), (r, zb + 0.002), (r, zb), (r - 0.006, zb), (0, zb + 0.004)]
    lathe(f"{tag}_shade", out, brass, segs=72, deform=lambda a, b, c: (a + x, b + y, c))
    inner = [(0, zt - 0.012), (0.055, zt - 0.014)]
    for k in range(1, 9):
        t = k / 8
        inner.append((0.055 + (r * 0.9 - 0.055) * math.sin(t * math.pi / 2), zt - 0.014 - (zt - zb - 0.035) * (1 - math.cos(t * math.pi / 2))))
    inner += [(r * 0.97, zb + 0.004), (0, zb + 0.004)]
    lathe(f"{tag}_shade_in", inner, enamel_glow, segs=72, deform=lambda a, b, c: (a + x, b + y, c - 0.003))
    cyl(f"{tag}_shade_glow", (x, y, zb + 0.022), r * 0.82, 0.006, lamp_glow, verts=64)
    lathe(f"{tag}_canopy_knop", [(0, zt + 0.07), (0.012, zt + 0.07), (0.018, zt + 0.05), (0.012, zt + 0.03), (0, zt + 0.03)], brass, segs=24,
          deform=lambda a, b, c: (a + x, b + y, c))


def _curve_pts(ctrl, n=24):
    """Catmull-Rom through the control points."""
    pts = []
    c = [ctrl[0]] + list(ctrl) + [ctrl[-1]]
    for i in range(1, len(c) - 2):
        p0, p1, p2, p3 = (Vector(c[i - 1]), Vector(c[i]), Vector(c[i + 1]), Vector(c[i + 2]))
        for k in range(n):
            t = k / n
            pts.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    pts.append(Vector(ctrl[-1]))
    return pts


def _prism(name, c, w, h, mat):
    """An octagonal crystal drop, point down."""
    bm = bmesh.new()
    top = bm.verts.new((c[0], c[1], c[2]))
    mid = [bm.verts.new((c[0] + math.cos(a) * w, c[1] + math.sin(a) * w, c[2] - h * 0.3)) for a in [2 * math.pi * k / 8 for k in range(8)]]
    bot = bm.verts.new((c[0], c[1], c[2] - h))
    for k in range(8):
        bm.faces.new((top, mid[k], mid[(k + 1) % 8]))
        bm.faces.new((bot, mid[(k + 1) % 8], mid[k]))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    return obj_from_mesh(name, me, mat)


def build_chandelier():
    """Size 1, hung from z = 0 (top of the body), about 0.95 m tall and 1.5 m across."""
    stem = [(0, 0.03), (0.035, 0.03), (0.035, -0.02), (0.02, -0.04), (0.05, -0.08), (0.02, -0.12), (0.018, -0.22),
            (0.06, -0.25), (0.02, -0.29), (0.018, -0.44), (0.09, -0.47), (0.16, -0.52), (0.17, -0.56), (0.12, -0.6),
            (0.03, -0.64), (0.025, -0.76), (0.05, -0.8), (0.02, -0.86), (0.0, -0.95)]
    lathe("chd_stem", stem, aged_brass, segs=48)
    tiers = [(10, -0.52, 0.74, -0.40, 0.11), (6, -0.25, 0.42, -0.12, 0.10)]
    tips = []
    for t, (n, zh, R, zt_, drop) in enumerate(tiers):
        for k in range(n):
            a = 2 * math.pi * (k + 0.5 * t) / n
            ca, sa = math.cos(a), math.sin(a)
            ctrl = [(0.1 * ca, 0.1 * sa, zh), (0.3 * R * ca, 0.3 * R * sa, zh - 0.07), (0.62 * R * ca, 0.62 * R * sa, zh - 0.04),
                    (0.9 * R * ca, 0.9 * R * sa, zt_ - 0.06), (R * ca, R * sa, zt_ - 0.03)]
            tube(f"chd_arm_{t}_{k}", [tuple(p) for p in _curve_pts(ctrl, 10)], 0.008, aged_brass, closed=False, res=3)
            tip = Vector((R * ca, R * sa, zt_))
            lathe(f"chd_cup_{t}_{k}", [(0, zt_ + 0.004), (0.045, zt_ + 0.012), (0.05, zt_ + 0.006), (0.02, zt_ - 0.02), (0.01, zt_ - 0.035), (0, zt_ - 0.035)],
                  aged_brass, segs=24, deform=lambda x, y, z, tip=tip: (x + tip.x, y + tip.y, z))
            cyl(f"chd_candle_{t}_{k}", (tip.x, tip.y, zt_ + 0.06), 0.012, 0.1, candle_sleeve, verts=16)
            b = sphere(f"chd_flame_{t}_{k}", (tip.x, tip.y, zt_ + 0.13), 0.013, flame)
            b.scale = (1, 1, 1.7)
            _prism(f"chd_drop_{t}_{k}", (tip.x, tip.y, zt_ - 0.04), 0.014, 0.07, crystal_glass)
            tips.append((t, tip))
        # festoons of beads between neighbouring arm tips
        mine = [tp for (tt, tp) in tips if tt == t]
        for k in range(n):
            A, Bt = mine[k], mine[(k + 1) % n]
            m = 14
            for q in range(1, m):
                u = q / m
                p = A.lerp(Bt, u)
                p.z -= drop * 4 * u * (1 - u) + 0.03
                sphere(f"chd_bead_{t}_{k}_{q}", tuple(p), 0.0085, crystal_glass)
    # the basket under the bowl: strands of beads ending in drops
    for k in range(28):
        a = 2 * math.pi * k / 28
        r0 = 0.15
        for q in range(7):
            rr_ = r0 * (1 - q / 9)
            sphere(f"chd_bsk_{k}_{q}", (math.cos(a) * rr_, math.sin(a) * rr_, -0.6 - q * 0.032), 0.008, crystal_glass)
        _prism(f"chd_bskdrop_{k}", (math.cos(a) * r0 * 0.25, math.sin(a) * r0 * 0.25, -0.83), 0.01, 0.05, crystal_glass)
    # the corona: crystal spires round the top
    for k in range(12):
        a = 2 * math.pi * k / 12
        o = _prism(f"chd_spire_{k}", (math.cos(a) * 0.12, math.sin(a) * 0.12, -0.05), 0.01, 0.09, crystal_glass)
        o.rotation_euler = (math.pi, 0, 0)
        o.location.z = -0.1


shade_silk = principled("sconce_silk", (0.95, 0.82, 0.62), rough=0.7, emission=(1.0, 0.70, 0.42), strength=9.0)


def build_sconce():
    """A wall sconce, wall at y = 0, sticking out along +y: an oval brass backplate, a swan-neck arm, a cup
    and a pleated silk drum shade. The light itself is a separate point light."""
    rbox("sc_plate", (0.05, 0.008, 0.09), 0.006, n=6, mat=aged_brass, deform=lambda x, y, z: (x, y + 0.008, z * (1 - 0.35 * (x / 0.05) ** 2)))
    ctrl = [(0, 0.012, -0.03), (0, 0.06, -0.06), (0, 0.13, -0.02), (0, 0.15, 0.05), (0, 0.15, 0.08)]
    tube("sc_arm", [tuple(p) for p in _curve_pts(ctrl, 10)], 0.007, aged_brass, closed=False, res=3)
    lathe("sc_cup", [(0, 0.10), (0.03, 0.10), (0.032, 0.095), (0.012, 0.075), (0, 0.075)], aged_brass, segs=24,
          deform=lambda x, y, z: (x, y + 0.15, z))
    n = 36

    def pleat(x, y, z):
        a = math.atan2(y, x)
        r = math.hypot(x, y)
        if r > 0.01:
            s = 1 + 0.035 * abs(math.sin(a * n / 2))
            x, y = x * s, y * s
        return (x, y + 0.15, z)
    lathe("sc_shade", [(0.055, 0.24), (0.058, 0.24), (0.085, 0.11), (0.082, 0.11), (0.052, 0.236)], shade_silk, segs=144, deform=pleat, sub=0)
    lathe("sc_shade_rim_t", [(0.057, 0.243), (0.06, 0.24), (0.057, 0.237)], aged_brass, segs=72, deform=lambda x, y, z: (x, y + 0.15, z), sub=0)
    lathe("sc_shade_rim_b", [(0.085, 0.113), (0.088, 0.11), (0.085, 0.107)], aged_brass, segs=72, deform=lambda x, y, z: (x, y + 0.15, z), sub=0)


_SCONCE = []


def hang_sconce(name, x, y, z, nx, ny, power, color):
    """A sconce on a wall whose face normal is (nx, ny), its plate centre at (x, y, z)."""
    if not _SCONCE:
        _SCONCE.append(_capture(build_sconce))
    put(_SCONCE[0], x, y, math.atan2(-nx, ny), name, z=z)
    point_light(f"{name}_l", (x + nx * 0.15, y + ny * 0.15, z + 0.17), power, color, 0.05)


_CHANDELIER = []


def hang_chandelier(name, cx, cy, top, size, power):
    if not _CHANDELIER:                                # built on first use: aged_brass comes later in the scene
        _CHANDELIER.append(_capture(build_chandelier))
    zb = top - 0.85 * size
    e = put(_CHANDELIER[0], cx, cy, 0.0, name, z=zb)
    e.scale = (size, size, size)
    cyl(f"{name}_chain", (cx, cy, (top + zb) / 2), 0.012, top - zb, aged_brass, verts=12)
    point_light(f"{name}_l", (cx, cy, zb - 0.42 * size), power * 2.0, (1.0, 0.8, 0.58), 0.35 * size)


# ---------------------------------------------------------------- templates and placing
CHAIR = _capture(build_table_chair)
BAR_STOOL = _capture(lambda: build_stool(0.80, True, "bst"))
SLOT_STOOL = _capture(lambda: build_stool(0.66, True, "sst"))
BANQUETTE = _capture(build_banquette)


def put(col, x, y, yaw, name, z=None):
    """Place a furniture collection at blender (x, y) on the floor, turned by yaw."""
    e = bpy.data.objects.new(name, None)
    e.instance_type = "COLLECTION"
    e.instance_collection = col
    e.location = (x, y, FLOOR if z is None else z)
    e.rotation_euler = (0, 0, yaw)
    scene.collection.objects.link(e)
    return e


def seat_facing(col, P, T, name, back_off=0.0):
    """Place a seat at blender point P (x, y) turned to face the point T."""
    fx, fy = T[0] - P[0], T[1] - P[1]
    yaw = math.atan2(-fx, fy)
    return put(col, P[0], P[1], yaw, name)
