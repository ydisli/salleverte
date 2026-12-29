import Foundation
import simd
import Observation
import QuartzCore
import SlotCore

/// A mechanical reel machine (the cabinet is in the plate, tools/cabinets.py).
/// Machine-local frame: u across (the player's right), v up from the reel window's centre, w towards
/// the player. The machines face -x in app space.
struct ReelMachine: Sendable {
    let id: String
    let reels: Int
    let window: SIMD3<Float>
    let halfSize: SIMD2<Float>
    let radius: Float
    let width: Float
    let spacing: Float
    let inset: Float
    let stops: Int
    /// Lever boss offset (u, v, w) and arm length.
    let pivotUVW: SIMD3<Float>
    let leverLength: Float
    var camera: String { id }

    init(id: String, stops: Int) {
        let c = Machines.cabinet(id), info = Machines.info(id)
        self.id = id; self.stops = stops
        reels = c.reels ?? 3
        window = Machines.window(id)
        halfSize = SIMD2(c.halfSize[0], c.halfSize[1])
        radius = info.reelRadius ?? c.reelRadius ?? 0.12
        width = c.reelWidth ?? 0.1; spacing = c.reelSpacing ?? 0.12; inset = c.reelInset ?? 0.02
        let p = c.pivot ?? [0.38, 0, -0.15]
        pivotUVW = SIMD3(p[0], p[1], p[2])
        leverLength = c.leverLength ?? 0.36
    }

    func world(_ u: Float, _ v: Float, _ w: Float) -> SIMD3<Float> { window + SIMD3(-w, v, u) }
    func reelU(_ i: Int) -> Float { (Float(i) - Float(reels - 1) / 2) * spacing }
    func reelCenter(_ i: Int) -> SIMD3<Float> { world(reelU(i), 0, -(inset + radius)) }
    var pivot: SIMD3<Float> { world(pivotUVW.x, pivotUVW.y, pivotUVW.z) }
    static let leverRest: Float = -0.10
    var knobRest: SIMD3<Float> { pivot + Self.leverDirection(Self.leverRest) * leverLength }

    /// Unit vector of the lever arm for a tilt angle (0 = upright, positive = pulled towards the player).
    static func leverDirection(_ a: Float) -> SIMD3<Float> { SIMD3(-sin(a), cos(a), 0) }

    /// Angle, measured downward from the front, at which stop s is centred on the drum.
    func stopAngle(_ s: Int) -> Float { (Float(s) + 0.5) / Float(stops) * 2 * .pi }

    /// Reel drum: open cylinder round local z (the machine's u axis). uv.y = angle / 2pi, measured downward
    /// from the front, so the strip image (stop 0 at the top) reads top to bottom as the drum turns.
    func reelMesh() -> MeshData {
        var m = MeshData()
        let seg = 176
        for k in 0...seg {
            let psi = Float(k) / Float(seg) * 2 * .pi
            let n = SIMD3<Float>(-cos(psi), -sin(psi), 0)
            for s in 0...1 {
                m.add(SIMD3(n.x * radius, n.y * radius, (Float(s) - 0.5) * width), n, SIMD2(Float(s), Float(k) / Float(seg)))
            }
        }
        for k in 0..<UInt32(seg) {
            let a = k * 2
            m.i += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
        }
        return m
    }

    /// Lever arm along +y from the pivot: a chrome rod with a collar at the boss.
    func rodMesh() -> MeshData {
        var m = MeshData()
        func tube(_ r: Float, _ y0: Float, _ y1: Float) {
            let seg = 24
            let base = m.vertexCount
            for k in 0...seg {
                let a = Float(k) / Float(seg) * 2 * .pi
                let n = SIMD3<Float>(cos(a), 0, sin(a))
                m.add(SIMD3(n.x * r, y0, n.z * r), n, SIMD2(Float(k) / Float(seg), 0))
                m.add(SIMD3(n.x * r, y1, n.z * r), n, SIMD2(Float(k) / Float(seg), 1))
            }
            for k in 0..<UInt32(seg) {
                let a = base + k * 2
                m.i += [a, a + 1, a + 2, a + 1, a + 3, a + 2]
            }
        }
        tube(0.011, 0, leverLength)
        tube(0.022, -0.02, 0.03)
        return m
    }

