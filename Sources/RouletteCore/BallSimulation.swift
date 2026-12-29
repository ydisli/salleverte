import Foundation
import simd

/// Deterministic ball physics for the wheel.
///
/// The ball is a sphere colliding with surfaces of revolution (exact in the meridian plane), the
/// 37 rotating frets (boxes) and the 8 static diamonds (capsules), with gravity, air drag,
/// restitution and Coulomb friction. The rotor turns at a constant rate.
///
/// The *outcome* is not decided here. `RouletteSpinPlanner` searches launch conditions until this
/// simulation lands the ball in the pocket the rules engine already chose.
public struct BallSimulation: Sendable {
    public struct Launch: Sendable {
        public var rotorAngle0: Double    // rotor angle at launch (rad)
        public var rotorOmega: Double     // rad/s, positive = increasing world angle
        public var ballAngle0: Double     // world angle where the ball enters the track
        public var ballSpeed: Double      // m/s along the track, opposite to the rotor
        public init(rotorAngle0: Double, rotorOmega: Double, ballAngle0: Double, ballSpeed: Double) {
            self.rotorAngle0 = rotorAngle0; self.rotorOmega = rotorOmega
            self.ballAngle0 = ballAngle0; self.ballSpeed = ballSpeed
        }
    }

    public struct Frame: Sendable { public var t: Float; public var position: SIMD3<Float> }

    public struct Result: Sendable {
        public var frames: [Frame]          // sampled at `sampleRate`
        public var settled: Bool
        public var settleTime: Double
        public var pocketIndex: Int         // index into EuropeanRoulette.wheelOrder
        public var localRestPosition: SIMD3<Float>  // ball centre in rotor space once settled
        public var impacts: [(t: Float, strength: Float, kind: Int)] // for audio/haptics: 0 track, 1 diamond, 2 fret, 3 rotor
        public var number: Int { EuropeanRoulette.wheelOrder[pocketIndex] }
    }

    public static let sampleRate = 240.0
    static let dt = 1.0 / 2000.0
    static let g = 9.81
    static let airDrag = 0.016          // 1/m  (a = -k|v|v)

    public static func rotorAngle(_ l: Launch, _ t: Double) -> Double { l.rotorAngle0 + l.rotorOmega * t }

    /// Rotate a point in the x-z plane so that rotor-local angle phi maps to world angle phi + a.
    @inline(__always) static func rot(_ p: SIMD3<Double>, _ a: Double) -> SIMD3<Double> {
        let c = cos(a), s = sin(a)
        return SIMD3(p.x * c - p.z * s, p.y, p.x * s + p.z * c)
    }

    struct Contact { var n: SIMD3<Double>; var depth: Double }

    @inline(__always)
    static func profileContact(_ p: SIMD3<Double>, _ prof: [(r: Double, y: Double)]) -> Contact? {
        let r = (p.x * p.x + p.z * p.z).squareRoot()
        let q = SIMD2(r, p.y)
        var best: (d2: Double, c: SIMD2<Double>)? = nil
        for i in 0..<(prof.count - 1) {
            let a = SIMD2(prof[i].r, prof[i].y), b = SIMD2(prof[i + 1].r, prof[i + 1].y)
            let ab = b - a
            let t = max(0, min(1, simd_dot(q - a, ab) / simd_dot(ab, ab)))
            let c = a + ab * t
            let d2 = simd_length_squared(q - c)
            if best == nil || d2 < best!.d2 { best = (d2, c) }
        }
        guard let b = best, b.d2 < WheelSpec.ballRadius * WheelSpec.ballRadius else { return nil }
        let d = b.d2.squareRoot()
        guard d > 1e-9, r > 1e-9 else { return nil }
        let n2 = (q - b.c) / d
        let radial = SIMD3(p.x / r, 0, p.z / r)
        return Contact(n: radial * n2.x + SIMD3(0, n2.y, 0), depth: WheelSpec.ballRadius - d)
    }

