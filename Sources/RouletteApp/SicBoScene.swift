import Foundation
import simd
import Observation
import QuartzCore
import SicBoCore
import BlackjackCore

/// The Sic Bo table: a rectangular table with the layout in front of the player and a brass dice cage
/// (reference r6) behind it. Table-local frame as HalfTable: x across, z towards the player, felt at y = 0.
/// Must match tools/gen_card_felts.swift (sicbo print) and `rect_table` / `dice_cage_stand` in
/// tools/blender_scene.py.
enum SicBoLayout {
    struct Cell { var bet: SicBoBet; var x0, x1, z0, z1: Float
        var center: SIMD2<Float> { SIMD2((x0 + x1) / 2, (z0 + z1) / 2) }
        func contains(_ p: SIMD2<Float>) -> Bool { p.x >= x0 && p.x < x1 && p.y >= z0 && p.y < z1 }
    }
    static let rows: [Float] = [-0.02, 0.10, 0.20, 0.31, 0.42]
    static let cells: [Cell] = {
        var out: [Cell] = []
        let (a, b) = (rows[0], rows[1])
        out.append(Cell(bet: .small, x0: -0.95, x1: -0.60, z0: a, z1: b))
        for k in 0..<3 { out.append(Cell(bet: .double(k + 1), x0: -0.60 + Float(k) * 0.09, x1: -0.51 + Float(k) * 0.09, z0: a, z1: b)) }
        for k in 0..<3 { out.append(Cell(bet: .triple(k + 1), x0: -0.33 + Float(k) * 0.075, x1: -0.255 + Float(k) * 0.075, z0: a, z1: b)) }
        out.append(Cell(bet: .anyTriple, x0: -0.105, x1: 0.105, z0: a, z1: b))
        for k in 0..<3 { out.append(Cell(bet: .triple(k + 4), x0: 0.105 + Float(k) * 0.075, x1: 0.18 + Float(k) * 0.075, z0: a, z1: b)) }
        for k in 0..<3 { out.append(Cell(bet: .double(k + 4), x0: 0.33 + Float(k) * 0.09, x1: 0.42 + Float(k) * 0.09, z0: a, z1: b)) }
        out.append(Cell(bet: .big, x0: 0.60, x1: 0.95, z0: a, z1: b))
        let tw: Float = 1.90 / 14
        for t in 4...17 { let k = Float(t - 4); out.append(Cell(bet: .total(t), x0: -0.95 + k * tw, x1: -0.95 + (k + 1) * tw, z0: rows[1], z1: rows[2])) }
        let cw: Float = 1.90 / 15
        var k: Float = 0
        for p in 1...5 { for q in (p + 1)...6 { out.append(Cell(bet: .combination(p, q), x0: -0.95 + k * cw, x1: -0.95 + (k + 1) * cw, z0: rows[2], z1: rows[3])); k += 1 } }
        out.append(Cell(bet: .odd, x0: -0.95, x1: -0.71, z0: rows[3], z1: rows[4]))
        let sw: Float = 1.42 / 6
        for n in 1...6 { let j = Float(n - 1); out.append(Cell(bet: .single(n), x0: -0.71 + j * sw, x1: -0.71 + (j + 1) * sw, z0: rows[3], z1: rows[4])) }
        out.append(Cell(bet: .even, x0: 0.71, x1: 0.95, z0: rows[3], z1: rows[4]))
        return out
    }()
    static func cell(at p: SIMD2<Float>) -> Cell? { cells.first { $0.contains(p) } }
    static func cell(for b: SicBoBet) -> Cell? { cells.first { $0.bet == b } }

    // the cage: axis along x, centre above the felt behind the layout
    static let cageCenter = SIMD3<Float>(0, 0.27, -0.24)       // local x, h, z
    static let cageRadius: Float = 0.165, cageHalfLength: Float = 0.21
    static let dieScale: Float = 2.2                           // 42 mm dice
    static var dieHalf: Float { DiceThrow.half * dieScale }
}

