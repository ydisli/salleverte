import Foundation
import simd
import Observation
import QuartzCore
import CrapsCore

/// Where things are on the craps table (scene_spec.json "craps", tools/gen_craps_felt.swift).
/// Table-local frame: x along the table (the player's right), z towards the player, h up from the felt.
/// The player stands on the wall side of the table, which runs along the app's z axis.
enum CrapsTable {
    private static let spec = try? Assets.spec()
    static let origin: SIMD3<Float> = spec.map { SIMD3($0.craps.origin[0], $0.craps.origin[1], $0.craps.origin[2]) } ?? [-4.9, 0, -1.5]
    static let feltY: Float = 0.0008
    static let halfLength: Float = 1.30, halfWidth: Float = 0.525

    static func world(_ x: Float, _ z: Float, _ h: Float = 0) -> SIMD3<Float> { origin + SIMD3(-z, feltY + h, x) }
    /// Table-local (x, h, z) to app space.
    static func world(_ p: SIMD3<Float>) -> SIMD3<Float> { world(p.x, p.z, p.y) }
    static func local(_ w: SIMD3<Float>) -> SIMD2<Float> { SIMD2(w.z - origin.z, origin.x - w.x) }

    struct Rect {
        var x0, x1, z0, z1: Float
        init(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) { self.x0 = x0; self.x1 = x1; self.z0 = z0; self.z1 = z1 }
        func contains(_ p: SIMD2<Float>) -> Bool { p.x >= x0 && p.x <= x1 && p.y >= z0 && p.y <= z1 }
        var center: SIMD2<Float> { SIMD2((x0 + x1) / 2, (z0 + z1) / 2) }
        var half: SIMD2<Float> { SIMD2((x1 - x0) / 2, (z1 - z0) / 2) }
    }

    /// What a click on the layout means; the model turns it into a bet for the state of the game.
    enum Spot: Hashable { case pass, dontPass, come, dontCome, field, number(Int), seven, anyCraps, hard(Int), aces, aceDeuce, eleven, twelve }

    static let boxW: Float = (1.24 - 0.54) / 6
    static func box(_ n: Int) -> Rect {
        let k = Float(CrapsBet.pointNumbers.firstIndex(of: n) ?? 0)
        return Rect(0.54 + k * boxW, 0.54 + (k + 1) * boxW, -0.49, -0.27)
    }
    static let regions: [(Spot, Rect)] = {
        var r: [(Spot, Rect)] = [(.dontCome, Rect(0.40, 0.54, -0.49, -0.27))]
        for n in CrapsBet.pointNumbers { r.append((.number(n), box(n))) }
        r += [
            (.come, Rect(0.40, 1.24, -0.27, -0.05)),
            (.field, Rect(0.40, 1.24, -0.05, 0.15)),
            (.dontPass, Rect(0.40, 1.24, 0.15, 0.23)),
            (.pass, Rect(0.40, 1.24, 0.23, 0.35)),
            (.seven, Rect(-0.36, 0.36, -0.47, -0.39)),
            (.hard(6), Rect(-0.36, 0, -0.39, -0.25)), (.hard(10), Rect(0, 0.36, -0.39, -0.25)),
            (.hard(8), Rect(-0.36, 0, -0.25, -0.11)), (.hard(4), Rect(0, 0.36, -0.25, -0.11)),
            (.aces, Rect(-0.36, -0.18, -0.11, 0.07)), (.aceDeuce, Rect(-0.18, 0, -0.11, 0.07)),
            (.eleven, Rect(0, 0.18, -0.11, 0.07)), (.twelve, Rect(0.18, 0.36, -0.11, 0.07)),
            (.anyCraps, Rect(-0.36, 0.36, 0.07, 0.15)),
        ]
        return r
    }()

    /// The far end of the layout is a mirror image of the player's end.
    static func spot(at p: SIMD2<Float>) -> Spot? {
        var q = p
        if q.x < -0.40 { q.x = -q.x }
        return regions.first { $0.1.contains(q) }?.0
    }
    static func rect(_ s: Spot) -> Rect? { regions.first { $0.0 == s }?.1 }