    /// Sphere vs the nearest fret box, in rotor space. Returns a world-space contact.
    @inline(__always)
    static func fretContact(_ p: SIMD3<Double>, rotor: Double) -> Contact? {
        let pl = rot(p, -rotor)
        let r = (pl.x * pl.x + pl.z * pl.z).squareRoot()
        guard r > WheelSpec.pocketInnerR - 0.012, r < WheelSpec.pocketOuterR + 0.012, pl.y < WheelSpec.fretTopY + 0.012 else { return nil }
        let phi = atan2(pl.z, pl.x)
        let k = (phi / WheelSpec.pocketAngle).rounded()
        let fa = k * WheelSpec.pocketAngle
        let er = SIMD3(cos(fa), 0, sin(fa)), et = SIMD3(-sin(fa), 0, cos(fa))
        let s = SIMD3(simd_dot(pl, er), pl.y, simd_dot(pl, et))
        let c = SIMD3(max(WheelSpec.pocketInnerR, min(WheelSpec.pocketOuterR, s.x)),
                      max(0, min(WheelSpec.fretTopY, s.y)),
                      max(-WheelSpec.fretHalfThickness, min(WheelSpec.fretHalfThickness, s.z)))
        let d = s - c
        let dist = simd_length(d)
        guard dist < WheelSpec.ballRadius, dist > 1e-9 else { return nil }
        let nl = (er * d.x + SIMD3(0, d.y, 0) + et * d.z) / dist
        return Contact(n: rot(nl, rotor), depth: WheelSpec.ballRadius - dist)
    }

    static let diamondSegments: [(a: SIMD3<Double>, b: SIMD3<Double>)] = (0..<WheelSpec.diamondCount).map { i in
        let (ang, radial) = WheelSpec.diamond(i)
        let er = SIMD3(cos(ang), 0, sin(ang)), et = SIMD3(-sin(ang), 0, cos(ang))
        let y = WheelSpec.statorConeY(atR: WheelSpec.diamondR) + 0.0035
        let c = er * WheelSpec.diamondR + SIMD3(0, y, 0)
        let axis = radial ? er : et
        let h = WheelSpec.diamondHalfLength
        if radial {
            // follow the cone slope
            let slope = (0.0625 - 0.0330) / (0.355 - 0.272)
            let dir = simd_normalize(axis + SIMD3(0, slope, 0))
            return (c - dir * h, c + dir * h)
        }
        return (c - axis * h, c + axis * h)
    }

    @inline(__always)
    static func diamondContact(_ p: SIMD3<Double>) -> (Contact, Int)? {
        let r = (p.x * p.x + p.z * p.z).squareRoot()
        guard abs(r - WheelSpec.diamondR) < 0.03 else { return nil }
        for (i, s) in diamondSegments.enumerated() {
            let ab = s.b - s.a
            let t = max(0, min(1, simd_dot(p - s.a, ab) / simd_dot(ab, ab)))
            let c = s.a + ab * t
            let d = p - c
            let dist = simd_length(d)
            let rr = WheelSpec.ballRadius + WheelSpec.diamondThickness
            if dist < rr, dist > 1e-9 { return (Contact(n: d / dist, depth: rr - dist), i) }
        }
        return nil
    }

    /// Impulse response against a surface moving with velocity `u`.
    @inline(__always)
    static func respond(_ v: inout SIMD3<Double>, _ c: Contact, u: SIMD3<Double>, e: Double, mu: Double) -> Double {
        var vr = v - u
        let vn = simd_dot(vr, c.n)
        guard vn < 0 else { return 0 }
        let rest = -vn < 0.08 ? 0.0 : e
        let jn = -(1 + rest) * vn
        vr += c.n * jn
        let vt = vr - c.n * simd_dot(vr, c.n)
        let vtl = simd_length(vt)
        if vtl > 1e-9 { vr -= vt * (min(vtl, mu * jn) / vtl) }
        v = vr + u
        return -vn
    }

