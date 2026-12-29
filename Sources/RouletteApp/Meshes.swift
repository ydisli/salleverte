import Foundation
import Metal
import simd
import RouletteCore

/// CPU-side mesh: 8 floats per vertex (position, normal, uv).
struct MeshData {
    var v: [Float] = []
    var i: [UInt32] = []
    var vertexCount: UInt32 { UInt32(v.count / 8) }

    mutating func add(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float>) {
        v += [p.x, p.y, p.z, n.x, n.y, n.z, uv.x, uv.y]
    }
    mutating func append(_ o: MeshData) {
        let base = vertexCount
        v += o.v
        i += o.i.map { $0 + base }
    }
}

enum Transform { case stator, rotor, ball }

struct GPUMesh {
    var vb: MTLBuffer
    var ib: MTLBuffer
    var count: Int
    var material: Int
    var transform: Transform
    var castsShadow = true
}

enum MeshBuilder {
    /// Surface of revolution. `profile` runs (r, y); normals are smoothed across joints with a
    /// turn below `smoothDeg` and split (hard edge) otherwise. u = angle / 2pi, v = arc length / total.
    static func lathe(_ profile: [(r: Double, y: Double)], segments: Int = 256, smoothDeg: Double = 32,
                      radialRipple: ((Double, Double) -> Double)? = nil, vRange: (Float, Float) = (0, 1),
                      flipNormals: Bool = false) -> MeshData {
        var m = MeshData()
        // per-segment 2D normals (pointing to the side the ball / viewer is on: left of the direction of travel
        // for profiles listed outer -> inner from above)
        let pts = profile.map { SIMD2<Double>($0.r, $0.y) }
        var segN: [SIMD2<Double>] = []
        for k in 0..<(pts.count - 1) {
            let t = simd_normalize(pts[k + 1] - pts[k])
            var n = SIMD2(t.y, -t.x)      // rotate -90 deg: up for profiles running outer -> inner
            if flipNormals { n = -n }
            segN.append(n)
        }
        // arc length for v
        var arc: [Double] = [0]
        for k in 1..<pts.count { arc.append(arc[k - 1] + simd_length(pts[k] - pts[k - 1])) }
        let total = max(arc.last!, 1e-9)
        // emit rings: duplicate at hard joints
        struct Ring { var p: SIMD2<Double>; var n: SIMD2<Double>; var v: Double }
        var rings: [[Ring]] = []   // list of strips; each strip is contiguous smooth rings
        var strip: [Ring] = []
        for k in 0..<pts.count {
            let v = arc[k] / total
            if k == 0 { strip.append(Ring(p: pts[k], n: segN[0], v: v)); continue }
            if k == pts.count - 1 { strip.append(Ring(p: pts[k], n: segN[k - 1], v: v)); rings.append(strip); break }
            let a = segN[k - 1], b = segN[k]
            let turn = acos(max(-1, min(1, simd_dot(a, b)))) * 180 / .pi
            if turn < smoothDeg {
                strip.append(Ring(p: pts[k], n: simd_normalize(a + b), v: v))
            } else {
                strip.append(Ring(p: pts[k], n: a, v: v))
                rings.append(strip)
                strip = [Ring(p: pts[k], n: b, v: v)]
            }
        }
        let vr0 = vRange.0, vr1 = vRange.1
        for s in rings where s.count >= 2 {
            let base = m.vertexCount
            for ring in s {
                for j in 0...segments {
                    let a = Double(j) / Double(segments) * 2 * .pi
                    var r = ring.p.x
                    if let rip = radialRipple { r += rip(a, ring.p.y) }
                    let p = SIMD3<Float>(Float(r * cos(a)), Float(ring.p.y), Float(r * sin(a)))
                    let n = SIMD3<Float>(Float(ring.n.x * cos(a)), Float(ring.n.y), Float(ring.n.x * sin(a)))
                    m.add(p, simd_normalize(n), SIMD2(Float(j) / Float(segments), vr0 + (vr1 - vr0) * Float(ring.v)))
                }
            }
            let stride = UInt32(segments + 1)
            for k in 0..<(s.count - 1) {
                for j in 0..<segments {
                    let a = base + UInt32(k) * stride + UInt32(j)
                    let b = a + stride
                    m.i += [a, b, a + 1, a + 1, b, b + 1]
                }
            }
        }
        return m
    }

