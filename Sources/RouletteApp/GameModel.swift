import Foundation
import simd
import Observation
import QuartzCore
import RouletteCore

/// Owns the round. The rules engine draws the number first, the planner finds physics that lands
/// there, and playback presents it. Bets are virtual credits only. The renderer reads ball, rotor,
/// chips and marker positions from here every frame.
@MainActor @Observable
final class GameModel {
    typealias Bet = EuropeanRoulette.Bet
    enum Phase: Equatable { case betting, planning, launching, spinning, settled(Int), paying(Int) }

    private(set) var phase: Phase = .betting
    private(set) var history: [Int] = []
    var cameraName = "betting" { didSet { if cameraName != oldValue { ambience.set(camera: cameraName) } } }
    @ObservationIgnored let audio = WheelAudio()
    /// The salon's own sound, which follows the camera from room to room.
    @ObservationIgnored let ambience = RoomAmbience()

    // MARK: wallet and bets
    static let startingCredits = Wallet.starting
    let wallet: Wallet
    private(set) var credits: Int {
        get { wallet.balance }
        set { wallet.balance = newValue }
    }
    private(set) var board = BetBoard()
    private(set) var lastRound: [(bet: Bet, amount: Int)] = []
    var chipIndex = 2
    private(set) var hover: BettingLayout.Spot?
    /// The call bet the pointer is on, on the racetrack.
    private(set) var hoverCall: CallBet?
    /// How many chips each press of the pointer put down, so undo takes a whole call bet back.
    @ObservationIgnored private var pressSizes: [Int] = []
    private(set) var lastReturn = 0
    /// La Partage refunds in the last result (even-money bets when zero came up).
    private(set) var halfBack = 0
    private(set) var lastStake = 0
    private(set) var notice: String?

    var canBet: Bool { phase == .betting }
    var canTopUp: Bool { phase == .betting && board.isEmpty && credits < Chips.values[0] * 5 }

    var statusLine: String {
        switch phase {
        case .betting:
            if let n = notice { return n }
            if let c = hoverCall { return "\(c.title), \(c.chips) chips" }
            return board.isEmpty ? "Place your bets" : "Bets \(board.total.formatted())\(UI.key("   ·   Space to spin"))"
        case .planning, .launching: return "No more bets"
        case .spinning: return "Ball in motion"
        case .settled(let n): return "\(n)  \(EuropeanRoulette.colour(of: n).rawValue)"
        case .paying(let n):
            let head = "\(n)  \(EuropeanRoulette.colour(of: n).rawValue)"
            if lastStake == 0 { return head }
            if halfBack > 0 && halfBack == lastReturn { return "\(head)   ·   La Partage: half your even-money bets back, \(halfBack.formatted())" }
            // what the player is up, not the chips pushed back: a winning bet among losing ones can leave them down
            if lastReturn == 0 { return head }
            if lastReturn > lastStake { return "\(head)   ·   You win \((lastReturn - lastStake).formatted())" }
            if lastReturn == lastStake { return "\(head)   ·   Your stake back" }
            return "\(head)   ·   \(lastReturn.formatted()) back of \(lastStake.formatted())"
        }
    }

    // MARK: wheel
    let rotorOmega = 2.2
    private let rotorAngle0 = 0.4
    private let t0 = CACurrentMediaTime()
    private var rng = SystemRandomNumberGenerator()
    private var result: BallSimulation.Result?
    private var spinStart: Double = 0
    private var launchFrom: SIMD3<Float> = .zero
    private var launchStart: Double = 0
    private var restLocal = SIMD3<Float>(0.22, Float(WheelSpec.pocketFloorY + WheelSpec.ballRadius), 0.0)
    private var cameraBeforeSpin = "betting"

    func now() -> Double { CACurrentMediaTime() - t0 }
    func rotorAngle(at t: Double) -> Double { rotorAngle0 + rotorOmega * t }

    init(wallet: Wallet) {
        self.wallet = wallet
        let a = WheelSpec.pocketAngle * 0.5
        restLocal = SIMD3(Float(0.219 * cos(a)), Float(WheelSpec.pocketFloorY + WheelSpec.ballRadius), Float(0.219 * sin(a)))
    }

    // MARK: betting

    func setHover(at p: BettingLayout.Point?) {
        let s = p.flatMap { BettingLayout.spot(at: $0) }, c = p.flatMap { Racetrack.call(at: $0) }
        if s != hover { hover = s }
        if c != hoverCall { hoverCall = c }
    }