    public static func run(_ l: Launch, maxTime: Double = 45) -> Result {
        let R = WheelSpec.ballRadius
        // Start on the track, high on the undercut wall.
        let r0 = 0.3755, y0 = 0.0905
        var p = SIMD3(r0 * cos(l.ballAngle0), y0, r0 * sin(l.ballAngle0))
        let dir = -SIMD3(-sin(l.ballAngle0), 0, cos(l.ballAngle0)) * (l.rotorOmega >= 0 ? 1.0 : -1.0)
        var v = dir * l.ballSpeed
        var t = 0.0
        var frames: [Frame] = []
        frames.reserveCapacity(Int(maxTime * sampleRate) + 2)
        var nextSample = 0.0
        var stillTime = 0.0
        var impacts: [(Float, Float, Int)] = []
        var lastImpactT = -1.0

        func record() { frames.append(Frame(t: Float(t), position: SIMD3<Float>(p))) }
        record(); nextSample += 1 / sampleRate

        while t < maxTime {
            let rotor = rotorAngle(l, t)
            // integrate
            v.y -= g * dt
            v -= v * (airDrag * simd_length(v) * dt)
            p += v * dt
            let rxz = (p.x * p.x + p.z * p.z).squareRoot()

            // stator
            if rxz > 0.255 {
                for _ in 0..<2 {
                    guard let c = profileContact(p, WheelSpec.statorProfile) else { break }
                    p += c.n * c.depth
                    let s = respond(&v, c, u: .zero, e: 0.35, mu: 0.021)
                    if s > 0.25, t - lastImpactT > 0.03 { impacts.append((Float(t), Float(s), 0)); lastImpactT = t }
                }
                if let (c, _) = diamondContact(p) {
                    p += c.n * c.depth
                    let s = respond(&v, c, u: .zero, e: 0.55, mu: 0.05)
                    if s > 0.1 { impacts.append((Float(t), Float(s), 1)); lastImpactT = t }
                }
            }
            // rotor surfaces (move with the rotor)
            let uAt: (SIMD3<Double>) -> SIMD3<Double> = { q in SIMD3(-q.z, 0, q.x) * l.rotorOmega }
            if rxz < 0.285 {
                for _ in 0..<2 {
                    guard let c = profileContact(p, WheelSpec.rotorProfile) else { break }
                    p += c.n * c.depth
                    let s = respond(&v, c, u: uAt(p - c.n * R), e: 0.45, mu: 0.07)
                    if s > 0.2, t - lastImpactT > 0.03 { impacts.append((Float(t), Float(s), 3)); lastImpactT = t }
                }
                if let c = fretContact(p, rotor: rotor) {
                    p += c.n * c.depth
                    let s = respond(&v, c, u: uAt(p - c.n * R), e: 0.5, mu: 0.08)
                    if s > 0.12, t - lastImpactT > 0.02 { impacts.append((Float(t), Float(s), 2)); lastImpactT = t }
                }
            }
            // never escape the bowl
            if p.y < 0 || rxz > 0.40 { break }

            t += dt
            if t >= nextSample { record(); nextSample += 1 / sampleRate }

            // settle detection: in a pocket, moving with the rotor
            let rel = simd_length(v - uAt(p))
            if rxz > WheelSpec.pocketInnerR, rxz < WheelSpec.pocketOuterR, p.y < WheelSpec.pocketFloorY + R + 0.004, rel < 0.03 {
                stillTime += dt
                if stillTime > 0.6 { break }
            } else {
                stillTime = 0
            }
        }
        let rotor = rotorAngle(l, t)
        let pl = rot(p, -rotor)
        var phi = atan2(pl.z, pl.x)
        if phi < 0 { phi += 2 * .pi }
        let idx = Int(phi / WheelSpec.pocketAngle) % EuropeanRoulette.pocketCount
        return Result(frames: frames, settled: stillTime > 0.6, settleTime: t, pocketIndex: idx,
                      localRestPosition: SIMD3<Float>(pl), impacts: impacts)
    }
}

/// Finds launch conditions whose physics lands on a pre-decided number.
///
/// A few workers, not every core: the search runs beside the picture and the rest of the Mac, and a throw takes
/// a couple of milliseconds, so a handful find the number in a few dozen milliseconds. It always ends: after
/// `timeLimit` seconds the first throw that settled is taken (the caller pays out the number it lands on).
public enum RouletteSpinPlanner {
    public static func plan(target number: Int, rotorAngle0: Double, rotorOmega: Double,
                            launchAngle: Double, seed: UInt64,
                            workers: Int = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2)),
                            timeLimit: Double = 3.0) -> BallSimulation.Result {
        let target = EuropeanRoulette.pocketIndex(of: number)
        let batch = max(1, workers)
        let started = Date()
        var round: UInt64 = 0
        var fallback: BallSimulation.Result? = nil
        var any: BallSimulation.Result? = nil
        while true {
            let results = UnsafeMutableBufferPointer<BallSimulation.Result?>.allocate(capacity: batch)
            results.initialize(repeating: nil)
            DispatchQueue.concurrentPerform(iterations: batch) { i in
                var rng = SplitMix64(seed: seed &+ round &* 1000 &+ UInt64(i))
                let launch = BallSimulation.Launch(
                    rotorAngle0: rotorAngle0, rotorOmega: rotorOmega,
                    ballAngle0: launchAngle + Double.random(in: -0.25...0.25, using: &rng),
                    ballSpeed: Double.random(in: 3.7...4.5, using: &rng))
                results[i] = BallSimulation.run(launch)
            }
            let all = results.compactMap { $0 }
            results.deallocate()
            let good = all.filter { $0.settled && $0.settleTime < 26 }
            if let hit = good.first(where: { $0.pocketIndex == target }) { return hit }
            if fallback == nil { fallback = good.first }
            if any == nil { any = all.first }
            round += 1
            if Date().timeIntervalSince(started) > timeLimit, let f = fallback ?? any { return f }
        }
    }
}

public struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
