import Foundation
import simd
import Observation
import QuartzCore
import BlackjackCore
import BaccaratCore

/// Punto banco on a half-moon table. The coup (every card, both hands' totals, the winner) is decided by
/// BaccaratCore when the player deals; the table only shows it: four cards dealt face down, the player's
/// hand turned, then the banker's, then any third cards dealt sideways as in a real casino.
@MainActor @Observable
final class BaccaratModel: LiveCardTable {
    enum Phase: Equatable { case betting, dealing, paying }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let table: HalfTable
    let lamp: SceneSpec.BlackjackSpec.Lamp?
    let camera = "baccarat"

    var chipIndex = 2
    private(set) var phase: Phase = .betting
    private(set) var bets: [BaccaratBet: Int] = [:]
    private(set) var lastBets: [BaccaratBet: Int] = [:]
    private(set) var notice: String?
    private(set) var lastResult: String?
    /// The bead road: winners of the recent coups, oldest first (P, B, T).
    private(set) var road: [BaccaratWinner] = []
    private(set) var shown: (player: Int?, banker: Int?) = (nil, nil)

    @ObservationIgnored private var shoe: BaccaratShoe
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var dealt: [TableCard] = []
    @ObservationIgnored private var settleAt: Double?
    @ObservationIgnored private var settled: [TableChips.Settled] = []
    @ObservationIgnored private var changedAt: [BaccaratBet: Double] = [:]
    @ObservationIgnored private var stacked: [Card]?
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet) {
        self.wallet = wallet
        let s = HalfTable.spec("baccarat", fallback: [4.6, 0, -2.0])
        table = HalfTable(origin: s.origin)
        lamp = s.lamp
        var g = SystemRandomNumberGenerator()
        shoe = BaccaratShoe(using: &g)
    }

    // MARK: layout (must match tools/gen_card_felts.swift)

    static func spot(_ b: BaccaratBet) -> SIMD2<Float> {
        switch b {
        case .tie: HalfTable.arc(0.44, 0)
        case .banker: HalfTable.arc(0.56, 0)
        case .player: HalfTable.arc(0.68, 0)
        case .playerPair: HalfTable.arc(0.80, -0.095)
        case .bankerPair: HalfTable.arc(0.80, 0.095)
        }
    }
    static let spotRadius: Float = 0.05

    func bet(at local: SIMD2<Float>) -> BaccaratBet? {
        BaccaratBet.allCases.min(by: { simd_distance(Self.spot($0), local) < simd_distance(Self.spot($1), local) })
            .flatMap { simd_distance(Self.spot($0), local) < Self.spotRadius * 1.25 ? $0 : nil }
    }

    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)? {
        guard phase == .betting, let b = bet(at: local) else { return nil }
        return (Self.spot(b), Self.spotRadius)
    }

    func click(_ local: SIMD2<Float>, remove: Bool) {
        guard let b = bet(at: local) else { return }
        remove ? takeDown(b) : place(b)
    }

    // MARK: betting

    var canLeave: Bool { phase == .betting }
    var staked: Int { bets.values.reduce(0, +) }
    var canTopUp: Bool { phase == .betting && staked == 0 && wallet.balance < Chips.values[0] * 5 }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting:
            if let r = lastResult { return r }
            return staked == 0 ? "Bet on Player, Banker or Tie" : "Bet \(staked.formatted())\(UI.key("   ·   Space to deal"))"
        case .dealing:
            var s = "Dealing"
            if let p = shown.player { s = "Player \(p)" }
            if let b = shown.banker { s += "   ·   Banker \(b)" }
            return s
        case .paying: return lastResult ?? ""
        }
    }

    func place(_ b: BaccaratBet) {
        guard phase == .betting else { return }
        let v = Chips.values[chipIndex]
        guard wallet.balance >= v else { flash("Not enough credits"); return }
        guard staked + v <= Baccarat.tableMax else { flash("Table limit \(Baccarat.tableMax.formatted())"); return }
        if (b == .player && (bets[.banker] ?? 0) > 0) || (b == .banker && (bets[.player] ?? 0) > 0) {
            flash("Player or Banker: one side only"); return
        }
        wallet.balance -= v
        bets[b, default: 0] += v
        changedAt[b] = now()
        lastResult = nil
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.03, strength: 0.3, kind: 4)], startingIn: 0.12)
    }

    func takeDown(_ b: BaccaratBet) {
        guard phase == .betting, let a = bets[b], a > 0 else { return }
        let top = Chips.values[Chips.stack(a).last!]
        bets[b] = a - top == 0 ? nil : a - top
        wallet.balance += top
    }

    func clear() {
        guard phase == .betting else { return }
        wallet.balance += staked
        bets = [:]
    }

    func rebet() {
        let total = lastBets.values.reduce(0, +)
        guard phase == .betting, staked == 0, total > 0, wallet.balance >= total else { return }
        wallet.balance -= total
        bets = lastBets
        for b in bets.keys { changedAt[b] = now() }
    }

    func topUp() { if canTopUp { wallet.balance += Wallet.starting; flash("\(Wallet.starting.formatted()) virtual credits added") } }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if self.notice == s { self.notice = nil }
        }
    }

    /// Review runs only (ROULETTE_DEMO): the next coup is dealt from these cards (P1 B1 P2 B2 P3 B3).
    func stackForReview(_ cards: [Card]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        stacked = cards
    }

    // MARK: the coup

    func deal() {
        guard phase == .betting, staked > 0 else { return }
        if let s = stacked {
            shoe = BaccaratShoe(stacked: s + Array(repeating: Card(10, .spades), count: 20)); stacked = nil
        } else if shoe.needsShuffle {
            shoe = BaccaratShoe(using: &rng); flash("Fresh shoe")
        }
        let coup = Baccarat.deal(from: &shoe)
        let result = Baccarat.settle(bets, coup)
        lastBets = bets
        lastResult = nil
        shown = (nil, nil)
        phase = .dealing
        dealt = []
        settled = []

        // timeline: P1 B1 P2 B2 face down, turn the player's pair, the banker's, then third cards face up
        var t = now() + 0.15
        let jit = { Float.random(in: -1...1) }
        func pos(_ player: Bool, _ k: Int) -> (SIMD3<Float>, Float) {
            let side: Float = player ? -1 : 1
            if k == 2 { return (SIMD3(side * 0.15, 0.0004, -0.155), .pi / 2) }
            return (SIMD3(side * 0.15 + (Float(k) - 0.5) * 0.07, 0.0002 + Float(k) * 0.0003, -0.27), 0)
        }
        var counts = [0, 0]
        for (k, d) in coup.order.prefix(4).enumerated() {
            let i = d.isPlayer ? 0 : 1
            let (p, yaw) = pos(d.isPlayer, counts[i]); counts[i] += 1
            dealt.append(TableCard(card: d.card, target: p, yaw: yaw, at: t, faceUp: false, flipAt: nil, jitter: jit()))
            audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
            t += 0.42
            _ = k
        }
        t += 0.3
        for j in [0, 2] { dealt[j].flipAt = t }
        let pt2 = Baccarat.total(Array(coup.player.prefix(2)))
        let tP = t
        t += 0.9
        for j in [1, 3] { dealt[j].flipAt = t }
        let bt2 = Baccarat.total(Array(coup.banker.prefix(2)))
        let tB = t
        t += 0.9
        var reveal: [(Double, Bool, Int)] = [(tP + 0.3, true, pt2), (tB + 0.3, false, bt2)]
        for d in coup.order.dropFirst(4) {
            let i = d.isPlayer ? 0 : 1
            let (p, yaw) = pos(d.isPlayer, counts[i]); counts[i] += 1
            dealt.append(TableCard(card: d.card, target: p, yaw: yaw, at: t, faceUp: true, flipAt: nil, jitter: jit()))
            audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
            reveal.append((t + 0.35, d.isPlayer, d.isPlayer ? coup.playerTotal : coup.bankerTotal))
            t += 0.9
        }
        for (at, isPlayer, total) in reveal {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(0, at - self.now())))
                if isPlayer { self.shown.player = total } else { self.shown.banker = total }
            }
        }
        let settleTime = t + 0.3
        settleAt = settleTime
        settled = result.map { TableChips.Settled(spot: Self.spot($0.bet), stake: $0.stake, returned: $0.returned, seed: 10 + BaccaratBet.allCases.firstIndex(of: $0.bet)!) }
        let back = result.reduce(0) { $0 + $1.returned }
        let net = back - staked
        let words: String = switch coup.winner {
        case .player: "Player wins"
        case .banker: "Banker wins"
        case .tie: "Tie"
        }
        let natural = coup.isNatural ? "  ·  natural" : ""
        wallet.record("baccarat", staked: staked, returned: back)
        let summary = "\(words) \(coup.playerTotal == coup.bankerTotal ? "\(coup.playerTotal)" : "\(max(coup.playerTotal, coup.bankerTotal)) over \(min(coup.playerTotal, coup.bankerTotal))")\(natural)"
            + (net > 0 ? "   ·   +\(net.formatted())" : net == 0 && back > 0 ? "   ·   push" : "")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, settleTime - self.now())))
            self.phase = .paying
            self.lastResult = summary
            self.road.append(coup.winner)
            if self.road.count > 36 { self.road.removeFirst(self.road.count - 36) }
            try? await Task.sleep(for: .seconds(4.0))
            self.wallet.balance += back
            self.bets = [:]
            self.dealt = []
            self.settleAt = nil
            self.settled = []
            self.shown = (nil, nil)
            self.phase = .betting
        }
    }

    // MARK: drawing

    func cards(at t: Double) -> [BlackjackModel.CardDraw] {
        TableCard.draw(dealt, table: table, at: t, sweepAt: settleAt.map { $0 + 3.0 })
    }

    func chips(at t: Double) -> [GameModel.ChipDraw] {
        if let s = settleAt, t >= s { return TableChips.settle(settled, u: t - s, table: table) }
        var out: [GameModel.ChipDraw] = []
        for (i, b) in BaccaratBet.allCases.enumerated() {
            guard let a = bets[b], a > 0 else { continue }
            out += TableChips.stack(a, at: Self.spot(b), seed: 10 + i, table: table, transform: TableChips.dropIn(a, changedAt: changedAt[b] ?? 0, t: t))
        }
        return out
    }
}