    func knobMesh() -> MeshData {
        var m = MeshBuilder.sphere(radius: 0.036, seg: 32, rings: 20)
        for k in stride(from: 1, to: m.v.count, by: 8) { m.v[k] += leverLength }
        return m
    }
}

/// The rules a reel machine plays: the draw, and what a line pays.
struct ReelRules: Sendable {
    let title: String
    let detail: String
    let maxCoins: Int
    var denominations: [Int] = [1, 5, 25, 100, 500]
    let stops: Int
    let spin: @Sendable (inout SystemRandomNumberGenerator) -> [Int]
    /// Coins won (multiples of the coin value) for the stops and coins played, and the win's name.
    let evaluate: @Sendable ([Int], Int) -> (coins: Int, name: String)?
    /// Drum poker: the first pull deals, the player holds, the second pull settles.
    var twoPulls = false

    static func make(_ id: String) -> ReelRules {
        if id == "drumpoker" {
            return ReelRules(
                title: "Five Card Drum",
                detail: "Five drums of cards, two pulls. Hold what you like after the first. Returns \(percent(DrumPoker.returnToPlayer(coins: 1))) with best play",
                maxCoins: DrumPoker.maxCoins, stops: DrumPoker.stopsPerDrum,
                spin: { DrumPoker.firstSpin(using: &$0) },
                evaluate: { s, c in DrumPoker.evaluate(stops: s, coins: c).map { ($0.coins, $0.name) } }, twoPulls: true)
        }
        let g = ReelGame.all.first { $0.id == id }!
        let one = g.returnToPlayer(coins: 1), full = g.returnToPlayer(coins: g.maxCoins)
        return ReelRules(
            title: g.title,
            detail: "\(g.strips[0].count) stops a reel. Returns \(percent(one))" + (full - one > 0.0005 ? ", or \(percent(full)) with \(g.maxCoins) coins" : ""),
            maxCoins: g.maxCoins, stops: g.strips[0].count, spin: { g.spin(using: &$0) }, evaluate: g.evaluate)
    }
    static func percent(_ x: Double) -> String { String(format: "%.1f %%", x * 100) }
}

/// A mechanical reel machine: lever, spin plan, settling, payout. Outcomes come from SlotCore
/// (one uniform stop per reel, decided before the reels move); the motion only shows them.
@MainActor @Observable
final class SlotModel: CabinetGame {
    /// `holding`: drum poker between its two pulls.
    enum Phase: Equatable { case idle, spinning, holding, paying }

    let wallet: Wallet
    let machine: ReelMachine
    let rules: ReelRules
    @ObservationIgnored var audio: WheelAudio?
    var denominations: [Int] { rules.denominations }
    var maxCoins: Int { rules.maxCoins }
    static let leverRest = ReelMachine.leverRest
    static let leverPulled: Float = 0.95

    var denominationIndex = 1
    private(set) var coins = 1
    private(set) var held: [Bool]
    private(set) var phase: Phase = .idle
    private(set) var lastWin = 0
    private(set) var lastPayName: String?
    private(set) var resultLine: String?
    private(set) var notice: String?
    /// Bumped when timed animations finish, so SwiftUI refreshes buttons that depend on the clock.
    private(set) var tick = 0

    var denomination: Int { denominations[denominationIndex] }
    var bet: Int { coins * denomination }
    var canLeave: Bool { phase == .idle }

    // reel state: resting angle (drum rotation, continuous) and the current spin's plan
    @ObservationIgnored private var rest: [Float]
    @ObservationIgnored private(set) var shownStops: [Int]
    @ObservationIgnored private var travel: [Float]
    @ObservationIgnored private var stopAt: [Double]
    @ObservationIgnored private var secondPull = false
    @ObservationIgnored private(set) var pullAt: Double = -100
    @ObservationIgnored private var spinStart: Double = -100
    @ObservationIgnored private var payStart: Double = -100
    @ObservationIgnored private var forced: [Int]?
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    var machineID: String { machine.id }
    private var reels: Int { machine.reels }