    /// Where the chips for a bet sit.
    static func chipSpot(_ b: CrapsBet) -> SIMD2<Float> {
        func bx(_ n: Int) -> Float { box(n).center.x }
        switch b {
        case .pass: return [0.66, 0.262]
        case .passOdds: return [0.672, 0.322]
        case .dontPass: return [1.10, 0.19]
        case .dontPassOdds: return [1.155, 0.19]
        case .come: return [0.70, -0.16]
        case .dontCome: return [0.47, -0.41]
        case .comePoint(let n): return [bx(n) - 0.024, -0.42]
        case .comeOdds(let n): return [bx(n) + 0.024, -0.42]
        case .dontComePoint(let n): return [bx(n) - 0.024, -0.47]
        case .dontComeOdds(let n): return [bx(n) + 0.024, -0.47]
        case .field: return [0.66, 0.075]
        case .place(let n): return [bx(n), -0.302]
        case .hard(let n): return rect(.hard(n))!.center + [0, -0.035]
        case .anySeven: return [-0.25, -0.43]
        case .anyCraps: return [-0.25, 0.11]
        case .aces: return rect(.aces)!.center + [0, -0.03]
        case .aceDeuce: return rect(.aceDeuce)!.center + [0, -0.03]
        case .eleven: return rect(.eleven)!.center + [0, -0.03]
        case .twelve: return rect(.twelve)!.center + [0, -0.03]
        }
    }
    /// The ON puck sits on the point's box; OFF waits in the don't come bar.
    static func puckSpot(point: Int?) -> SIMD2<Float> {
        if let p = point { return [box(p).center.x, -0.362] }
        return [0.47, -0.315]
    }
    static let diceHome = SIMD2<Float>(0.28, 0.24)
    static let house = SIMD2<Float>(0.0, -0.50)
}

// MARK: - dice