@MainActor @Observable
final class SicBoModel: LiveCardTable {
    enum Phase: Equatable { case betting, cranking, paying }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let table: HalfTable
    let camera = "sicbo"
    let lamp: SceneSpec.BlackjackSpec.Lamp?

    private(set) var phase: Phase = .betting
    private(set) var bets: [SicBoBet: Int] = [:]
    private(set) var lastBets: [SicBoBet: Int] = [:]
    private(set) var dice: [Int] = [2, 4, 5]
    private(set) var history: [[Int]] = []
    private(set) var lastWin = 0
    private(set) var summary: String?
    private(set) var notice: String?
    var chipIndex = 1

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var changedAt: [SicBoBet: Double] = [:]
    @ObservationIgnored private var crankAt: Double = -100
    @ObservationIgnored private var settled: [TableChips.Settled] = []
    @ObservationIgnored private var settleAt: Double = -100
    @ObservationIgnored private var forced: [[Int]] = []
    @ObservationIgnored private var restYaw: [Float] = [0.3, -0.6, 1.1]
    @ObservationIgnored private var prevDice: [Int] = [2, 4, 5]
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    static let crankSeconds = 3.6

    init(wallet: Wallet) {
        self.wallet = wallet
        let s = try? Assets.spec()
        let o = s?.sicbo?.origin ?? [-5.0, 0, -7.2]
        table = HalfTable(origin: SIMD3(o[0], o[1], o[2]))
        lamp = s?.sicbo?.lamp
    }

