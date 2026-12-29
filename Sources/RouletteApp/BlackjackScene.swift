import Foundation
import simd
import Observation
import QuartzCore
import BlackjackCore

/// Where things sit on the blackjack table (scene_spec.json "blackjack", tools/gen_bj_felt.swift).
/// Table-local frame: x across (player's right), z towards the player, h up from the felt.
enum BlackjackTable {
    private static let spec = try? Assets.spec()
    static let origin: SIMD3<Float> = spec.map { SIMD3($0.blackjack.origin[0], $0.blackjack.origin[1], $0.blackjack.origin[2]) } ?? [-2.6, 0, -4.6]
    static let feltY: Float = 0.0008

    static let betCircle = SIMD2<Float>(0, 0.34)          // seat 3 of 5, radius 0.74 around (0, -0.40)
    static let circleRadius: Float = 0.058
    static let shoeMouth = SIMD3<Float>(0.60, 0.07, -0.17)
    static let tray = SIMD3<Float>(0, 0.03, -0.335)
    static let discard = SIMD3<Float>(-0.66, 0.05, -0.29)

    static func world(_ x: Float, _ z: Float, _ h: Float = 0) -> SIMD3<Float> { origin + SIMD3(x, feltY + h, z) }
    static func world(_ p: SIMD3<Float>) -> SIMD3<Float> { world(p.x, p.z, p.y) }
    static func local(_ w: SIMD3<Float>) -> SIMD2<Float> { SIMD2(w.x - origin.x, w.z - origin.z) }

    /// Centre of hand i of n: hands spread across the player's side after splits.
    static func handCenter(_ i: Int, of n: Int) -> SIMD2<Float> {
        SIMD2(Float(i) - Float(n - 1) / 2, 0) * 0.165 + betCircle
    }
    static func playerCard(hand i: Int, of n: Int, index k: Int) -> SIMD3<Float> {
        let c = handCenter(i, of: n)
        return SIMD3(c.x - 0.012 + Float(k) * 0.019, 0.0002 + Float(k) * 0.00035, c.y - 0.118 - Float(k) * 0.022)
    }
    static func dealerCard(_ k: Int) -> SIMD3<Float> {
        SIMD3(-0.036 + Float(k) * 0.072 - (k >= 2 ? Float(k - 1) * 0.036 : 0), 0.0002 + Float(k) * 0.00035, -0.16)
    }
}

@MainActor @Observable
final class BlackjackModel {
    enum Phase: Equatable { case betting, dealing, insurance, playing, dealer, paying }

    let wallet: Wallet
    var chipIndex = 2
    private(set) var phase: Phase = .betting
    private(set) var bet = 0                       // chips in the circle before the deal
    private(set) var lastBet = 0
    private(set) var round: Round?
    private(set) var notice: String?
    private(set) var lastResult: String?
    @ObservationIgnored @MainActor var audio: WheelAudio?