/// Two thrown dice, simulated as rigid cubes before they are shown: the throw is drawn first, then a
/// physically plausible flight (felt, rails, the rubber pyramids at the far end) is simulated and the
/// pips are put on the cubes so the faces that end up on top show the roll that was drawn.
struct DiceThrow {
    static let half: Float = 0.0095            // 19 mm casino dice
    struct Key { var p: SIMD3<Float>; var q: simd_quatf }
    static let rate: Float = 120               // keyframes per second
    var keys: [[Key]] = [[], []]               // table-local (x, h, z)
    var labels: [simd_quatf] = [simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)]
    var restTime: Float = 0
    var wallHits: [Float] = []                 // times the dice hit the pyramids or the rails (sound)
    var bounces: [Float] = []                  // times they land on the felt

    var duration: Float { Float(keys[0].count - 1) / Self.rate }

    /// Canonical face normals: 1 +y, 6 -y, 2 +x, 5 -x, 3 +z, 4 -z (shader texMode 11 draws the same).
    static func normal(of v: Int) -> SIMD3<Float> {
        switch v {
        case 1: return [0, 1, 0]
        case 6: return [0, -1, 0]
        case 2: return [1, 0, 0]
        case 5: return [-1, 0, 0]
        case 3: return [0, 0, 1]
        default: return [0, 0, -1]
        }
    }

    func pose(_ i: Int, at t: Float) -> (p: SIMD3<Float>, q: simd_quatf) {
        let k = keys[i]
        let f = max(0, min(Float(k.count - 1), t * Self.rate))
        let a = Int(f), b = min(k.count - 1, a + 1), u = f - Float(a)
        return (simd_mix(k[a].p, k[b].p, SIMD3(repeating: u)), simd_slerp(k[a].q, k[b].q, u) * labels[i])
    }

    /// Simulate a throw from `from` that comes to rest showing `roll`.
    static func make<G: RandomNumberGenerator>(roll: Roll, from home: SIMD2<Float>, using g: inout G) -> DiceThrow {
        var best: DiceThrow?
        for _ in 0..<60 {
            if let t = simulate(from: home, using: &g) { best = t; break }
        }
        var t = best ?? simulate(from: home, using: &g, strict: false)!
        // put the pips on so the top faces show the roll
        let values = [roll.a, roll.b]
        for i in 0..<2 {
            let qf = t.keys[i].last!.q
            let upLocal = qf.inverse.act([0, 1, 0])
            let a = axis(upLocal)
            let n = normal(of: values[i])
            var L: simd_quatf
            let d = simd_dot(n, a)
            if d > 0.5 { L = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
            else if d < -0.5 {
                let perp = abs(a.x) < 0.5 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
                L = simd_quatf(angle: .pi, axis: perp)
            } else { L = simd_quatf(angle: .pi / 2, axis: simd_normalize(simd_cross(n, a))) }
            L = simd_quatf(angle: Float(Int.random(in: 0..<4, using: &g)) * .pi / 2, axis: a) * L
            t.labels[i] = L
        }
        return t
    }

    static func axis(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let a = abs(v)
        if a.x >= a.y && a.x >= a.z { return [v.x > 0 ? 1 : -1, 0, 0] }
        if a.y >= a.z { return [0, v.y > 0 ? 1 : -1, 0] }
        return [0, 0, v.z > 0 ? 1 : -1]
    }

    private struct Body { var p: SIMD3<Float>; var v: SIMD3<Float>; var q: simd_quatf; var w: SIMD3<Float>; var still: Float = 0; var asleep = false }

    private static func simulate<G: RandomNumberGenerator>(from home: SIMD2<Float>, using g: inout G, strict: Bool = true) -> DiceThrow? {
        let a = half
        let dt: Float = 1.0 / 1200
        let grav: Float = -9.81
        let invM: Float = 1 / 0.0075
        let invI: Float = 1 / (0.0075 * (2 * a) * (2 * a) / 6)
        let HL = CrapsTable.halfLength - 0.012, HW = CrapsTable.halfWidth          // inner faces of the end pyramids / side walls
        func rnd(_ r: ClosedRange<Float>) -> Float { Float.random(in: r, using: &g) }
        let speed = rnd(3.5...4.2), up = rnd(1.35...1.75), side = rnd(-0.55...(-0.15))
        var bodies: [Body] = (0..<2).map { i in
            let off: Float = i == 0 ? -0.018 : 0.018
            let v = SIMD3<Float>(-speed + rnd(-0.12...0.12), up + rnd(-0.1...0.1), side + rnd(-0.08...0.08))
            let w = SIMD3<Float>(rnd(-30...30), rnd(-30...30), rnd(-30...30))
            let q = simd_quatf(angle: rnd(0...6.28), axis: simd_normalize(SIMD3(rnd(-1...1), rnd(-1...1), rnd(-1...1)) + [0, 0.001, 0]))
            return Body(p: [home.x + off * 0.3, a + 0.002, home.y + off], v: v, q: q, w: w)
        }
        let corners: [SIMD3<Float>] = (0..<8).map { SIMD3(($0 & 1) == 0 ? -a : a, ($0 & 2) == 0 ? -a : a, ($0 & 4) == 0 ? -a : a) }
        // planes: n . x >= d
        let planes: [(n: SIMD3<Float>, d: Float, wall: Int)] = [
            ([0, 1, 0], 0, 0), ([1, 0, 0], -HL, 1), ([-1, 0, 0], -HL, 2), ([0, 0, 1], -HW, 3), ([0, 0, -1], -HW, 3),
        ]
        var out = DiceThrow()
        var hitPyramids = false
        var lastWall: Float = -1, lastFloor: [Float] = [-1, -1]
        let steps = Int(5.0 / dt)
        let every = Int((1 / dt) / rate)
        var restAt: Float?
        for step in 0...steps {
            let t = Float(step) * dt
            if step % every == 0 { for i in 0..<2 { out.keys[i].append(Key(p: bodies[i].p, q: bodies[i].q)) } }
            if let r = restAt, t > r + 0.05 { break }
            for i in 0..<2 where !bodies[i].asleep {
                var b = bodies[i]
                b.v.y += grav * dt
                b.p += b.v * dt
                let wl = simd_length(b.w)
                if wl > 1e-6 { b.q = simd_normalize(simd_quatf(angle: wl * dt, axis: b.w / wl) * b.q) }
                var onFloor = false
                for pl in planes {
                    var push: Float = 0
                    for c in corners {
                        let r = b.q.act(c)
                        let x = b.p + r
                        let pen = pl.d - simd_dot(pl.n, x)
                        guard pen > 0 else { continue }
                        push = max(push, pen)
                        if pl.wall == 0 { onFloor = true }
                        var n = pl.n
                        if pl.wall == 1 {                       // the rubber pyramids throw the die off at an angle
                            n = simd_normalize(n + SIMD3(0, rnd(-0.25...0.35), rnd(-0.45...0.45)))
                        }
                        let vel = b.v + simd_cross(b.w, r)
                        let vn = simd_dot(vel, n)
                        guard vn < 0 else { continue }
                        let e: Float = pl.wall == 0 ? (vn < -0.25 ? 0.32 : 0) : (pl.wall == 1 ? 0.55 : 0.4)
                        let rn = simd_cross(r, n)
                        let j = -(1 + e) * vn / (invM + simd_length_squared(rn) * invI)
                        b.v += n * j * invM
                        b.w += simd_cross(r, n * j) * invI
                        // friction
                        let vel2 = b.v + simd_cross(b.w, r)
                        let vt = vel2 - n * simd_dot(vel2, n)
                        let vtl = simd_length(vt)
                        if vtl > 1e-5 {
                            let tdir = vt / vtl
                            let rt = simd_cross(r, tdir)
                            let mu: Float = pl.wall == 0 ? 0.42 : 0.3
                            let jt = min(mu * j, vtl / (invM + simd_length_squared(rt) * invI))
                            b.v -= tdir * jt * invM
                            b.w -= simd_cross(r, tdir * jt) * invI
                        }
                        if pl.wall != 0 && vn < -0.3 && t - lastWall > 0.05 { out.wallHits.append(t); lastWall = t }
                        if pl.wall == 1 { hitPyramids = true }
                        if pl.wall == 0 && vn < -0.35 && t - lastFloor[i] > 0.06 { out.bounces.append(t); lastFloor[i] = t }
                    }
                    if push > 0 { b.p += pl.n * push }
                }
                if onFloor {
                    b.w *= (1 - 3.0 * dt)
                    b.v.x *= (1 - 0.8 * dt); b.v.z *= (1 - 0.8 * dt)
                }
                if onFloor && simd_length(b.v) < 0.03 && simd_length(b.w) < 0.8 { b.still += dt } else { b.still = 0 }
                if b.still > 0.12 {
                    b.asleep = true
                    b.v = .zero; b.w = .zero
                }
                bodies[i] = b
            }
            // the two dice knock each other (as spheres: good enough for a glancing touch)
            let d = bodies[1].p - bodies[0].p
            let dl = simd_length(d), R: Float = 2 * a * 1.08
            if dl < R && dl > 1e-5 {
                let n = d / dl
                let rv = simd_dot(bodies[1].v - bodies[0].v, n)
                if rv < 0 {
                    let j = -(1.5) * rv / 2
                    bodies[0].v -= n * j; bodies[1].v += n * j
                    bodies[0].asleep = false; bodies[1].asleep = false
                }
                bodies[0].p -= n * (R - dl) / 2; bodies[1].p += n * (R - dl) / 2
            }
            if restAt == nil && bodies.allSatisfy(\.asleep) { restAt = t }
        }
        guard let rest = restAt else { return strict ? nil : out.settled(bodies, at: 5) }
        if strict {
            guard hitPyramids else { return nil }
            for b in bodies {
                // must lie flat, well inside the tub, not stacked
                guard simd_dot(b.q.act(axis(b.q.inverse.act([0, 1, 0]))), [0, 1, 0]) > 0.985,
                      abs(b.p.x) < HL - 0.03, abs(b.p.z) < HW - 0.03, b.p.y < a * 1.3 else { return nil }
            }
            guard simd_distance(bodies[0].p, bodies[1].p) > 2.6 * a else { return nil }
        }
        return out.settled(bodies, at: rest)
    }

    /// Ease the resting dice exactly flat onto the felt.
    private func settled(_ bodies: [Body], at rest: Float) -> DiceThrow {
        var t = self
        t.restTime = rest
        for i in 0..<2 {
            let last = t.keys[i].last!
            let up = last.q.act(Self.axis(last.q.inverse.act([0, 1, 0])))
            let flat = simd_quatf(from: up, to: [0, 1, 0]) * last.q
            let target = Key(p: [last.p.x, Self.half, last.p.z], q: flat)
            for k in 1...8 {
                let u = Float(k) / 8
                t.keys[i].append(Key(p: simd_mix(last.p, target.p, SIMD3(repeating: u)), q: simd_slerp(last.q, flat, u)))
            }
        }
        let n = max(t.keys[0].count, t.keys[1].count)
        for i in 0..<2 { while t.keys[i].count < n { t.keys[i].append(t.keys[i].last!) } }
        return t
    }
}