    var chipValue: Int { Chips.values[chipIndex] }
    var totalBet: Int { bets.values.reduce(0, +) }
    var canLeave: Bool { phase == .betting && totalBet == 0 }
    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting: return summary ?? (totalBet == 0 ? "Place your bets on the layout" : UI.touch ? "Turn the cage when your bets are down" : "Space turns the cage")
        case .cranking: return "No more bets"
        case .paying: return summary ?? ""
        }
    }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if self.notice == s { self.notice = nil }
        }
    }

    func forceForReview(_ rolls: [[Int]]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        forced = rolls
    }

    func place(_ b: SicBoBet) {
        guard phase == .betting else { return }
        if phase == .betting, summary != nil { summary = nil }
        let v = chipValue
        guard wallet.balance >= v else { flash("Not enough credits"); return }
        guard (bets[b] ?? 0) + v <= SicBo.tableMax else { flash("Table maximum is \(SicBo.tableMax.formatted())"); return }
        wallet.balance -= v
        bets[b, default: 0] += v
        changedAt[b] = now()
        audio?.schedule([(t: 0, strength: 0.4, kind: 8)], startingIn: 0)
    }

    func takeDown(_ b: SicBoBet) {
        guard phase == .betting, let s = bets[b] else { return }
        wallet.balance += s
        bets[b] = nil
    }

    func clear() {
        guard phase == .betting else { return }
        wallet.balance += totalBet
        bets = [:]
    }

    func rebet() {
        guard phase == .betting, bets.isEmpty, !lastBets.isEmpty else { return }
        let need = lastBets.values.reduce(0, +)
        guard wallet.balance >= need else { flash("Not enough credits to repeat"); return }
        wallet.balance -= need
        bets = lastBets
        for b in bets.keys { changedAt[b] = now() }
    }

    func double() {
        guard phase == .betting, !bets.isEmpty else { return }
        let need = totalBet
        guard wallet.balance >= need else { flash("Not enough credits to double"); return }
        guard bets.values.allSatisfy({ $0 * 2 <= SicBo.tableMax }) else { flash("Table maximum is \(SicBo.tableMax.formatted())"); return }
        wallet.balance -= need
        for (b, s) in bets { bets[b] = s * 2; changedAt[b] = now() }
    }

    func topUp() { wallet.balance += Wallet.starting }

    func crank() {
        guard phase == .betting else { return }
        guard totalBet > 0 else { flash("Place a bet first"); return }
        summary = nil
        lastBets = bets
        prevDice = dice
        dice = forced.isEmpty ? SicBo.roll(using: &rng) : forced.removeFirst()
        restYaw = (0..<3).map { _ in Float.random(in: -0.6...0.6, using: &rng) }
        crankAt = now()
        phase = .cranking
        // the dice rattling on the bars, then settling
        var ev: [(t: Float, strength: Float, kind: Int)] = []
        var s: Float = 0.15
        while s < Float(Self.crankSeconds) - 0.2 { ev.append((s, Float.random(in: 0.15...0.45, using: &rng), 9)); s += Float.random(in: 0.07...0.16, using: &rng) }
        for k in 0..<3 { ev.append((Float(Self.crankSeconds) - 0.25 + Float(k) * 0.07, 0.5, 9)) }
        audio?.schedule(ev, startingIn: 0)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.crankSeconds + 0.2))
            self.resolve()
        }
    }

    private func resolve() {
        history.insert(dice, at: 0)
        if history.count > 18 { history.removeLast() }
        var out: [TableChips.Settled] = []
        var won = 0, staked = 0
        for (k, (b, s)) in bets.sorted(by: { $0.key.description < $1.key.description }).enumerated() {
            guard let c = SicBoLayout.cell(for: b) else { continue }
            let r = SicBo.returned(b, stake: s, dice: dice)
            out.append(TableChips.Settled(spot: c.center, stake: s, returned: r, seed: k * 17 + 3))
            won += r; staked += s
        }
        settled = out
        settleAt = now()
        lastWin = won
        if staked > 0 { wallet.record("sicbo", staked: staked, returned: won) }
        let total = dice.reduce(0, +)
        let triple = dice[0] == dice[1] && dice[1] == dice[2]
        summary = "\(dice.map(String.init).joined(separator: " · "))  =  \(total)" + (triple ? "  ·  triple" : (total <= 10 ? "  ·  small" : "  ·  big"))
            + (won == 0 ? "  ·  no win" : won > staked ? "  ·  you win \((won - staked).formatted())"
               : won == staked ? "  ·  your stake back" : "  ·  \(won.formatted()) back of \(staked.formatted())")
        bets = [:]
        phase = .paying
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            self.wallet.balance += won
            if won > 0 { self.audio?.schedule((0..<min(14, 3 + won / max(1, staked))).map { (Float($0) * 0.05, 0.4, 8) }, startingIn: 0) }
            try? await Task.sleep(for: .seconds(0.5))
            self.settled = []
            self.phase = .betting
        }
    }

    // MARK: LiveCardTable

    func cards(at t: Double) -> [BlackjackModel.CardDraw] { [] }

    func chips(at t: Double) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        for (k, (b, s)) in bets.sorted(by: { $0.key.description < $1.key.description }).enumerated() {
            guard let c = SicBoLayout.cell(for: b) else { continue }
            out += TableChips.stack(s, at: c.center, seed: k * 17 + 3, table: table,
                                    transform: TableChips.dropIn(s, changedAt: changedAt[b] ?? -10, t: t))
        }
        if !settled.isEmpty { out += TableChips.settle(settled, u: t - settleAt, table: table) }
        return out
    }

    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)? {
        guard phase == .betting, let c = SicBoLayout.cell(at: local) else { return nil }
        return (c.center, min(c.x1 - c.x0, c.z1 - c.z0) * 0.5)
    }

    func click(_ local: SIMD2<Float>, remove: Bool) {
        guard let c = SicBoLayout.cell(at: local) else { return }
        remove ? takeDown(c.bet) : place(c.bet)
    }

    // MARK: the cage and the dice

    /// Cage rotation about its axis (radians): two and a half turns of the crank, eased in and out.
    func cageAngle(at t: Double) -> Float {
        let u = Float((t - crankAt) / Self.crankSeconds)
        guard u > 0 else { return 0 }
        let e = u >= 1 ? 1 : u * u * u * (u * (u * 6 - 15) + 10)
        return e * 2.5 * 2 * .pi
    }

    /// Crank handle angle (geared 1:1 with the cage).
    func crankAngle(at t: Double) -> Float { cageAngle(at: t) }

    private func restPose(_ i: Int, values: [Int]) -> (p: SIMD3<Float>, q: simd_quatf) {
        let c = SicBoLayout.cageCenter, R = SicBoLayout.cageRadius, h = SicBoLayout.dieHalf
        let x = Float(i - 1) * 0.062 + [0.006, -0.004, 0.003][i]
        // resting on the bottom bars, sitting slightly up the curve the further from the centre line
        let p = SIMD3<Float>(x, c.y - R + h + 0.012, c.z + [0.012, -0.018, 0.02][i])
        let n = DiceThrow.normal(of: values[i])
        let q = simd_quatf(angle: restYaw[i], axis: [0, 1, 0]) * simd_quatf(from: n, to: [0, 1, 0])
        return (p, q)
    }

    /// The three dice: app-space transforms. Tumbling in the turning cage, then at rest on its floor.
    func diceTransforms(at t: Double) -> [float4x4] {
        let s = SicBoLayout.dieScale
        func m(_ p: SIMD3<Float>, _ q: simd_quatf) -> float4x4 {
            .translation(table.world(p)) * float4x4(q) * float4x4(diagonal: SIMD4(s, s, s, 1))
        }
        let u = (t - crankAt) / Self.crankSeconds
        if u <= 0 || u >= 1 {
            return (0..<3).map { let r = restPose($0, values: u <= 0 ? prevDice : dice); return m(r.p, r.q) }
        }
        let c = SicBoLayout.cageCenter, R = SicBoLayout.cageRadius - SicBoLayout.dieHalf * 1.2
        let ang = cageAngle(at: t)
        return (0..<3).map { i in
            let ph = Float(i) * 2.1 + 0.7
            let from = restPose(i, values: prevDice), to = restPose(i, values: dice)
            // carried up the side by the bars, then falling back across: a looping path in the y-z plane
            let fu = Float(u)
            let energy = sin(min(1, fu * 1.6) * .pi / 2) * (1 - smoothstepF(0.72, 0.95, fu))
            let a = -Float.pi / 2 + energy * (1.25 * sin(ang * 0.9 + ph) + 0.35 * sin(ang * 2.3 + ph * 1.7))
            let rr = R * (1 - 0.35 * energy * (0.5 + 0.5 * sin(ang * 1.7 + ph)))
            var p = SIMD3<Float>(Float(i - 1) * 0.062 + 0.05 * energy * sin(ang * 0.6 + ph * 2), c.y + sin(a) * rr, c.z + cos(a) * rr)
            let spin = simd_quatf(angle: ang * (1.3 + Float(i) * 0.4) + ph, axis: simd_normalize(SIMD3(sin(ph), 0.6, cos(ph * 1.3))))
            var q = spin * from.q
            // ease into the final rest pose over the last part of the turn
            let k = smoothstepF(0.80, 1.0, fu)
            p = simd_mix(p, to.p, SIMD3(repeating: k))
            q = simd_slerp(q, to.q, k)
            if k < 0.05 { p = simd_mix(from.p, p, SIMD3(repeating: smoothstepF(0, 0.08, fu))) }
            return m(p, q)
        }
    }

    // MARK: meshes (cage-local: axis along x, centre at the origin)

    static func cageMesh() -> MeshData {
        let R = SicBoLayout.cageRadius, L = SicBoLayout.cageHalfLength
        var m = MeshData()
        // the two cast end rings and three hoops
        for x in [-L, L] { m.append(LiveMesh.torus(major: R, minor: 0.010, axisX: x)) }
        for x in [-L * 0.5, 0, L * 0.5] { m.append(LiveMesh.torus(major: R, minor: 0.0035, axisX: x)) }
        // the bars
        for k in 0..<40 {
            let a = Float(k) / 40 * 2 * .pi
            let p = SIMD3<Float>(0, sin(a) * R, cos(a) * R)
            m.append(LiveMesh.tube(from: p - [L, 0, 0], to: p + [L, 0, 0], radius: 0.0022, seg: 8))
        }
        // spokes and hubs at each end
        for x in [-L - 0.004, L + 0.004] {
            for k in 0..<6 {
                let a = Float(k) / 6 * 2 * .pi
                m.append(LiveMesh.tube(from: [x, 0, 0], to: [x, sin(a) * R, cos(a) * R], radius: 0.005, seg: 10))
            }
            m.append(LiveMesh.tube(from: [x - 0.02, 0, 0], to: [x + 0.02, 0, 0], radius: 0.022, seg: 24))
        }
        m.append(LiveMesh.tube(from: [-L - 0.09, 0, 0], to: [L + 0.09, 0, 0], radius: 0.011, seg: 16))
        return m
    }

    /// The crank: an arm from the axle with a turned wooden handle (mesh relative to the axle end).
    static func crankMesh() -> MeshData {
        var m = MeshData()
        m.append(LiveMesh.tube(from: [0, 0, 0], to: [0, 0.11, 0], radius: 0.008, seg: 12))
        m.append(LiveMesh.tube(from: [0, 0.11, 0], to: [0.07, 0.11, 0], radius: 0.013, seg: 16))
        return m
    }
}