    static let maxBet = 10_000
    private var shoe: Shoe
    private var rng = SystemRandomNumberGenerator()
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet) {
        self.wallet = wallet
        var g = SystemRandomNumberGenerator()
        shoe = Shoe(using: &g)
    }

    /// Review runs only (ROULETTE_DEMO, throwaway wallet): deal the next round from these ranks in order.
    func stackForReview(_ ranks: [Int]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        shoe = Shoe(stacked: ranks.enumerated().map { Card($1, Card.Suit.allCases[$0 % 4]) } + Array(repeating: Card(10, .spades), count: 30))
    }

    var canLeave: Bool { phase == .betting }
    var credits: Int { wallet.balance }
    /// True while cards are still flying: player input waits for the table.
    var busy: Bool { now() < cursor }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting:
            if let r = lastResult { return r }
            return bet == 0 ? "Place your bet" : "Bet \(bet.formatted())\(UI.key("   ·   Space to deal"))"
        case .dealing: return "Dealing"
        case .insurance: return "Insurance?   Dealer shows an ace"
        case .playing:
            guard let r = round else { return "" }
            guard case .playing(let i) = r.phase else { return "Dealer plays" }
            let h = r.hands[i]
            let total = h.isSoft ? "\(h.total - 10) / \(h.total)" : "\(h.total)"
            return (r.hands.count > 1 ? "Hand \(i + 1): " : "You have ") + total + "   ·   Dealer shows \(r.dealerUp.isAce ? "an ace" : "\(r.dealerUp.value)")"
        case .dealer: return "Dealer plays"
        case .paying: return lastResult ?? ""
        }
    }

    // MARK: betting

    func addChip() {
        guard phase == .betting else { return }
        let v = Chips.values[chipIndex]
        guard wallet.balance >= v else { flash("Not enough credits"); return }
        guard bet + v <= Self.maxBet else { flash("Table limit \(Self.maxBet.formatted())"); return }
        wallet.balance -= v
        bet += v
        lastResult = nil
        betChangedAt = now()
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.03, strength: 0.3, kind: 4)], startingIn: 0.12)
    }

    func removeChip() {
        guard phase == .betting, bet > 0 else { return }
        let top = Chips.values[Chips.stack(bet).last!]
        bet -= top
        wallet.balance += top
    }

    func clearBet() {
        guard phase == .betting else { return }
        wallet.balance += bet
        bet = 0
    }

    func rebet() {
        guard phase == .betting, bet == 0, lastBet > 0, wallet.balance >= lastBet else { return }
        wallet.balance -= lastBet
        bet = lastBet
        betChangedAt = now()
    }

    var canTopUp: Bool { phase == .betting && bet == 0 && wallet.balance < Chips.values[0] * 5 }
    func topUp() { if canTopUp { wallet.balance += Wallet.starting; flash("\(Wallet.starting.formatted()) virtual credits added") } }

    private func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if self.notice == s { self.notice = nil }
        }
    }

    // MARK: the round

    func deal() {
        guard phase == .betting, bet > 0 else { return }
        if shoe.needsShuffle || shoe.remaining < 40 { shoe = Shoe(using: &rng); flash("Fresh shoe") }
        lastBet = bet
        lastResult = nil
        dealt = []
        processed = 0
        cursor = now() + 0.15
        let r = Round(bet: bet, shoe: shoe)
        round = r
        bet = 0
        phase = .dealing
        schedule()
    }

    var legal: Set<Action> {
        guard let r = round, !busy, phase == .playing || phase == .insurance else { return [] }
        return r.legalActions.filter { wallet.balance >= r.cost(of: $0) }
    }

    /// The best play for the hand in front of you, until you act.
    private(set) var advice: String?
    func showAdvice() {
        guard let r = round, !legal.isEmpty else { return }
        let i = if case .playing(let k) = r.phase { k } else { 0 }
        let word = switch BasicStrategy.advice(hand: r.hands[i], dealerUp: r.dealerUp, legal: legal) {
        case .hit: "hit"
        case .stand: "stand"
        case .double: "double"
        case .split: "split"
        case .takeInsurance: "insurance"
        case .declineInsurance: "no insurance"
        }
        advice = "Best play: \(word)"
    }

    func act(_ a: Action) {
        guard var r = round, legal.contains(a) else { return }
        advice = nil
        wallet.balance -= r.cost(of: a)
        r.apply(a)
        round = r
        schedule()
    }

    // MARK: presentation timeline

    enum Slot: Equatable { case player(hand: Int, index: Int), dealer(Int) }
    struct Dealt { var card: Card; var slot: Slot; var at: Double; var faceUp: Bool; var flipAt: Double?; var jitter: Float }

    @ObservationIgnored private(set) var dealt: [Dealt] = []
    @ObservationIgnored private var processed = 0
    @ObservationIgnored private var cursor: Double = 0
    @ObservationIgnored private var betChangedAt: Double = 0
    @ObservationIgnored private var settleAt: Double?
    @ObservationIgnored private var handCountAt: [(t: Double, n: Int)] = [(0, 1)]
    @ObservationIgnored private var displayedBets: [(t: Double, bets: [Int], insurance: Int)] = []

    /// Turn the round's new events into timed animations, then update the phase when they've played.
    private func schedule() {
        guard let r = round else { return }
        var t = max(cursor, now())
        let new = r.events[processed...]
        processed = r.events.count
        for e in new {
            switch e {
            case .dealToPlayer(let hand, let card):
                let k = dealt.filter { if case .player(hand, _) = $0.slot { return true }; return false }.count
                dealt.append(Dealt(card: card, slot: .player(hand: hand, index: k), at: t, faceUp: true, flipAt: nil, jitter: jitter()))
                audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
                t += 0.42
            case .dealToDealer(let card, let faceUp):
                let k = dealt.filter { if case .dealer = $0.slot { return true }; return false }.count
                dealt.append(Dealt(card: card, slot: .dealer(k), at: t, faceUp: faceUp, flipAt: nil, jitter: jitter()))
                audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
                t += 0.42
            case .split(let hand, _):
                // hands after this one shift right; the split card becomes the new hand's first card
                for j in dealt.indices {
                    if case .player(let h, let k) = dealt[j].slot, h > hand { dealt[j].slot = .player(hand: h + 1, index: k) }
                }
                if let j = dealt.lastIndex(where: { if case .player(hand, 1) = $0.slot { return true }; return false }) {
                    dealt[j].slot = .player(hand: hand + 1, index: 0)
                }
                handCountAt.append((t, (handCountAt.last?.n ?? 1) + 1))
                t += 0.35
            case .doubled:
                t += 0.25
            case .insurance:
                t += 0.25
            case .revealHole:
                if let j = dealt.firstIndex(where: { $0.slot == .dealer(1) }) { dealt[j].flipAt = t }
                t += 0.55
            case .dealerPeekedBlackjack:
                t += 0.5
            case .settled:
                settleAt = t + 0.4
                t += 0.4
            }
        }
        displayedBets.append((t: max(now(), cursor), bets: r.hands.map(\.bet), insurance: r.insuranceBet))
        cursor = t
        let until = t
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, until - self.now())))
            self.afterAnimations()
        }
    }

    private func jitter() -> Float { Float.random(in: -1...1, using: &rng) }

    private func afterAnimations() {
        guard let r = round, !busy else { return }
        switch r.phase {
        case .insurance: phase = .insurance
        case .playing: phase = .playing
        case .dealer: phase = .dealer
        case .settled:
            guard phase != .paying else { return }
            phase = .paying
            lastResult = describe(r)
            let back = r.totalReturned
            wallet.record("blackjack", staked: r.totalStaked, returned: back)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.payoutDuration))
                self.wallet.balance += back
                self.shoe = r.shoe
                self.round = nil
                self.dealt = []
                self.settleAt = nil
                self.handCountAt = [(0, 1)]
                self.displayedBets = []
                self.phase = .betting
            }
        }
    }

    static let payoutDuration = 3.0

    private func describe(_ r: Round) -> String {
        let d = r.dealerHand
        let dealerText = d.isBlackjack ? "Dealer blackjack" : d.isBust ? "Dealer busts" : "Dealer \(d.total)"
        let net = r.totalReturned - r.totalStaked
        let words = r.outcomes.map { o -> String in
            switch o.result {
            case .blackjack: return "Blackjack!"
            case .win: return "You win"
            case .push: return "Push"
            case .lose: return "Dealer wins"
            case .bust: return "Bust"
            }
        }
        let head = words.count == 1 ? words[0] : words.enumerated().map { "Hand \($0 + 1): \($1)" }.joined(separator: " · ")
        return "\(head)   ·   \(dealerText)" + (net > 0 ? "   ·   +\(net.formatted())" : "")
    }

    // MARK: what the renderer draws

    struct CardDraw { var transform: float4x4; var tile: Int32 }

    private func handCount(at t: Double) -> Int { handCountAt.last(where: { $0.t <= t })?.n ?? 1 }

    /// Every card on the table at time t: in flight from the shoe, lying in place, flipping, or swept to the discard.
    func cards(at t: Double) -> [CardDraw] {
        var out: [CardDraw] = []
        let n = handCount(at: t)
        let sweep = settleAt.map { $0 + 1.9 }
        for (idx, d) in dealt.enumerated() where t >= d.at {
            var target: SIMD3<Float>
            switch d.slot {
            case .player(let h, let k): target = BlackjackTable.playerCard(hand: h, of: n, index: k)
            case .dealer(let k): target = BlackjackTable.dealerCard(k)
            }
            var yaw = d.jitter * 0.05
            // flight from the shoe: a low arc, spinning flat, turning face up on the way (player cards)
            let k = Float(min(1, (t - d.at) / 0.34))
            let e = 1 - (1 - k) * (1 - k)
            let from = BlackjackTable.shoeMouth
            var p = simd_mix(from, target, SIMD3(repeating: e))
            p.y += sin(k * .pi) * 0.035
            yaw += (1 - e) * 0.9
            var flip: Float = d.faceUp ? min(1, k * 1.3) : 0
            if let fa = d.flipAt {
                let f = Float(max(0, min(1, (t - fa) / 0.32)))
                flip = f
                p.y += sin(f * .pi) * 0.02
            }
            // sweep to the discard holder after the payout
            if let s = sweep {
                let q = Float(max(0, min(1, (t - s - Double(idx) * 0.03) / 0.45)))
                let qe = q * q * (3 - 2 * q)
                p = simd_mix(p, BlackjackTable.discard + SIMD3(0, Float(idx) * 0.0003, 0), SIMD3(repeating: qe))
                flip = flip * (1 - qe)
                if q >= 1 { continue }
            }
            // face down = rolled half a turn about the card's long axis
            let roll = float4x4.rotation(angle: .pi * (1 - flip), axis: SIMD3(0, 0, 1))
            let m = float4x4.translation(BlackjackTable.world(p)) * float4x4.rotation(angle: yaw, axis: SIMD3(0, 1, 0)) * roll
            out.append(CardDraw(transform: m, tile: Cards.tile(d.card)))
        }
        return out
    }

    /// Chips: the bet before the deal, each hand's stake, insurance, and the payout / rake at the end.
    func chips(at t: Double) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        func stack(_ amount: Int, at c: SIMD2<Float>, seed: Int, transform: (Int, SIMD3<Float>) -> SIMD3<Float>? = { $1 }) {
            for (i, d) in Chips.stack(amount).enumerated() {
                let h = (seed &* 31 &+ i &* 7919) & 0xFFFF
                let j = SIMD2<Float>(Float(h % 13 - 6), Float((h / 13) % 13 - 6)) * 0.00022
                let local = SIMD3<Float>(c.x + j.x, Float(i) * Chips.height, c.y + j.y)
                guard let q = transform(i, local) else { continue }
                out.append(GameModel.ChipDraw(position: BlackjackTable.world(q), angle: Float(h % 628) / 100, denomination: d))
            }
        }
        if phase == .betting || round == nil {
            let top = Chips.stack(bet).count - 1
            stack(bet, at: BlackjackTable.betCircle, seed: 10) { i, p in
                var q = p
                if i == top { let k = Float(min(1, max(0, (t - self.betChangedAt) / 0.14))); q.y += (1 - k * k) * 0.03 }
                return q
            }
            return out
        }
        guard let r = round else { return out }
        let shown = displayedBets.last(where: { $0.t <= t }) ?? displayedBets.first ?? (t: 0, bets: r.hands.map(\.bet), insurance: 0)
        let n = shown.bets.count
        let settled = settleAt.map { t >= $0 } ?? false
        for (i, b) in shown.bets.enumerated() {
            let c = n == 1 ? BlackjackTable.betCircle : BlackjackTable.handCenter(i, of: n)
            if settled, let s = settleAt, i < r.outcomes.count {
                let o = r.outcomes[i]
                let u = t - s
                let toTray: (Int, SIMD3<Float>) -> SIMD3<Float>? = { _, p in
                    let k = Float((u - 0.2) / 0.6); if k >= 1 { return nil }
                    let e = max(0, k); let sm = e * e * (3 - 2 * e)
                    var q = simd_mix(p, BlackjackTable.tray, SIMD3(repeating: sm)); q.y += sin(sm * .pi) * 0.05; return q
                }
                let toPlayer: (Int, SIMD3<Float>) -> SIMD3<Float>? = { _, p in
                    let k = Float((u - 1.6) / 0.7); if k >= 1 { return nil }
                    let e = max(0, k); let sm = e * e * (3 - 2 * e)
                    var q = simd_mix(p, SIMD3(p.x, p.y, 0.95), SIMD3(repeating: sm)); q.y += sin(sm * .pi) * 0.06; return q
                }
                if o.returned == 0 {
                    stack(b, at: c, seed: 10 + i, transform: toTray)
                } else {
                    stack(b, at: c, seed: 10 + i, transform: toPlayer)
                    let win = o.returned - o.stake
                    if win > 0 {
                        // winnings come out of the tray and land beside the bet
                        let dest = c + SIMD2(0.048, 0.0)
                        stack(win, at: dest, seed: 20 + i) { _, p in
                            let k = Float(max(0, min(1, (u - 0.3) / 0.6)))
                            let sm = k * k * (3 - 2 * k)
                            var q = simd_mix(BlackjackTable.tray + SIMD3(0, p.y, 0), p, SIMD3(repeating: sm))
                            q.y += sin(sm * .pi) * 0.05
                            return toPlayer(0, q)
                        }
                    }
                }
            } else {
                stack(b, at: c, seed: 10 + i)
            }
        }
        if shown.insurance > 0 {
            let c = SIMD2<Float>(0.11, 0.15)
            if settled, let s = settleAt {
                let u = t - s
                let paid = r.dealerHand.isBlackjack
                stack(shown.insurance * (paid ? 3 : 1), at: c, seed: 40) { _, p in
                    let k = Float(((u - (paid ? 1.6 : 0.2)) / 0.6)); if k >= 1 { return nil }
                    let e = max(0, k); let sm = e * e * (3 - 2 * e)
                    return simd_mix(p, paid ? SIMD3(p.x, p.y, 0.95) : BlackjackTable.tray, SIMD3(repeating: sm))
                }
            } else {
                stack(shown.insurance, at: c, seed: 40)
            }
        }
        return out
    }

    /// The layout point under the pointer counts as "the bet circle" within a generous radius.
    func isOnCircle(_ local: SIMD2<Float>) -> Bool { simd_distance(local, BlackjackTable.betCircle) < 0.16 }
}