    /// A French call bet: its chips go to their places on the layout, all or none.
    func place(_ call: CallBet) {
        guard canBet else { return }
        let chip = Chips.values[chipIndex]
        guard credits >= call.chips * chip else { flash("\(call.title) takes \(call.chips) chips"); return }
        guard call.placements.allSatisfy({ (board.stakes[$0.bet] ?? 0) + $0.chips * chip <= BetBoard.maxPerSpot }) else {
            flash("Table limit \(BetBoard.maxPerSpot.formatted()) per spot"); return
        }
        var k = 0
        for p in call.placements { for _ in 0..<p.chips {
            board.place(p.bet, amount: chip)
            placedAt[p.bet] = now() + Double(k) * 0.05
            k += 1
        } }
        credits -= call.chips * chip
        pressSizes.append(k)
        marker = nil
        notice = nil
        audio.schedule((0..<k).map { (t: Float($0) * 0.05, strength: 0.55, kind: 4) }, startingIn: 0.14)
    }

    func place(at p: BettingLayout.Point) {
        if let call = Racetrack.call(at: p) { place(call); return }
        guard let spot = BettingLayout.spot(at: p) else { return }
        place(spot.bet)
    }

    func place(_ bet: Bet) {
        guard canBet else { return }
        let amount = Chips.values[chipIndex]
        guard credits >= amount else { flash("Not enough credits"); return }
        guard board.place(bet, amount: amount) else { flash("Table limit \(BetBoard.maxPerSpot.formatted()) per spot"); return }
        credits -= amount
        pressSizes.append(1)
        placedAt[bet] = now()
        marker = nil
        notice = nil
        audio.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.03, strength: 0.3, kind: 4)], startingIn: 0.14)
    }

    func remove(at p: BettingLayout.Point) {
        guard canBet, let spot = BettingLayout.spot(at: p), let a = board.removeLast(on: spot.bet) else { return }
        credits += a
        pressSizes = Array(repeating: 1, count: board.placements.count)
        audio.schedule([(t: 0, strength: 0.4, kind: 4)], startingIn: 0)
    }

    func undo() {
        guard canBet else { return }
        for _ in 0..<(pressSizes.popLast() ?? 1) { if let last = board.undo() { credits += last.amount } }
    }

    func clearBets() {
        guard canBet else { return }
        credits += board.total
        board.clear()
        pressSizes = []
    }

    func rebet() {
        guard canBet, board.isEmpty, !lastRound.isEmpty else { return }
        let total = lastRound.reduce(0) { $0 + $1.amount }
        guard credits >= total else { flash("Not enough credits to repeat"); return }
        let t = now()
        for (i, p) in lastRound.enumerated() {
            board.place(p.bet, amount: p.amount)
            placedAt[p.bet] = t + Double(i) * 0.04
        }
        credits -= total
        pressSizes = [lastRound.count]
        marker = nil
    }

    func topUp() {
        guard canTopUp else { return }
        credits += Self.startingCredits
        flash("\(Self.startingCredits.formatted()) virtual credits added")
    }

    private func flash(_ s: String) {
        notice = s
        let id = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if self.notice == id { self.notice = nil }
        }
    }

    // MARK: the round

    func spin() {
        guard phase == .betting else { return }
        notice = nil
        hover = nil
        hoverCall = nil
        if !board.isEmpty { lastRound = board.placements }
        lastStake = board.total
        cameraBeforeSpin = cameraName
        if cameraName == "betting" { cameraName = "wheel" }

        let number = EuropeanRoulette.drawNumber(using: &rng)          // authoritative outcome
        phase = .planning
        let start = now() + 0.9                                          // time for the camera move
        let rotorAt = rotorAngle(at: start)
        let launchAngle = -2.2
        let seed = UInt64.random(in: 0...UInt64.max, using: &rng)
        let omega = rotorOmega
        launchFrom = ballPosition(at: now())
        launchStart = now()
        let planStart = now()
        Task.detached(priority: .utility) {
            let r = RouletteSpinPlanner.plan(target: number, rotorAngle0: rotorAt, rotorOmega: omega,
                                             launchAngle: launchAngle, seed: seed)
            await MainActor.run {
                if PerfLog.shared != nil { print(String(format: "PLAN %.3f s, number %d", self.now() - planStart, r.number)); fflush(stdout) }
                self.result = r
                self.spinStart = max(start, self.now() + 0.05)
                self.phase = .launching
                self.audio.schedule(r.impacts, startingIn: self.spinStart - self.now())
                self.finishOnTime(r)
            }
        }
    }

    /// The ball moves on whenever a frame is drawn. If none are (the window hidden, or the Mac too busy to draw),
    /// the round still ends on time, so it is never left half-spun with the wheel's sound running on.
    private func finishOnTime(_ r: BallSimulation.Result) {
        let end = spinStart + Double(r.frames.count) / BallSimulation.sampleRate + 0.25
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, end - self.now())))
            if self.result?.settleTime == r.settleTime, self.result?.frames.count == r.frames.count {
                _ = self.ballPosition(at: self.now())
            }
        }
    }

    private func ballSettled(_ n: Int) {
        history.insert(n, at: 0)
        if history.count > 14 { history.removeLast() }
        phase = .settled(n)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            self.beginPayout(n)
        }
    }

    private func beginPayout(_ n: Int) {
        if cameraName == "wheel" && cameraBeforeSpin == "betting" { cameraName = "betting" }
        let returns = board.settle(result: n, laPartage: true)
        var winners: [Bet: (stake: Int, returned: Int)] = [:]
        var losers: [Bet: Int] = [:]
        halfBack = 0
        for (bet, stake) in board.stakes {
            // La Partage: half of an even-money stake comes back on zero (the chips are raked, the half credited)
            if let r = returns[bet], r < stake { losers[bet] = stake; halfBack += r }
            else if let r = returns[bet] { winners[bet] = (stake, r) } else { losers[bet] = stake }
        }
        lastReturn = returns.values.reduce(0, +)
        if lastStake > 0 { wallet.record("roulette", staked: lastStake, returned: lastReturn) }
        let start = now() + 0.6                      // after the camera dissolve
        resolution = Resolution(start: start, winners: winners, losers: losers)
        payoutStartedAt = start
        marker = (n, start)
        board.clear()
        pressSizes = []
        phase = .paying(n)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.6 + Resolution.duration))
            self.credits += self.lastReturn
            self.resolution = nil
            self.phase = .betting
            self.spinAgain()
        }
    }

    /// ROULETTE_SPINS=n (reviews only): after the first spin, n more, one after another, then the app quits.
    @ObservationIgnored private var spinsLeft = Int(ProcessInfo.processInfo.environment["ROULETTE_SPINS"] ?? "")
    private func spinAgain() {
        guard let left = spinsLeft else { return }
        if left <= 0 {
            PerfLog.shared?.summary()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
            return
        }
        spinsLeft = left - 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.spin() }
    }

    // MARK: what the renderer draws

    struct ChipDraw { var position: SIMD3<Float>; var angle: Float; var denomination: Int }
    struct Resolution {
        static let duration = 3.4
        var start: Double
        var winners: [Bet: (stake: Int, returned: Int)]
        var losers: [Bet: Int]
    }
    @ObservationIgnored private var placedAt: [Bet: Double] = [:]
    @ObservationIgnored private var resolution: Resolution?
    @ObservationIgnored private(set) var payoutStartedAt: Double?
    @ObservationIgnored private(set) var marker: (number: Int, at: Double)?

    /// Every chip on the table at time t, with its animation applied.
    func chips(at t: Double) -> [ChipDraw] {
        var out: [ChipDraw] = []
        func stack(_ bet: Bet, _ amount: Int, base: SIMD3<Float>, seed: Int, dropFrom: Double? = nil, stagger: Double = 0.07,
                   transform: (Int, SIMD3<Float>) -> SIMD3<Float>?) {
            let chips = Chips.stack(amount)
            for (i, d) in chips.enumerated() {
                let h = (seed &* 31 &+ i &* 7919) & 0xFFFF
                let jitter = SIMD3<Float>(Float(h % 13 - 6), 0, Float((h / 13) % 13 - 6)) * 0.00022
                var p = base + jitter + SIMD3(0, Float(i) * Chips.height, 0)
                if let t0 = dropFrom {                                   // chips arriving one by one
                    let k = (t - t0 - Double(i) * stagger) / 0.14
                    if k < 0 { continue }
                    let e = Float(min(1, k))
                    p.y += (1 - e * e) * 0.035
                }
                guard let q = transform(i, p) else { continue }
                out.append(ChipDraw(position: q, angle: Float(h % 628) / 100, denomination: d))
            }
        }
        func seed(_ b: Bet) -> Int { abs(b.hashValue % 100_000) }

        // chips on the board (newest chip drops in)
        for (bet, amount) in board.stakes {
            guard let a = BettingLayout.anchor(for: bet) else { continue }
            let base = Table.world(a)
            let placed = placedAt[bet] ?? 0
            let top = Chips.stack(amount).count - 1
            stack(bet, amount, base: base, seed: seed(bet)) { i, p in
                var q = p
                if i == top {
                    let k = Float(min(1, max(0, (t - placed) / 0.14)))
                    q.y += (1 - k * k) * 0.03
                }
                return q
            }
        }
        // resolution: losers raked towards the wheel, winners paid then pushed to the player
        if let r = resolution {
            let u = t - r.start
            for (j, (bet, stake)) in r.losers.sorted(by: { seed($0.key) < seed($1.key) }).enumerated() {
                guard let a = BettingLayout.anchor(for: bet) else { continue }
                let base = Table.world(a)
                let k0 = 0.35 + Double(j) * 0.05
                stack(bet, stake, base: base, seed: seed(bet)) { _, p in
                    let k = (u - k0) / 0.85
                    if k >= 1 { return nil }
                    let e = Float(max(0, k)); let s = e * e * (3 - 2 * e)
                    let target = SIMD3<Float>(p.x * 0.4, p.y, -0.05)
                    return simd_mix(p, target, SIMD3(repeating: s))
                }
            }
            for (bet, w) in r.winners {
                guard let a = BettingLayout.anchor(for: bet) else { continue }
                let base = Table.world(a)
                let push: (Int, SIMD3<Float>) -> SIMD3<Float>? = { _, p in
                    let k = (u - 2.4) / 0.8
                    if k >= 1 { return nil }
                    let e = Float(max(0, k)); let s = e * e * (3 - 2 * e)
                    var q = simd_mix(p, SIMD3(0.95, p.y, p.z), SIMD3(repeating: s))
                    q.y += sin(s * .pi) * 0.09
                    return q
                }
                stack(bet, w.stake, base: base, seed: seed(bet), transform: push)
                let winnings = w.returned - w.stake
                let side = SIMD3<Float>(-0.042, 0, 0)                   // payout stack sits beside the bet
                stack(bet, winnings, base: base + side, seed: seed(bet) &+ 1, dropFrom: r.start + 0.6, stagger: 0.05, transform: push)
            }
        }
        return out
    }

    /// The marker on the winning number, dropping in when it is set.
    func markerPosition(at t: Double) -> SIMD3<Float>? {
        guard let m = marker, t >= m.at else { return nil }
        var p = Table.world(BettingLayout.cellRect(m.number).center)
        let k = Float(min(1, (t - m.at) / 0.35))
        p.y += (1 - k * k) * 0.06
        return p
    }

    /// Covered cells to highlight: the hovered bet while betting, the winning number while paying.
    func highlights(at t: Double) -> [(rect: BettingLayout.Rect, strength: Float)] {
        if phase == .betting, let c = hoverCall {
            // the numbers on the layout and on the racetrack itself
            let s = 62.0
            return c.pocketNumbers.map { (BettingLayout.cellRect($0), 0.8) }
                + c.pocketNumbers.map { n in let p = Racetrack.centre(of: n); return (BettingLayout.Rect(x: p.x - s / 2, y: p.y - s / 2, w: s, h: s), 0.9) }
        }
        if phase == .betting, let h = hover {
            return h.bet.numbers.sorted().map { (BettingLayout.cellRect($0), 1) }
        }
        if case .paying(let n) = phase, let m = marker {
            let pulse = 0.65 + 0.35 * Float(cos((t - m.at) * 3.0))
            return [(BettingLayout.cellRect(n), pulse * 1.4)]
        }
        return []
    }

    // MARK: ball playback

    /// Ball centre in world space at time t (called every frame by the renderer).
    func ballPosition(at t: Double) -> SIMD3<Float> {
        switch phase {
        case .betting, .settled, .paying:
            return rotate(restLocal, Float(rotorAngle(at: t)))
        case .planning:
            return liftPosition(t)
        case .launching, .spinning:
            guard let r = result else { return liftPosition(t) }
            let st = t - spinStart
            if st < 0 {
                let k = Float(max(0, min(1, (t - launchStart) / max(spinStart - launchStart, 0.01))))
                let e = k * k * (3 - 2 * k)
                return simd_mix(launchFrom, r.frames[0].position, SIMD3(repeating: e)) + SIMD3(0, sin(e * .pi) * 0.05, 0)
            }
            if phase == .launching { phase = .spinning }
            let idx = st * BallSimulation.sampleRate
            let i = Int(idx)
            if i >= r.frames.count - 1 {
                restLocal = r.localRestPosition
                result = nil
                ballSettled(r.number)
                return rotate(restLocal, Float(rotorAngle(at: t)))
            }
            let f = Float(idx - Double(i))
            return simd_mix(r.frames[i].position, r.frames[i + 1].position, SIMD3(repeating: f))
        }
    }

    private func liftPosition(_ t: Double) -> SIMD3<Float> {
        let k = Float(min(1, (t - launchStart) / 0.9))
        let target = SIMD3<Float>(Float(0.3755 * cos(-2.2)), 0.12, Float(0.3755 * sin(-2.2)))
        let e = k * k * (3 - 2 * k)
        return simd_mix(launchFrom, target, SIMD3(repeating: e)) + SIMD3(0, sin(e * .pi) * 0.06, 0)
    }

    private func rotate(_ p: SIMD3<Float>, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), s = sin(a)
        return SIMD3(p.x * c - p.z * s, p.y, p.x * s + p.z * c)
    }

    /// C cycles the views: betting layout, table (cinematic), wheel close-up.
    func toggleCamera() {
        let order = ["betting", "table", "wheel"]
        cameraName = order[((order.firstIndex(of: cameraName) ?? 0) + 1) % order.count]
    }
}