    /// Axis-aligned box in a local frame (er, up, et), centred at c.
    static func orientedBox(center c: SIMD3<Float>, er: SIMD3<Float>, et: SIMD3<Float>, half h: SIMD3<Float>) -> MeshData {
        var m = MeshData()
        let up = SIMD3<Float>(0, 1, 0)
        let axes = [er, up, et]
        for face in 0..<6 {
            let ax = face / 2, sgn: Float = face % 2 == 0 ? 1 : -1
            let n = axes[ax] * sgn
            let u = axes[(ax + 1) % 3], w = axes[(ax + 2) % 3]
            let hu = [h.x, h.y, h.z][(ax + 1) % 3], hw = [h.x, h.y, h.z][(ax + 2) % 3], hn = [h.x, h.y, h.z][ax]
            let base = m.vertexCount
            for (su, sw) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
                m.add(c + n * hn + u * (hu * su) + w * (hw * sw), n, SIMD2((su + 1) / 2, (sw + 1) / 2))
            }
            if sgn > 0 { m.i += [base, base + 1, base + 2, base, base + 2, base + 3] }
            else { m.i += [base, base + 2, base + 1, base, base + 3, base + 2] }
        }
        return m
    }

    static func sphere(radius: Float, seg: Int = 48, rings: Int = 32) -> MeshData {
        var m = MeshData()
        for y in 0...rings {
            let th = Float(y) / Float(rings) * .pi
            for x in 0...seg {
                let ph = Float(x) / Float(seg) * 2 * .pi
                let n = SIMD3<Float>(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
                m.add(n * radius, n, SIMD2(Float(x) / Float(seg), Float(y) / Float(rings)))
            }
        }
        for y in 0..<rings {
            for x in 0..<seg {
                let a = UInt32(y * (seg + 1) + x), b = a + UInt32(seg + 1)
                m.i += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return m
    }

    /// Elongated diamond deflector (a stretched octahedron with bevel-ish proportions), smooth-ish faces.
    static func diamond(center c: SIMD3<Float>, axis: SIMD3<Float>, side: SIMD3<Float>, up: SIMD3<Float>,
                        halfLen: Float, halfWidth: Float, height: Float) -> MeshData {
        var m = MeshData()
        let tipA = c + axis * halfLen, tipB = c - axis * halfLen
        let top = c + up * height, l = c + side * halfWidth, r = c - side * halfWidth
        let bottom = c - up * 0.002
        let tris: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            (tipA, top, l), (tipA, r, top), (tipB, l, top), (tipB, top, r),
            (tipA, l, bottom), (tipA, bottom, r), (tipB, bottom, l), (tipB, r, bottom),
        ]
        for (a, b, cc) in tris {
            var n = simd_normalize(simd_cross(b - a, cc - a))
            if simd_dot(n, (a + b + cc) / 3 - c) < 0 { n = -n }
            let base = m.vertexCount
            m.add(a, n, .zero); m.add(b, n, .zero); m.add(cc, n, .zero)
            if simd_dot(simd_cross(b - a, cc - a), n) > 0 { m.i += [base, base + 1, base + 2] }
            else { m.i += [base, base + 2, base + 1] }
        }
        return m
    }
}

/// Materials (index = material id used by meshes).
enum Mat: Int, CaseIterable {
    case housingTop, housingSide, track, statorCone, brass, nickel, numberRing, pocketFloor, rotorVeneer, ball, pocketWall, fret, chip, card, reel, knob, die, screen, wheelFace, lacquer, leather

    var gpu: MaterialGPU {
        switch self {
        // base rgb (tint for textured), roughness | metallic, coat, coat rough, texMode | uvScale, ao, specScale
        case .housingTop:  return .init(base: [0.34, 0.235, 0.17, 0.45], props: [0, 1, 0.035, 1], extra: [1.1, 0, 1, 0])
        case .housingSide: return .init(base: [0.36, 0.25, 0.19, 0.45], props: [0, 1, 0.05, 2], extra: [3.0, 0, 1, 0])
        case .track:       return .init(base: [0.30, 0.20, 0.145, 0.40], props: [0, 0.9, 0.07, 1], extra: [1.3, 0, 1, 0])
        case .statorCone:  return .init(base: [0.46, 0.33, 0.25, 0.42], props: [0, 1, 0.03, 1], extra: [1.15, 0, 1, 0])
        case .brass:       return .init(base: [0.88, 0.68, 0.37, 0.15], props: [1, 0, 0, 0], extra: [1, 0, 1, 0])
        case .nickel:      return .init(base: [0.80, 0.77, 0.71, 0.215], props: [1, 0, 0, 0], extra: [1, 0, 1, 0])
        case .numberRing:  return .init(base: [0.50, 0.49, 0.47, 0.40], props: [0, 1, 0.03, 3], extra: [1, 0, 1, 0])
        case .pocketFloor: return .init(base: [0.75, 0.75, 0.75, 0.30], props: [0, 0.8, 0.06, 4], extra: [1, 0, 1, 0])
        case .rotorVeneer: return .init(base: [1.0, 1.0, 1.0, 0.42], props: [0, 1, 0.035, 5], extra: [1.3, 0, 1, 0])
        case .ball:        return .init(base: [0.86, 0.82, 0.72, 0.22], props: [0, 0.7, 0.04, 0], extra: [1, 0, 1, 0])
        case .pocketWall:  return .init(base: [0.86, 0.83, 0.77, 0.26], props: [1, 0, 0, 7], extra: [1, 0, 1, 0])
        case .fret:        return .init(base: [0.93, 0.74, 0.42, 0.30], props: [1, 0, 0, 6], extra: [1, 0, 1, 0])
        case .chip:        return .init(base: [1.0, 1.0, 1.0, 0.6], props: [0, 0.0, 0.3, 8], extra: [1, 0, 1, 0])
        case .card:        return .init(base: [1.0, 1.0, 1.0, 0.42], props: [0, 0.30, 0.18, 9], extra: [1, 0, 1, 0])
        case .reel:        return .init(base: [1.0, 1.0, 1.0, 0.5], props: [0, 0, 0, 10], extra: [1, 0, 1, 0])
        case .knob:        return .init(base: [0.42, 0.018, 0.016, 0.18], props: [0, 1.0, 0.04, 0], extra: [1, 0, 1, 0])
        case .die:         return .init(base: [0.36, 0.010, 0.014, 0.22], props: [0, 1.0, 0.03, 11], extra: [1, 0, 1, 0])
        case .screen:      return .init(base: [1.0, 1.0, 1.0, 0.1], props: [0, 0, 0, 12], extra: [1, 0, 1, 0])
        case .wheelFace:   return .init(base: [1.0, 1.0, 1.0, 0.45], props: [0, 0.9, 0.06, 13], extra: [1, 0, 1, 0])
        case .lacquer:     return .init(base: [0.20, 0.010, 0.012, 0.35], props: [0, 1.0, 0.05, 0], extra: [1, 0, 1, 0])
        case .leather:     return .init(base: [0.22, 0.095, 0.035, 0.55], props: [0, 0.2, 0.3, 0], extra: [1, 0, 1, 0])
        }
    }
}

enum WheelModel {
    /// Extra rings along a profile (at most `step` apart), so baked occlusion has vertices to live on.
    static func fine(_ p: [(r: Double, y: Double)], step: Double = 0.004) -> [(r: Double, y: Double)] {
        var out: [(r: Double, y: Double)] = [p[0]]
        for k in 1..<p.count {
            let a = p[k - 1], b = p[k]
            let n = max(1, Int((hypot(b.r - a.r, b.y - a.y) / step).rounded(.up)))
            for j in 1...n { let t = Double(j) / Double(n); out.append((r: a.r + (b.r - a.r) * t, y: a.y + (b.y - a.y) * t)) }
        }
        return out
    }

    /// A brass canoe: a slim ellipsoid half sunk in the cone.
    static func canoe(center c: SIMD3<Float>, axis: SIMD3<Float>, side: SIMD3<Float>, up: SIMD3<Float>, half h: SIMD3<Float>) -> MeshData {
        var m = MeshBuilder.sphere(radius: 1, seg: 32, rings: 20)
        for k in stride(from: 0, to: m.v.count, by: 8) {
            let q = SIMD3(m.v[k], m.v[k + 1], m.v[k + 2])
            let taper = 1 - 0.35 * q.x * q.x                       // pointed ends
            let p = c + axis * (q.x * h.x) + up * (q.y * h.y * taper) + side * (q.z * h.z * taper)
            let n = simd_normalize(axis * (q.x / h.x) + up * (q.y / h.y) + side * (q.z / h.z))
            (m.v[k], m.v[k + 1], m.v[k + 2]) = (p.x, p.y, p.z)
            (m.v[k + 3], m.v[k + 4], m.v[k + 5]) = (n.x, n.y, n.z)
        }
        return m
    }

    /// One separator between two pockets: a brass blade whose top is chamfered to a ridge that slopes down at both ends.
    static func fret(er: SIMD3<Float>, et: SIMD3<Float>, r0: Float, r1: Float, yBot: Float, yTop: Float, half t: Float) -> MeshData {
        var m = MeshData()
        let up = SIMD3<Float>(0, 1, 0)
        let slope: Float = 0.006, drop: Float = 0.005, ch: Float = 0.0016
        // outline along the radius: (r, shoulder height, ridge height)
        let st: [(Float, Float)] = [(r0, yTop - drop), (r0 + slope, yTop), (r1 - slope, yTop), (r1, yTop - drop)]
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ out: SIMD3<Float>) {
            var n = simd_normalize(simd_cross(b - a, c - a)); if simd_dot(n, out) < 0 { n = -n }
            let k = m.vertexCount
            for p in [a, b, c, d] { m.add(p, n, .zero) }
            m.i += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        for k in 0..<3 {
            let (ra, ya) = st[k], (rb, yb) = st[k + 1]
            for s in [Float(1), -1] {
                let o = et * (s * t)
                quad(er * ra + up * yBot + o, er * rb + up * yBot + o, er * rb + up * (yb - ch) + o, er * ra + up * (ya - ch) + o, et * s)
                quad(er * ra + up * (ya - ch) + o, er * rb + up * (yb - ch) + o, er * rb + up * yb + o * 0.5, er * ra + up * ya + o * 0.5, et * s + up)
            }
            quad(er * ra + up * ya + et * (t * 0.5), er * rb + up * yb + et * (t * 0.5), er * rb + up * yb - et * (t * 0.5), er * ra + up * ya - et * (t * 0.5), up)
        }
        return m
    }

    /// Builds every mesh of the wheel, grouped by material and transform.
    static func build() -> [(MeshData, Mat, Transform)] {
        var out: [(MeshData, Mat, Transform)] = []
        let S = WheelSpec.self
        let ringSeg = 37 * 12          // rotor rings line up with the pockets

        // ---- stator / housing
        out.append((MeshBuilder.lathe(fine([(0.41, -0.002), (0.41, 0.084), (0.4085, 0.094), (0.404, 0.0995), (0.399, 0.1012)], step: 0.01), segments: 256, smoothDeg: 50), .housingSide, .stator))
        out.append((MeshBuilder.lathe([(0.399, 0.1012), (0.392, 0.1016), (0.388, 0.1012), (0.386, 0.1005)], segments: 256, smoothDeg: 50), .housingTop, .stator))
        // a fine brass bead let into the rim
        out.append((MeshBuilder.lathe([(0.3972, 0.1012), (0.3970, 0.1021), (0.3962, 0.1026), (0.3954, 0.1021), (0.3952, 0.1014)], segments: 256, smoothDeg: 60), .brass, .stator))
        let stat = S.statorProfile
        let coneStart = stat.firstIndex { $0.r <= 0.3551 }!
        out.append((MeshBuilder.lathe(fine(Array(stat[0...coneStart])), segments: 256, smoothDeg: 40), .track, .stator))
        out.append((MeshBuilder.lathe(fine(Array(stat[coneStart...]) + [(0.2705, 0.012)]), segments: 256, smoothDeg: 40), .statorCone, .stator))
        // nickel ring where the cone meets the track
        out.append((MeshBuilder.lathe([(0.3565, 0.0632), (0.3555, 0.0640), (0.3535, 0.0634), (0.3530, 0.0618)], segments: 256, smoothDeg: 70), .nickel, .stator))
        // canoe-shaped deflectors, alternately along and across the slope
        var dia = MeshData()
        for k in 0..<S.diamondCount {
            let (ang, radial) = S.diamond(k)
            let er = SIMD3<Float>(Float(cos(ang)), 0, Float(sin(ang))), et = SIMD3<Float>(Float(-sin(ang)), 0, Float(cos(ang)))
            let slope = Float((0.0625 - 0.0330) / (0.355 - 0.272))
            let coneUp = simd_normalize(SIMD3<Float>(0, 1, 0) - er * slope)
            let c = er * Float(S.diamondR) + SIMD3(0, Float(S.statorConeY(atR: S.diamondR)) + 0.0010, 0)
            let axis = radial ? simd_normalize(er + SIMD3(0, slope, 0)) : et
            let side = radial ? et : simd_normalize(simd_cross(coneUp, et))
            dia.append(canoe(center: c, axis: axis, side: side, up: coneUp, half: [Float(S.diamondHalfLength + 0.006), 0.0062, 0.0050]))
        }
        out.append((dia, .brass, .stator))

        // ---- rotor
        let rp = S.rotorProfile
        out.append((MeshBuilder.lathe([(0.2695, 0.0200), (0.2695, 0.0255), (0.2685, 0.0290), (0.2670, 0.0300)], segments: 256, smoothDeg: 50), .nickel, .rotor))
        out.append((MeshBuilder.lathe(fine([rp[1], rp[2]]), segments: ringSeg, vRange: (0.0, 0.72)), .numberRing, .rotor))
        // the ring's inner lip and the outer pocket wall
        out.append((MeshBuilder.lathe([(0.2402, 0.0243), (0.2396, 0.0250), (0.2388, 0.0248), (0.2386, 0.0238)], segments: 256, smoothDeg: 70), .nickel, .rotor))
        out.append((MeshBuilder.lathe(fine([rp[2], rp[3]]), segments: ringSeg), .pocketWall, .rotor))
        out.append((MeshBuilder.lathe(fine([rp[3], rp[4]]), segments: ringSeg), .pocketFloor, .rotor))
        out.append((MeshBuilder.lathe(fine([rp[4], rp[5]]), segments: ringSeg), .pocketWall, .rotor))
        // polished nickel band between the pockets and the veneered cone
        out.append((MeshBuilder.lathe([(0.2006, 0.0255), (0.2000, 0.0268), (0.1985, 0.0274), (0.1935, 0.0282), (0.1925, 0.0278)], segments: 256, smoothDeg: 60), .nickel, .rotor))
        out.append((MeshBuilder.lathe(fine([(0.1995, 0.0258)] + Array(rp[6...8])), segments: ringSeg, smoothDeg: 40), .rotorVeneer, .rotor))
        // frets
        var frets = MeshData()
        for k in 0..<EuropeanRoulette.pocketCount {
            let a = Double(k) * S.pocketAngle
            let er = SIMD3<Float>(Float(cos(a)), 0, Float(sin(a))), et = SIMD3<Float>(Float(-sin(a)), 0, Float(cos(a)))
            frets.append(fret(er: er, et: et, r0: Float(S.pocketInnerR), r1: Float(S.pocketOuterR), yBot: Float(S.pocketFloorY) - 0.001,
                              yTop: Float(S.fretTopY), half: Float(S.fretHalfThickness)))
        }
        out.append((frets, .fret, .rotor))

        // turret, turned from solid brass: plain drum with two fine grooves, stepped plinth, waisted column, reel-shaped capital, finial
        let base: [(r: Double, y: Double)] = [(0.0640, 0.0560), (0.0640, 0.0600), (0.0632, 0.0612), (0.0612, 0.0616), (0.0606, 0.0624)]
        let drum: [(r: Double, y: Double)] = [(0.0606, 0.0624), (0.0604, 0.0650), (0.0600, 0.0656), (0.0600, 0.0662), (0.0603, 0.0668),
                                              (0.0600, 0.0720), (0.0594, 0.0770), (0.0590, 0.0776), (0.0590, 0.0782), (0.0593, 0.0788), (0.0594, 0.0815), (0.0606, 0.0820)]
        let column: [(r: Double, y: Double)] = [
            (0.0606, 0.0820), (0.0622, 0.0832), (0.0628, 0.0850), (0.0618, 0.0868), (0.0590, 0.0874),
            (0.0560, 0.0876), (0.0552, 0.0884), (0.0540, 0.0920), (0.0500, 0.0960), (0.0440, 0.0990), (0.0360, 0.1010),
            (0.0340, 0.1014), (0.0334, 0.1026), (0.0334, 0.1050), (0.0322, 0.1062), (0.0270, 0.1068),
            (0.0230, 0.1085), (0.0206, 0.1110), (0.0200, 0.1135), (0.0210, 0.1158),
            (0.0250, 0.1172), (0.0260, 0.1190), (0.0252, 0.1208), (0.0235, 0.1216),
            (0.0248, 0.1236), (0.0262, 0.1262), (0.0264, 0.1290), (0.0250, 0.1330), (0.0212, 0.1410), (0.0180, 0.1490), (0.0164, 0.1550),
            (0.0162, 0.1570), (0.0190, 0.1580), (0.0198, 0.1594), (0.0190, 0.1608), (0.0168, 0.1614),
            (0.0160, 0.1630), (0.0160, 0.1650), (0.0300, 0.1662), (0.0318, 0.1670), (0.0322, 0.1684), (0.0322, 0.1760), (0.0316, 0.1774), (0.0300, 0.1780),
            (0.0180, 0.1790), (0.0130, 0.1806), (0.0112, 0.1830), (0.0118, 0.1852), (0.0140, 0.1880), (0.0146, 0.1906), (0.0134, 0.1936), (0.0100, 0.1960), (0.0050, 0.1973), (0.0001, 0.1976),
        ]
        out.append((MeshBuilder.lathe(base, segments: 192, smoothDeg: 38), .brass, .rotor))
        out.append((MeshBuilder.lathe(drum, segments: 192, smoothDeg: 38), .brass, .rotor))
        out.append((MeshBuilder.lathe(column, segments: 192, smoothDeg: 38), .brass, .rotor))
        return out
    }
}
