import Foundation
import simd
import Observation
import QuartzCore
import BlackjackCore
import ThreeCardCore

/// Three Card Poker on a half-moon table: ante and pair plus, three cards each, play or fold, the
/// dealer qualifies with queen high. Both hands are decided by ThreeCardCore when the player deals.
@MainActor @Observable
final class ThreeCardModel: LiveCardTable {
    enum Phase: Equatable { case betting, dealing, deciding, revealing, paying }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let table: HalfTable
    let lamp: SceneSpec.BlackjackSpec.Lamp?
    let camera = "threecard"

    var chipIndex = 2
    private(set) var phase: Phase = .betting
    private(set) var ante = 0
    private(set) var pairPlus = 0
    private(set) var lastStakes = (ante: 0, pairPlus: 0)
    private(set) var round: ThreeCardRound?
    private(set) var notice: String?
    private(set) var lastResult: String?

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var dealt: [TableCard] = []
    @ObservationIgnored private var settleAt: Double?
    @ObservationIgnored private var settled: [TableChips.Settled] = []
    @ObservationIgnored private var changedAt: [ThreeCardBet: Double] = [:]
    @ObservationIgnored private var stacked: [Card]?
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet) {
        self.wallet = wallet
        let s = HalfTable.spec("threecard", fallback: [2.9, 0, -5.8])
        table = HalfTable(origin: s.origin)
        lamp = s.lamp
    }

    // MARK: layout (must match tools/gen_card_felts.swift)

    static func spot(_ b: ThreeCardBet) -> SIMD2<Float> {
        switch b {
        case .pairPlus: HalfTable.arc(0.46, 0)
        case .ante: HalfTable.arc(0.60, 0)
        case .play: HalfTable.arc(0.74, 0)
        }
    }
    static let spotRadius: Float = 0.05

    func bet(at local: SIMD2<Float>) -> ThreeCardBet? {
        for b in [ThreeCardBet.ante, .pairPlus] where simd_distance(Self.spot(b), local) < Self.spotRadius * 1.25 { return b }
        return nil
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
    var staked: Int { (round.map { $0.ante + $0.pairPlus + $0.play }) ?? (ante + pairPlus) }
    var canTopUp: Bool { phase == .betting && ante + pairPlus == 0 && wallet.balance < Chips.values[0] * 5 }
    var canPlay: Bool { phase == .deciding && wallet.balance >= (round?.ante ?? 0) }

    /// The best play is shown, until the hand is over.
    private(set) var advised = false
    func showAdvice() { if phase == .deciding { advised = true } }
    /// Queen, six, four or better is worth the second bet.
    static func worthPlaying(_ h: ThreeCardHand) -> Bool { h.rank > .highCard || !h.kickers.lexicographicallyPrecedes([12, 6, 4]) }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting:
            if let r = lastResult { return r }
            return ante + pairPlus == 0 ? "Bet the Ante, Pair Plus, or both" : "Ante \(ante.formatted()) · Pair Plus \(pairPlus.formatted())\(UI.key("   ·   Space to deal"))"
        case .dealing: return "Dealing"
        case .deciding:
            guard let r = round else { return "" }
            return "You have \(describe(r.player))   ·   \(advised ? "Best play: \(Self.worthPlaying(r.player) ? "play" : "fold")" : "Play (\(r.ante.formatted())) or fold?")"
        case .revealing: return "Dealer turns over"
        case .paying: return lastResult ?? ""
        }
    }

    private static let word = ["", "ace", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king", "ace"]

    private func describe(_ h: ThreeCardHand) -> String {
        switch h.rank {
        case .highCard: return "\(Self.word[h.kickers[0]]) high"
        case .pair: return "a pair"
        case .flush: return "a flush"
        case .straight: return "a straight"
        case .threeOfAKind: return "three of a kind"
        case .straightFlush: return "a straight flush"
        }
    }

    /// The winning hand in words, told apart from the losing one when both would read the same ("ace-jack high", "a pair of kings").
    private func describe(_ h: ThreeCardHand, against o: ThreeCardHand) -> String {
        let base = describe(h)
        guard h.rank == o.rank, base == describe(o) || h.rank != .highCard else { return base }
        switch h.rank {
        case .highCard:
            let i = h.kickers.indices.first { $0 < o.kickers.count && h.kickers[$0] != o.kickers[$0] } ?? h.kickers.count - 1
            return h.kickers[0...i].map { Self.word[$0] }.joined(separator: "-") + " high"
        case .pair:
            let pair = Self.word[h.kickers[0]] == "six" ? "sixes" : Self.word[h.kickers[0]] + "s"
            return h.kickers[0] != o.kickers[0] ? "a pair of \(pair)" : "a pair of \(pair), \(Self.word[h.kickers[1]]) kicker"
        default:
            return "\(base), \(Self.word[h.kickers[0]]) high"
        }
    }

    func place(_ b: ThreeCardBet) {
        guard phase == .betting, b != .play else { return }
        let v = Chips.values[chipIndex]
        guard wallet.balance >= v * (b == .ante ? 2 : 1) || (b == .pairPlus && wallet.balance >= v) else {
            flash(b == .ante ? "Keep enough for the Play bet too" : "Not enough credits"); return
        }
        let current = b == .ante ? ante : pairPlus
        guard current + v <= ThreeCardRound.tableMax else { flash("Table limit \(ThreeCardRound.tableMax.formatted())"); return }
        wallet.balance -= v
        if b == .ante { ante += v } else { pairPlus += v }
        changedAt[b] = now()
        lastResult = nil
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.03, strength: 0.3, kind: 4)], startingIn: 0.12)
    }

    func takeDown(_ b: ThreeCardBet) {
        guard phase == .betting else { return }
        let a = b == .ante ? ante : pairPlus
        guard a > 0 else { return }
        let top = Chips.values[Chips.stack(a).last!]
        if b == .ante { ante -= top } else { pairPlus -= top }
        wallet.balance += top
    }

    func clear() {
        guard phase == .betting else { return }
        wallet.balance += ante + pairPlus
        ante = 0; pairPlus = 0
    }

    func rebet() {
        let total = lastStakes.ante + lastStakes.pairPlus
        guard phase == .betting, ante + pairPlus == 0, total > 0, wallet.balance >= total + lastStakes.ante else { return }
        wallet.balance -= total
        (ante, pairPlus) = lastStakes
        changedAt[.ante] = now(); changedAt[.pairPlus] = now()
    }

    func topUp() { if canTopUp { wallet.balance += Wallet.starting; flash("\(Wallet.starting.formatted()) virtual credits added") } }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            if self.notice == s { self.notice = nil }
        }
    }

    func stackForReview(_ cards: [Card]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        stacked = cards
    }

    // MARK: the hand

    private static func playerCard(_ k: Int) -> SIMD3<Float> { SIMD3((Float(k) - 1) * 0.072, 0.0002 + Float(k) * 0.0003, 0.43) }
    private static func dealerCard(_ k: Int) -> SIMD3<Float> { SIMD3((Float(k) - 1) * 0.072, 0.0002 + Float(k) * 0.0003, -0.22) }

    func deal() {
        guard phase == .betting, ante + pairPlus > 0 else { return }
        let r: ThreeCardRound
        if let s = stacked { r = ThreeCardRound(ante: ante, pairPlus: pairPlus, stacked: s); stacked = nil }
        else { r = ThreeCardRound(ante: ante, pairPlus: pairPlus, using: &rng) }
        round = r
        lastStakes = (ante, pairPlus)
        ante = 0; pairPlus = 0
        lastResult = nil
        advised = false
        phase = .dealing
        dealt = []
        var t = now() + 0.15
        for k in 0..<3 {
            for player in [true, false] {
                let c = player ? r.player.cards[k] : r.dealer.cards[k]
                dealt.append(TableCard(card: c, target: player ? Self.playerCard(k) : Self.dealerCard(k), yaw: 0, at: t,
                                       faceUp: player, flipAt: nil, jitter: Float.random(in: -1...1)))
                audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
                t += 0.36
            }
        }
        let until = t + 0.2
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, until - self.now())))
            if r.ante == 0 { self.finish() } else { self.phase = .deciding }
        }
    }

    func playHand() {
        guard canPlay, var r = round else { return }
        wallet.balance -= r.ante
        r.playHand()
        round = r
        changedAt[.play] = now()
        audio?.schedule([(t: 0, strength: 0.7, kind: 4)], startingIn: 0.1)
        finish()
    }

    func fold() {
        guard phase == .deciding, var r = round else { return }
        r.fold()
        round = r
        finish()
    }

    /// Turn the dealer's cards, then settle every bet.
    private func finish() {
        guard let r = round else { return }
        phase = .revealing
        var t = now() + 0.35
        for j in dealt.indices where !dealt[j].faceUp { dealt[j].flipAt = t; t += 0.25 }
        t += 0.6
        let outcomes = r.settle()
        let spots: [ThreeCardBet: Int] = [.ante: 10, .play: 11, .pairPlus: 12]
        settled = outcomes.map { TableChips.Settled(spot: Self.spot($0.bet), stake: $0.stake, returned: $0.returned, seed: spots[$0.bet] ?? 13) }
        if r.folded { settled.removeAll { $0.stake == 0 } }
        let back = outcomes.reduce(0) { $0 + $1.returned }
        let net = back - (r.ante + r.pairPlus + r.play)
        wallet.record("threecard", staked: r.ante + r.pairPlus + r.play, returned: back)
        var words: [String] = []
        if r.ante > 0 {
            if r.folded { words.append("Folded") }
            else if !r.dealerQualifies { words.append("Dealer doesn't qualify (\(describe(r.dealer)))") }
            else if r.player > r.dealer { words.append("You win, \(describe(r.player, against: r.dealer)) beats \(describe(r.dealer, against: r.player))") }
            else if r.player < r.dealer { words.append("Dealer wins, \(describe(r.dealer, against: r.player)) beats \(describe(r.player, against: r.dealer))") }
            else { words.append("Tie, push") }
            if r.anteBonus > 0 { words.append("ante bonus +\(r.anteBonus.formatted())") }
        }
        if r.pairPlus > 0 { words.append(ThreeCardRound.pairPlusPays[r.player.rank] != nil ? "Pair Plus pays \(ThreeCardRound.pairPlusPays[r.player.rank]!) to 1" : "Pair Plus loses") }
        let summary = words.joined(separator: "   ·   ") + (net > 0 ? "   ·   +\(net.formatted())" : "")
        let settleTime = t
        settleAt = settleTime
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, settleTime - self.now())))
            self.phase = .paying
            self.lastResult = summary
            try? await Task.sleep(for: .seconds(4.0))
            self.wallet.balance += back
            self.round = nil
            self.dealt = []
            self.settleAt = nil
            self.settled = []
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
        let a = round?.ante ?? ante, p = round?.pairPlus ?? pairPlus, pl = round?.play ?? 0
        if a > 0 { out += TableChips.stack(a, at: Self.spot(.ante), seed: 10, table: table, transform: TableChips.dropIn(a, changedAt: changedAt[.ante] ?? 0, t: t)) }
        if p > 0 { out += TableChips.stack(p, at: Self.spot(.pairPlus), seed: 12, table: table, transform: TableChips.dropIn(p, changedAt: changedAt[.pairPlus] ?? 0, t: t)) }
        if pl > 0 { out += TableChips.stack(pl, at: Self.spot(.play), seed: 11, table: table, transform: TableChips.dropIn(pl, changedAt: changedAt[.play] ?? 0, t: t)) }
        return out
    }
}