// MARK: - the game

@MainActor @Observable
final class CrapsModel {
    enum Phase: Equatable { case betting, rolling, paying }

    let wallet: Wallet
    var chipIndex = 2
    private(set) var phase: Phase = .betting
    private(set) var game = CrapsGame()
    private(set) var notice: String?
    private(set) var lastResult: String?
    private(set) var lastRoll: Roll?
    private(set) var lastWin = 0
    private(set) var tick = 0
    var hover: CrapsTable.Spot?
    @ObservationIgnored var audio: WheelAudio?
    /// Switches the view between the betting camera and the dice camera.
    @ObservationIgnored var setCamera: ((String) -> Void)?

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var forced: [Roll] = []
    @ObservationIgnored private var dice: DiceThrow?
    @ObservationIgnored private var throwAt: Double = -100
    @ObservationIgnored private var homeFrom: [(p: SIMD3<Float>, q: simd_quatf)]?
    /// The faces up on the dice in front of the player: the last roll, once the stick has brought them back.
    @ObservationIgnored private var homeFaces = [1, 4]
    @ObservationIgnored private var homeAt: Double = -100
    @ObservationIgnored private var shown: [CrapsBet: Int] = [:]       // what lies on the layout
    @ObservationIgnored private var flights: [Flight] = []
    @ObservationIgnored private var shownPoint: Int?
    @ObservationIgnored private var puckMove: (from: SIMD2<Float>, to: SIMD2<Float>, at: Double)?
    @ObservationIgnored private var placedAt: [CrapsBet: Double] = [:]
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    struct Flight {
        var amount: Int
        var from: SIMD2<Float>
        var to: SIMD2<Float>
        var start: Double
        var duration: Double
        var dropFrom: Float = 0          // chips that arrive from above (payouts)
        var seed: Int
        var keep = false                 // stays at its destination until the layout is redrawn (moved come bets, payouts)
    }