    init(wallet: Wallet, id: String) {
        self.wallet = wallet
        let r = ReelRules.make(id), m = ReelMachine(id: id, stops: r.stops)
        rules = r; machine = m
        var g = SystemRandomNumberGenerator()
        let s = r.spin(&g)
        shownStops = s
        rest = s.map { -m.stopAngle($0) }
        travel = Array(repeating: 0, count: m.reels)
        stopAt = Array(repeating: 0, count: m.reels)
        held = Array(repeating: false, count: m.reels)
    }

    /// Review runs only (ROULETTE_DEMO, throwaway wallet): the next spin lands on these stops.
    func forceForReview(_ stops: [Int]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil, stops.count == reels else { return }
        forced = stops.map { (($0 % machine.stops) + machine.stops) % machine.stops }
    }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .idle: return resultLine ?? "Pull the lever"
        case .spinning: return "Good luck"
        case .holding: return "Hold the cards you want, then pull again"
        case .paying: return resultLine ?? ""
        }
    }

    /// The machine's own keys: bet one, bet max, spin; or one HOLD key under each drum.
    func pressKey(_ i: Int) {
        if rules.twoPulls { toggleHold(i); return }
        [betOne, maxBet, pull][min(i, 2)]()
    }

    func toggleHold(_ i: Int) {
        guard phase == .holding, held.indices.contains(i) else { return }
        held[i].toggle()
        audio?.schedule([(t: 0, strength: 0.4, kind: 8)], startingIn: 0)
    }

    func showHint() {
        guard phase == .holding else { return }
        held = DrumPoker.bestHold(stops: shownStops, coins: coins).held
    }

    func betOne() {
        guard phase == .idle else { return }
        coins = coins % maxCoins + 1
        audio?.schedule([(t: 0, strength: 0.5, kind: 8)], startingIn: 0)
    }

    func selectDenomination(_ i: Int) {
        guard phase == .idle, denominations.indices.contains(i) else { return }
        denominationIndex = i
    }

    func maxBet() {
        guard phase == .idle else { return }
        coins = maxCoins
        pull()
    }

    func topUp() { wallet.balance += Wallet.starting }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if notice == s { notice = nil }
        }
    }

    /// Pull the lever: the stake goes in, the outcome is drawn, the reels are planned to land on it.
    func pull() {
        guard phase == .idle || phase == .holding else { return }
        secondPull = phase == .holding
        let target: [Int]
        if secondPull {
            target = DrumPoker.respin(stops: shownStops, held: held, using: &rng)
        } else {
            guard wallet.balance >= bet else { flash(wallet.balance == 0 ? "Out of credits" : "Not enough credits for this bet"); return }
            wallet.balance -= bet
            wallet.record(machineID, staked: bet, returned: 0)
            target = forced ?? rules.spin(&rng)
            forced = nil
            held = Array(repeating: false, count: reels)
        }
        let t = now()
        pullAt = t
        spinStart = t + 0.30
        let gap = reels == 3 ? 0.45 : 0.28
        for i in 0..<reels {
            guard !held[i] else { travel[i] = 0; stopAt[i] = spinStart; continue }
            stopAt[i] = spinStart + 1.25 + gap * Double(i) + Double.random(in: 0...0.12)
            let T = Float(stopAt[i] - spinStart)
            let goal = -machine.stopAngle(target[i])
            var d = (goal - rest[i]).truncatingRemainder(dividingBy: 2 * .pi)
            if d < 0 { d += 2 * .pi }
            let nominal: Float = 2 * .pi * 1.55      // about 1.5 turns a second
            while d < nominal * (T - 0.09) { d += 2 * .pi }
            travel[i] = d
        }
        shownStops = target
        phase = .spinning
        lastWin = 0
        lastPayName = nil
        resultLine = nil
        // sound: ratchet of the lever, the clunk of release, the reels' whirr, a clunk as each one stops
        var ev: [(t: Float, strength: Float, kind: Int)] = (0..<6).map { (Float($0) * 0.035, 0.45, 7) }
        ev.append((0.30, 0.9, 6))
        for i in 0..<reels where !held[i] {
            var s = 0.32
            while s < stopAt[i] - t - 0.05 { ev.append((Float(s), 0.10, 7)); s += 0.045 + 0.01 * Double(i) }
            ev.append((Float(stopAt[i] - t), 1.0, 6))
        }
        audio?.schedule(ev, startingIn: 0)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds((stopAt.max() ?? 0) - now() + 0.35))
            settle()
        }
    }

    private func settle() {
        for i in 0..<reels {
            rest[i] = (rest[i] + travel[i]).truncatingRemainder(dividingBy: 2 * .pi)
            travel[i] = 0
        }
        spinStart = -100
        tick += 1
        if rules.twoPulls && !secondPull { phase = .holding; return }
        held = Array(repeating: false, count: reels)
        guard let pay = rules.evaluate(shownStops, coins) else {
            resultLine = "No win. Pull again"
            phase = .idle
            return
        }
        let won = pay.coins * denomination
        lastPayName = pay.name
        lastWin = won
        resultLine = "\(pay.name): \(pay.coins.formatted()) coin\(pay.coins == 1 ? "" : "s"), \(won.formatted()) credits"
        phase = .paying
        payStart = now()
        // coins rattle into the tray, a few per second of payout
        let n = min(40, max(3, won / max(1, denomination) / 2))
        let dur = min(2.4, 0.5 + Double(n) * 0.06)
        audio?.schedule((0..<n).map { (Float(Double($0) / Double(n) * dur), 0.7, 8) }, startingIn: 0.05)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(dur + 0.4))
            wallet.balance += won
            wallet.add(machineID, returned: won)
            phase = .idle
            tick += 1
        }
    }

    // MARK: animation

    /// Drum rotation and angular speed of reel i.
    func reel(_ i: Int, at t: Double) -> (angle: Float, speed: Float) {
        let r = rest[i]
        guard spinStart > -50, !(secondPull && travel[i] == 0) else {
            // a wind-back nudge while the lever is pulled
            return (r, 0)
        }
        let dt = Float(t - spinStart)
        if dt < 0 {
            let k = Float(t - pullAt) / 0.30
            return (r - 0.05 * sin(min(max(k, 0), 1) * .pi), 0)
        }
        let T = Float(stopAt[i] - spinStart)
        let D = travel[i]
        if dt >= T {
            // the brake catches the drum: a short damped bounce about the stop
            let e = dt - T
            return (r + D + 0.055 * sin(e * 2 * .pi / 0.11) * exp(-e / 0.05), 0)
        }
        let a: Float = 0.18
        let w = D / (T - a / 2)
        if dt < a { return (r + w * dt * dt / (2 * a), w * dt / a) }
        return (r + w * a / 2 + w * (dt - a), w)
    }

    /// Lever tilt: pulled down over 0.2 s, held, then it springs back with a wobble.
    func leverAngle(at t: Double) -> Float {
        let rest = Self.leverRest, pulled = Self.leverPulled
        let k = Float(t - pullAt)
        if k < 0 || k > 1.2 { return rest }
        if k < 0.20 { let s = k / 0.20; return rest + (pulled - rest) * s * s * (3 - 2 * s) }
        if k < 0.27 { return pulled }
        let e = k - 0.27
        return rest + (pulled - rest) * exp(-e / 0.07) * cos(e * 2 * .pi / 0.42)
    }

    /// 0...1: the reel lamps flicker while a win is paid.
    func winGlow(at t: Double) -> Float {
        guard phase == .paying || (t - payStart) < 2.0, lastWin > 0 else { return 0 }
        let e = Float(t - payStart)
        guard e >= 0 else { return 0 }
        return (0.55 + 0.45 * cos(e * 2 * .pi * 1.6)) * min(1, e * 6)
    }
}