func smoothstepF(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// Small mesh builders for live props.
enum LiveMesh {
    static func tube(from a: SIMD3<Float>, to b: SIMD3<Float>, radius r: Float, seg: Int) -> MeshData {
        var m = MeshData()
        let d = simd_normalize(b - a)
        let ref: SIMD3<Float> = abs(d.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]
        let u = simd_normalize(simd_cross(d, ref)), v = simd_cross(d, u)
        for k in 0...seg {
            let t = Float(k) / Float(seg) * 2 * .pi
            let n = u * cos(t) + v * sin(t)
            m.add(a + n * r, n, SIMD2(Float(k) / Float(seg), 0))
            m.add(b + n * r, n, SIMD2(Float(k) / Float(seg), 1))
        }
        for k in 0..<UInt32(seg) {
            let i = k * 2
            m.i += [i, i + 2, i + 1, i + 1, i + 2, i + 3]
        }
        // end caps
        for (p, n) in [(a, -d), (b, d)] {
            let c = m.vertexCount
            m.add(p, n, SIMD2(0.5, 0.5))
            for k in 0...seg {
                let t = Float(k) / Float(seg) * 2 * .pi
                m.add(p + (u * cos(t) + v * sin(t)) * r, n, SIMD2(0.5, 0.5))
            }
            for k in 0..<UInt32(seg) { m.i += n == d ? [c, c + 1 + k, c + 2 + k] : [c, c + 2 + k, c + 1 + k] }
        }
        return m
    }

    /// A ring round the x axis at x = axisX.
    static func torus(major R: Float, minor r: Float, axisX x: Float, seg: Int = 96, sides: Int = 12) -> MeshData {
        var m = MeshData()
        for i in 0...seg {
            let a = Float(i) / Float(seg) * 2 * .pi
            let c = SIMD3<Float>(x, sin(a) * R, cos(a) * R)
            let out = SIMD3<Float>(0, sin(a), cos(a))
            for j in 0...sides {
                let b = Float(j) / Float(sides) * 2 * .pi
                let n = out * cos(b) + SIMD3<Float>(1, 0, 0) * sin(b)
                m.add(c + n * r, n, SIMD2(Float(i) / Float(seg), Float(j) / Float(sides)))
            }
        }
        let W = UInt32(sides + 1)
        for i in 0..<UInt32(seg) {
            for j in 0..<UInt32(sides) {
                let k = i * W + j
                m.i += [k, k + W, k + 1, k + 1, k + W, k + W + 1]
            }
        }
        return m
    }
}