    static let chipValues = Chips.values

    init(wallet: Wallet) { self.wallet = wallet }

    var chip: Int { Self.chipValues[chipIndex] }
    var canLeave: Bool { phase == .betting && game.bets.isEmpty }
    var canBet: Bool { phase == .betting }
    var atRisk: Int { game.bets.values.reduce(0, +) }
    var point: Int? { game.point }

    func forceForReview(_ rolls: [Roll]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        forced = rolls
    }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .rolling: return "Dice are out"
        case .paying: return lastResult ?? ""
        case .betting:
            if let r = lastResult { return r }
            if let p = game.point { return "Point is \(p)\(UI.key("  ·  Space to roll"))" }
            return game.bets.isEmpty ? "Coming out  ·  Place your bets" : "Coming out\(UI.key("  ·  Space to roll"))"
        }
    }

    func flash(_ s: String) {
        notice = s
        let k = tick + 1
        tick = k
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if tick == k { notice = nil }
        }
    }

    // MARK: betting

    /// The bet a click on this spot makes now. `odds` asks for the odds behind a come point.
    func bet(for s: CrapsTable.Spot, odds: Bool = false) -> CrapsBet? {
        switch s {
        case .pass: return game.isComeOut ? .pass : (game.bets[.pass] != nil ? .passOdds : nil)
        case .dontPass: return game.isComeOut ? .dontPass : (game.bets[.dontPass] != nil ? .dontPassOdds : nil)
        case .come: return .come
        case .dontCome: return .dontCome
        case .field: return .field
        case .number(let n):
            if odds {
                if game.bets[.comePoint(n)] != nil { return .comeOdds(n) }
                if game.bets[.dontComePoint(n)] != nil { return .dontComeOdds(n) }
                return nil
            }
            return .place(n)
        case .seven: return .anySeven
        case .anyCraps: return .anyCraps
        case .hard(let n): return .hard(n)
        case .aces: return .aces
        case .aceDeuce: return .aceDeuce
        case .eleven: return .eleven
        case .twelve: return .twelve
        }
    }

    func place(_ s: CrapsTable.Spot, odds: Bool = false) {
        guard phase == .betting else { return }
        lastResult = nil
        guard let b = bet(for: s, odds: odds) else {
            switch s {
            case .pass, .dontPass: flash("Odds go behind your line bet once a point is on")
            case .number: flash("No come bet on that number")
            default: break
            }
            return
        }
        let room = game.limit(b) - (game.bets[b] ?? 0)
        guard room > 0 else {
            flash(game.limit(b) == 0 ? "\(b) is not open now" : "\(b) is at its limit")
            return
        }
        let amount = min(chip, room, wallet.balance)
        guard amount > 0 else { flash("Not enough credits"); return }
        do { try game.add(b, amount) } catch { flash("\(b) is not open now"); return }
        wallet.balance -= amount
        shown = game.bets
        placedAt[b] = now()
        tick += 1
        audio?.schedule([(t: 0, strength: 0.7, kind: 4)], startingIn: 0)
    }

    /// Odds behind every line and come bet, one chip each, up to the limit.
    func addOdds() {
        guard phase == .betting, game.point != nil else { flash("Odds are taken once a point is on"); return }
        var any = false
        var targets: [CrapsBet] = []
        if game.bets[.pass] != nil { targets.append(.passOdds) }
        if game.bets[.dontPass] != nil { targets.append(.dontPassOdds) }
        for n in CrapsBet.pointNumbers {
            if game.bets[.comePoint(n)] != nil { targets.append(.comeOdds(n)) }
            if game.bets[.dontComePoint(n)] != nil { targets.append(.dontComeOdds(n)) }
        }
        for b in targets {
            let room = game.limit(b) - (game.bets[b] ?? 0)
            let amount = min(chip, room, wallet.balance)
            guard amount > 0, (try? game.add(b, amount)) != nil else { continue }
            wallet.balance -= amount
            placedAt[b] = now()
            any = true
        }
        if any {
            shown = game.bets
            tick += 1
            audio?.schedule([(t: 0, strength: 0.7, kind: 4)], startingIn: 0)
        } else { flash("No room for odds") }
    }

    /// Right-click: take the bet on this spot down, if the rules allow it.
    func takeDown(_ s: CrapsTable.Spot) {
        guard phase == .betting else { return }
        var candidates: [CrapsBet] = []
        switch s {
        case .pass: candidates = [.passOdds, .pass]
        case .dontPass: candidates = [.dontPassOdds, .dontPass]
        case .number(let n): candidates = [.place(n), .comeOdds(n), .dontComeOdds(n), .dontComePoint(n)]
        default: if let b = bet(for: s) { candidates = [b] }
        }
        for b in candidates where game.bets[b] != nil {
            do {
                let back = try game.take(b)
                wallet.balance += back
                shown = game.bets
                tick += 1
                audio?.schedule([(t: 0, strength: 0.5, kind: 4)], startingIn: 0)
            } catch CrapsError.contract {
                flash("\(b) stays up until it is decided")
            } catch {}
            return
        }
    }

    func clearOffBets() {
        guard phase == .betting else { return }
        for b in game.bets.keys { if let back = try? game.take(b) { wallet.balance += back } }
        shown = game.bets
        tick += 1
    }

    func topUp() { wallet.balance += Wallet.starting }

    // MARK: the roll

    func roll() {
        guard phase == .betting else { return }
        guard !game.bets.isEmpty else { flash("Place a bet first"); return }
        let r = forced.isEmpty ? Roll.random(using: &rng) : forced.removeFirst()
        dice = DiceThrow.make(roll: r, from: CrapsTable.diceHome, using: &rng)
        phase = .rolling
        lastResult = nil
        lastWin = 0
        throwAt = now() + 0.55               // after the dissolve to the dice camera
        homeFrom = nil
        setCamera?("dice")
        if let d = dice {
            var ev: [(t: Float, strength: Float, kind: Int)] = [(0, 0.5, 9)]
            ev += d.wallHits.map { ($0, 0.9, 10) }
            ev += d.bounces.map { ($0, 0.6, 9) }
            audio?.schedule(ev, startingIn: 0.55)
        }
        tick += 1
        let restIn = 0.55 + Double(dice?.duration ?? 2)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(restIn + 1.1))
            self.resolve(r)
        }
    }

    private func resolve(_ r: Roll) {
        lastRoll = r
        let before = game.bets
        let pointBefore = game.point
        let res = game.roll(r)
        setCamera?("craps")
        phase = .paying
        let t = now() + 0.55
        var paid = 0, lost = 0
        var flightsOut: [Flight] = []
        var seed = 100
        var after = before, stakeSettled = 0       // place bets that win stay up, so only their winnings count
        for x in res {
            seed += 7
            let at = CrapsTable.chipSpot(x.bet)
            switch x.kind {
            case .lose:
                after[x.bet] = nil
                lost += x.stake
                stakeSettled += x.stake
                flightsOut.append(Flight(amount: x.stake, from: at, to: CrapsTable.house, start: t + 0.1, duration: 0.6, seed: seed))
            case .win:
                let stays = x.bet.isPlaceOrHard
                if !stays { stakeSettled += x.stake }
                let winnings = stays ? x.returned : x.returned - x.stake
                paid += x.returned
                let payAt = at + [0.045, 0]
                flightsOut.append(Flight(amount: winnings, from: payAt, to: payAt, start: t + 0.35, duration: 0.25, dropFrom: 0.05, seed: seed + 1, keep: true))
                flightsOut.append(Flight(amount: winnings, from: payAt, to: [payAt.x, 0.70], start: t + 1.35, duration: 0.6, seed: seed + 1))
                if !stays {
                    after[x.bet] = nil
                    flightsOut.append(Flight(amount: x.stake, from: at, to: [at.x, 0.70], start: t + 1.35, duration: 0.6, seed: seed))
                }
            case .push:
                if x.returned > 0 {
                    stakeSettled += x.stake
                    after[x.bet] = nil
                    paid += x.returned
                    flightsOut.append(Flight(amount: x.stake, from: at, to: [at.x, 0.70], start: t + 0.6, duration: 0.6, seed: seed))
                }
            case .moved(let to):
                after[x.bet] = nil
                flightsOut.append(Flight(amount: x.stake, from: at, to: CrapsTable.chipSpot(to), start: t + 0.2, duration: 0.55, seed: seed, keep: true))
            }
        }
        // the losing and moving stacks leave the layout when their flight starts
        shown = before
        flights = flightsOut
        let total = r.total
        var line = "\(r.a) · \(r.b)  ·  \(total)\(r.isHard && [4, 6, 8, 10].contains(total) ? " the hard way" : "")"
        if pointBefore == nil, let p = game.point { line += "  ·  Point is \(p)" }
        else if let p = pointBefore, total == p { line += "  ·  Winner, point made" }
        else if pointBefore != nil, total == 7 { line += "  ·  Seven out" }
        else if pointBefore == nil, total == 7 || total == 11 { line += "  ·  Winner" }
        else if pointBefore == nil, [2, 3, 12].contains(total) { line += "  ·  Craps" }
        if paid > 0 { line += "  ·  Paid \(paid.formatted())" } else if lost > 0 { line += "  ·  Lost \(lost.formatted())" }
        lastResult = line
        lastWin = paid
        if paid + lost > 0 { wallet.record("craps", staked: stakeSettled, returned: paid) }
        if game.point != pointBefore {
            puckMove = (CrapsTable.puckSpot(point: pointBefore), CrapsTable.puckSpot(point: game.point), t + 0.3)
        }
        audio?.schedule([(t: 0.1, strength: 0.6, kind: 4), (t: 0.4, strength: 0.7, kind: 4), (t: 1.4, strength: 0.6, kind: 4)], startingIn: 0.55)
        tick += 1
        _ = after
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.55 + 2.0))
            self.wallet.balance += paid
            self.shown = self.game.bets
            self.flights = []
            self.homeFrom = self.dicePositions()
            if let l = self.lastRoll { self.homeFaces = [l.a, l.b] }
            self.homeAt = self.now()
            self.dice = nil
            self.shownPoint = self.game.point
            self.puckMove = nil
            self.phase = .betting
            self.tick += 1
        }
    }

    // MARK: drawing

    func chips(at t: Double) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        func stack(_ amount: Int, at c: SIMD2<Float>, seed: Int, lift: Float = 0) {
            for (i, d) in Chips.stack(amount, max: 14).enumerated() {
                let h = (seed &* 31 &+ i &* 7919) & 0xFFFF
                let j = SIMD2<Float>(Float(h % 13 - 6), Float((h / 13) % 13 - 6)) * 0.00022
                out.append(GameModel.ChipDraw(position: CrapsTable.world(c.x + j.x, c.y + j.y, lift + Float(i) * Chips.height),
                                              angle: Float(h % 628) / 100, denomination: d))
            }
        }
        // stacks whose flight has begun have left their spot
        var leaving = Set<String>()
        for f in flights where t >= f.start && f.from != f.to { leaving.insert("\(f.from)") }
        for (b, amount) in shown.sorted(by: { $0.key.description < $1.key.description }) {
            let c = CrapsTable.chipSpot(b)
            if leaving.contains("\(c)") { continue }
            var lift: Float = 0
            if let p = placedAt[b] { let k = Float(min(1, max(0, (t - p) / 0.14))); lift = (1 - k * k) * 0.03 }
            stack(amount, at: c, seed: abs(b.description.hashValue % 997), lift: lift)
        }
        for f in flights where t >= f.start {
            let u = Float(min(1, (t - f.start) / f.duration))
            if u >= 1 && !f.keep { continue }
            let e = u * u * (3 - 2 * u)
            let p = simd_mix(f.from, f.to, SIMD2(repeating: e))
            var lift = sin(e * .pi) * (f.from == f.to ? 0 : 0.04)
            if f.dropFrom > 0 { lift += (1 - e) * f.dropFrom }
            // payouts wait until their collection flight takes over
            if f.from == f.to, flights.contains(where: { $0.from == f.from && $0.to != $0.from && t >= $0.start }) { continue }
            stack(f.amount, at: p, seed: f.seed, lift: lift)
        }
        return out
    }

    /// The ON / OFF puck: position (app space) and whether it shows ON.
    func puck(at t: Double) -> (position: SIMD3<Float>, on: Bool) {
        if let m = puckMove, t >= m.at {
            let u = Float(min(1, (t - m.at) / 0.6)), e = u * u * (3 - 2 * u)
            let p = simd_mix(m.from, m.to, SIMD2(repeating: e))
            let on = game.point != nil ? u > 0.5 : u < 0.5
            return (CrapsTable.world(p.x, p.y, sin(e * .pi) * 0.05), on)
        }
        let pt = puckMove != nil ? (shownPoint) : game.point
        return (CrapsTable.world(CrapsTable.puckSpot(point: pt).x, CrapsTable.puckSpot(point: pt).y), pt != nil)
    }

    private func dicePositions() -> [(p: SIMD3<Float>, q: simd_quatf)]? {
        guard let d = dice else { return nil }
        return (0..<2).map { d.pose($0, at: d.duration) }
    }

    /// The two dice: app-space transforms.
    func diceTransforms(at t: Double) -> [float4x4] {
        let toApp = float4x4(columns: ([0, 0, 1, 0], [0, 1, 0, 0], [-1, 0, 0, 0], [0, 0, 0, 1]))    // local (x, h, z) -> app (-z, h, x)
        func m(_ p: SIMD3<Float>, _ q: simd_quatf) -> float4x4 {
            .translation(CrapsTable.world(p.x, p.z, p.y)) * toApp * float4x4(q)
        }
        let home = CrapsTable.diceHome
        let restA = SIMD3<Float>(home.x - 0.012, DiceThrow.half, home.y - 0.016)
        let restB = SIMD3<Float>(home.x + 0.014, DiceThrow.half, home.y + 0.014)
        func lying(_ face: Int, _ yaw: Float) -> simd_quatf {
            let n = DiceThrow.normal(of: face)
            let up = n.y < -0.5 ? simd_quatf(angle: .pi, axis: [1, 0, 0]) : simd_quatf(from: n, to: [0, 1, 0])
            return simd_quatf(angle: yaw, axis: [0, 1, 0]) * up
        }
        let qa = lying(homeFaces[0], 0.3), qb = lying(homeFaces[1], -0.5)
        if let d = dice {
            let s = Float(t - throwAt)
            if s < 0 { return [m(restA, qa), m(restB, qb)] }
            return (0..<2).map { i in let pq = d.pose(i, at: s); return m(pq.p, pq.q) }
        }
        if let from = homeFrom {
            // the stick pushes them back to the player
            let u = Float(min(1, (t - homeAt - 0.3) / 1.0)), e = max(0, u * u * (3 - 2 * u))
            if u < 1 {
                return [m(simd_mix(from[0].p, restA, SIMD3(repeating: e)), simd_slerp(from[0].q, qa, e)),
                        m(simd_mix(from[1].p, restB, SIMD3(repeating: e)), simd_slerp(from[1].q, qb, e))]
            }
        }
        return [m(restA, qa), m(restB, qb)]
    }

    /// The highlighted region under the pointer.
    func highlight() -> CrapsTable.Rect? {
        guard phase == .betting, let h = hover else { return nil }
        return CrapsTable.rect(h)
    }

    static func dieMesh() -> MeshData {
        var m = MeshData()
        let a = DiceThrow.half, r: Float = 0.0018, n = 10
        let inner = a - r
        let faces: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
            ([1, 0, 0], [0, 0, -1], [0, 1, 0]), ([-1, 0, 0], [0, 0, 1], [0, 1, 0]),
            ([0, 1, 0], [1, 0, 0], [0, 0, -1]), ([0, -1, 0], [1, 0, 0], [0, 0, 1]),
            ([0, 0, 1], [1, 0, 0], [0, 1, 0]), ([0, 0, -1], [-1, 0, 0], [0, 1, 0]),
        ]
        for (nrm, u, v) in faces {
            let base = m.vertexCount
            for j in 0...n {
                for i in 0...n {
                    let s = Float(i) / Float(n) * 2 - 1, tt = Float(j) / Float(n) * 2 - 1
                    // denser near the edges so the rounding is smooth
                    let ss = s.sign == .minus ? -pow(abs(s), 0.6) : pow(abs(s), 0.6)
                    let ts = tt.sign == .minus ? -pow(abs(tt), 0.6) : pow(abs(tt), 0.6)
                    let p = nrm * a + u * ss * a + v * ts * a
                    let c = simd_clamp(p, SIMD3(repeating: -inner), SIMD3(repeating: inner))
                    let dn = simd_normalize(p - c)
                    m.add(c + dn * r, dn, SIMD2(Float(i) / Float(n), Float(j) / Float(n)))
                }
            }
            for j in 0..<UInt32(n) {
                for i in 0..<UInt32(n) {
                    let k = base + j * UInt32(n + 1) + i
                    m.i += [k, k + 1, k + UInt32(n + 1), k + 1, k + UInt32(n + 2), k + UInt32(n + 1)]
                }
            }
        }
        return m
    }
}

extension CrapsBet {
    var isPlaceOrHard: Bool {
        switch self {
        case .place, .hard: return true
        default: return false
        }
    }
}
