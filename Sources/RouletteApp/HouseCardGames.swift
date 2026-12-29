import Foundation
import simd
import Observation
import QuartzCore
import BlackjackCore
import BaccaratCore
import PokerCore

/// The house-banked card games played on the other half-moon tables: Ultimate Texas Hold'em,
/// Caribbean Stud, Let It Ride and Dragon Tiger. One model drives all four (bets on printed spots,
/// cards from the shoe, decisions, the dealer's reveal, chips raked and paid); the rules themselves
/// are PokerCore / BaccaratCore. Spot positions must match tools/gen_card_felts.swift.
@MainActor @Observable
final class HouseCardModel: LiveCardTable {
    enum Kind: String, CaseIterable, Sendable { case uth, caribbean, letitride, dragontiger, war, mississippi }
    enum Phase: Equatable { case betting, dealing, deciding, revealing, paying }

    struct Spot {
        let id: String
        let label: String
        let keys: String
        let center: SIMD2<Float>
        let radius: Float
        /// The bet a click here places (the blind follows the ante, for instance).
        let target: String?
        let seed: Int
    }

    struct Action: Identifiable {
        let id: String
        let label: String
        let keys: String
        var prominent = false
        var enabled = true
        let run: @MainActor () -> Void
    }

    let kind: Kind
    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let table: HalfTable
    let lamp: SceneSpec.BlackjackSpec.Lamp?
    var camera: String { kind.rawValue }
    let spots: [Spot]

    var chipIndex = 2
    private(set) var phase: Phase = .betting { didSet { if phase == .deciding { decisions += 1; advice = nil } } }
    /// Counts the decisions, so advice worked out for one never shows at the next.
    @ObservationIgnored private var decisions = 0
    /// Credits on each spot: placed bets before the deal, then everything on the felt during the hand.
    private(set) var stakes: [String: Int] = [:]
    private(set) var lastBets: [String: Int] = [:]
    private(set) var notice: String?
    private(set) var lastResult: String?
    private(set) var uth: UTHRound?
    private(set) var stud: CaribbeanRound?
    private(set) var ride: LetItRideRound?
    private(set) var coup: DragonTigerCoup?
    private(set) var battle: CasinoWarRound?
    private(set) var stud5: MississippiRound?

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var dealt: [TableCard] = []
    @ObservationIgnored private var role: [String: [Int]] = [:]
    @ObservationIgnored private var settleAt: Double?
    @ObservationIgnored private var settled: [TableChips.Settled] = []
    @ObservationIgnored private var changedAt: [String: Double] = [:]
    @ObservationIgnored private var pulled: [(id: String, at: Double, amount: Int)] = []
    @ObservationIgnored private var stacked: [Card]?
    @ObservationIgnored private var shoe: [Card] = []
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(kind: Kind, wallet: Wallet) {
        self.kind = kind
        self.wallet = wallet
        let fallback: SIMD3<Float> = switch kind {
        case .uth: [-2.4, 0, 0.3]
        case .caribbean: [5.0, 0, 1.3]
        case .letitride: [-5.2, 0, 1.4]
        case .dragontiger: [-0.15, 0, -6.5]
        case .war: [-9.6, 0, 7.0]
        case .mississippi: [-14.6, 0, 7.0]
        }
        let s = HalfTable.spec(kind.rawValue, fallback: fallback)
        table = HalfTable(origin: s.origin)
        lamp = s.lamp
        spots = Self.layout(kind)
    }

    // MARK: layout (must match tools/gen_card_felts.swift)

    static func layout(_ k: Kind) -> [Spot] {
        switch k {
        case .uth:
            return [Spot(id: "trips", label: "TRIPS", keys: "t", center: [0, 0.02], radius: 0.042, target: "trips", seed: 20),
                    Spot(id: "ante", label: "ANTE + BLIND", keys: "a", center: [-0.065, 0.13], radius: 0.045, target: "ante", seed: 21),
                    Spot(id: "blind", label: "BLIND", keys: "", center: [0.065, 0.13], radius: 0.045, target: "ante", seed: 22),
                    Spot(id: "play", label: "PLAY", keys: "", center: [0, 0.255], radius: 0.048, target: nil, seed: 23)]
        case .caribbean:
            return [Spot(id: "ante", label: "ANTE", keys: "a", center: [0, 0.12], radius: 0.05, target: "ante", seed: 30),
                    Spot(id: "call", label: "BET", keys: "", center: [0, 0.26], radius: 0.05, target: nil, seed: 31)]
        case .letitride:
            return [Spot(id: "1", label: "BET", keys: "b", center: [-0.115, 0.2], radius: 0.045, target: "1", seed: 40),
                    Spot(id: "2", label: "", keys: "", center: [0, 0.2], radius: 0.045, target: "1", seed: 41),
                    Spot(id: "$", label: "", keys: "", center: [0.115, 0.2], radius: 0.045, target: "1", seed: 42)]
        case .dragontiger:
            return [Spot(id: "dragon", label: "DRAGON", keys: "d", center: [-0.25, 0.14], radius: 0.075, target: "dragon", seed: 50),
                    Spot(id: "tie", label: "TIE", keys: "i", center: [0, 0.075], radius: 0.05, target: "tie", seed: 51),
                    Spot(id: "tiger", label: "TIGER", keys: "t", center: [0.25, 0.14], radius: 0.075, target: "tiger", seed: 52),
                    Spot(id: "suitedTie", label: "SUITED TIE", keys: "s", center: [0, 0.22], radius: 0.045, target: "suitedTie", seed: 53)]
        case .war:
            return [Spot(id: "bet", label: "BET", keys: "b", center: [-0.07, 0.22], radius: 0.048, target: "bet", seed: 60),
                    Spot(id: "war", label: "WAR", keys: "", center: [0.07, 0.22], radius: 0.048, target: nil, seed: 61),
                    Spot(id: "tie", label: "TIE", keys: "t", center: [0, 0.11], radius: 0.038, target: "tie", seed: 62)]
        case .mississippi:
            return [Spot(id: "ante", label: "ANTE", keys: "a", center: [0, 0.255], radius: 0.045, target: "ante", seed: 70),
                    Spot(id: "3rd", label: "", keys: "", center: [-0.1, 0.13], radius: 0.042, target: nil, seed: 71),
                    Spot(id: "4th", label: "", keys: "", center: [0, 0.13], radius: 0.042, target: nil, seed: 72),
                    Spot(id: "5th", label: "", keys: "", center: [0.1, 0.13], radius: 0.042, target: nil, seed: 73)]
        }
    }

    private func spot(_ id: String) -> Spot? { spots.first { $0.id == id } }

    /// Bets that are always placed together.
    private func linked(_ id: String) -> [String] {
        switch (kind, id) {
        case (.uth, "ante"): ["ante", "blind"]
        case (.letitride, _): ["1", "2", "$"]
        default: [id]
        }
    }

    /// Credits per credit of ante the player must keep back for the decision bet.
    private var reserve: Int { switch kind { case .uth, .war: 1; case .caribbean: 2; case .mississippi: 3; default: 0 } }
    private var mainBet: String? { switch kind { case .uth, .caribbean, .mississippi: "ante"; case .letitride: "1"; case .war: "bet"; case .dragontiger: nil } }
    private var tableMax: Int {
        switch kind {
        case .uth: UTHRound.tableMax
        case .caribbean: CaribbeanRound.tableMax
        case .letitride: LetItRideRound.tableMax
        case .dragontiger: 5_000
        case .war: CasinoWarRound.tableMax
        case .mississippi: MississippiRound.tableMax
        }
    }

    // MARK: words for the overlay

    var title: String {
        switch kind {
        case .uth: "Dealer's Hold'em"
        case .caribbean: "Five Card Stud"
        case .letitride: "Three Bets"
        case .dragontiger: "Dragon Tiger"
        case .war: "Casino War"
        case .mississippi: "Riverboat Stud"
        }
    }

    var canLeave: Bool { phase == .betting }
    var staked: Int { stakes.values.reduce(0, +) }
    var canTopUp: Bool { phase == .betting && staked == 0 && wallet.balance < Chips.values[0] * 5 }
    var canDeal: Bool {
        guard phase == .betting else { return false }
        if let m = mainBet { return (stakes[m] ?? 0) > 0 }
        return staked > 0
    }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting:
            if let r = lastResult { return r }
            if staked == 0 {
                switch kind {
                case .uth: return "Bet the Ante (the Blind matches it), and Trips if you like"
                case .caribbean: return "Bet the Ante"
                case .letitride: return "Place your three equal bets"
                case .dragontiger: return "Dragon, Tiger or the Tie"
                case .war: return "Place your bet, and the Tie if you like"
                case .mississippi: return "Bet the Ante"
                }
            }
            return "Total \(staked.formatted())\(UI.key("   ·   Space to deal"))"
        case .dealing: return "Dealing"
        case .deciding: return advice.map { "\(decisionPrompt)   ·   \($0)" } ?? decisionPrompt
        case .revealing: return "Dealer turns over"
        case .paying: return lastResult ?? ""
        }
    }

    /// The best play for the cards in sight, until the next decision. Counted off the main thread.
    private(set) var advice: String?
    func showAdvice() {
        guard phase == .deciding, advice == nil else { return }
        let job: @Sendable () -> String
        switch kind {
        case .uth:
            guard let r = uth else { return }
            job = { PokerAdvice.ultimate(r).map { "raise \($0)×" } ?? (r.canCheck ? "check" : "fold") }
        case .caribbean:
            guard let r = stud else { return }
            job = { PokerAdvice.caribbeanCallEV(player: r.player, dealerUp: r.dealer[0]) > -1 ? "call" : "fold" }
        case .letitride:
            guard let r = ride else { return }
            job = { PokerAdvice.rideEV(r.player + r.community.prefix(r.communityShown)) > 0 ? "let it stand" : "take it back" }
        case .mississippi:
            guard let r = stud5 else { return }
            job = { PokerAdvice.mississippi(seen: r.player + r.community.prefix(r.communityShown), wagered: r.wagered / r.ante).map { "bet \($0)×" } ?? "fold" }
        case .war: job = { "go to war" }
        case .dragontiger: return
        }
        let at = decisions
        Task { @MainActor in
            let s = await Task.detached(priority: .userInitiated) { job() }.value
            if self.decisions == at, self.phase == .deciding { self.advice = "Best play: \(s)" }
        }
    }

    private var decisionPrompt: String {
        switch kind {
        case .uth:
            guard let r = uth else { return "" }
            let shown = Array(r.board.prefix(r.boardShown))
            let what = shown.count >= 3 ? PokerHand.best(r.player + shown).name : holeWords(r.player)
            switch r.street {
            case .preflop: return "You hold \(what)   ·   Raise 4× or 3×, or check"
            case .flop: return "You have \(what)   ·   Raise 2× or check"
            case .river: return "You have \(what)   ·   Raise 1× or fold"
            case .showdown: return ""
            }
        case .caribbean:
            guard let r = stud else { return "" }
            return "You have \(r.playerHand.name)   ·   Call \((r.ante * 2).formatted()) or fold?"
        case .letitride:
            guard let r = ride else { return "" }
            let n = r.stage == .first ? 1 : 2
            let cards = r.player + Array(r.community.prefix(r.communityShown))
            return "\(partialWords(cards))   ·   Take back bet \(n), or let it stand?"
        case .dragontiger: return ""
        case .war:
            guard let r = battle else { return "" }
            return "A tie, \(cardWord(r.player)) each   ·   Go to war, or surrender half"
        case .mississippi:
            guard let r = stud5 else { return "" }
            let shown = r.player + Array(r.community.prefix(r.communityShown))
            let st = ["3rd", "4th", "5th"][min(2, r.bets.count)]
            return "\(partialWords(shown, pairFloor: 11))   ·   Bet 1×, 2× or 3× on \(st) street, or fold"
        }
    }

    private func cardWord(_ c: Card) -> String {
        ["", "aces", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings"][c.rank]
    }

    private func holeWords(_ c: [Card]) -> String {
        let n = ["", "aces", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings"]
        let one = ["", "ace", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king"]
        if c[0].rank == c[1].rank { return "a pair of \(n[c[0].rank])" }
        let hi = c.map { $0.rank == 1 ? 14 : $0.rank }.sorted(by: >)
        let name = { (v: Int) in one[v == 14 ? 1 : v] }
        return "\(name(hi[0]))-\(name(hi[1]))\(c[0].suit == c[1].suit ? " suited" : "")"
    }

    /// Three or four cards of Let It Ride, in words.
    private func partialWords(_ c: [Card], pairFloor: Int = 10) -> String {
        var count: [Int: Int] = [:]
        for x in c { count[x.rank == 1 ? 14 : x.rank, default: 0] += 1 }
        let n = ["", "", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings", "aces"]
        if let t = count.first(where: { $0.value >= 3 }) { return "Three \(n[t.key])" }
        let pairs = count.filter { $0.value == 2 }.keys.sorted(by: >)
        if pairs.count == 2 { return "Two pair" }
        if let p = pairs.first { return p >= pairFloor ? "A paying pair of \(n[p])" : pairFloor == 11 && p >= 6 ? "A pair of \(n[p]) (pushes)" : "A pair of \(n[p]) (below \(n[pairFloor]))" }
        if Set(c.map(\.suit)).count == 1 { return "\(c.count) to a flush" }
        return "Nothing yet"
    }

    // MARK: betting

    func place(_ id: String) {
        guard phase == .betting, let target = spot(id)?.target else { return }
        let group = linked(target)
        let v = Chips.values[chipIndex]
        let after = (stakes[target] ?? 0) + v
        guard after <= tableMax else { flash("Table limit \(tableMax.formatted())"); return }
        let need = v * group.count + (target == mainBet ? after * reserve : (stakes[mainBet ?? ""] ?? 0) * reserve)
        guard wallet.balance >= need else {
            flash(reserve > 0 && wallet.balance >= v * group.count ? "Keep enough back for the \(kind == .uth ? "Play" : "call") bet" : "Not enough credits"); return
        }
        wallet.balance -= v * group.count
        for g in group { stakes[g, default: 0] += v; changedAt[g] = now() }
        lastResult = nil
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.03, strength: 0.3, kind: 4)], startingIn: 0.12)
    }

    func takeDown(_ id: String) {
        guard phase == .betting, let target = spot(id)?.target, let a = stakes[target], a > 0 else { return }
        let top = Chips.values[Chips.stack(a).last!]
        for g in linked(target) {
            stakes[g, default: 0] -= top
            if stakes[g] == 0 { stakes[g] = nil }
            wallet.balance += top
        }
        // Trips is only played with an ante
        if kind == .uth, stakes["ante"] == nil, let tr = stakes["trips"] { wallet.balance += tr; stakes["trips"] = nil }
    }

    func clear() {
        guard phase == .betting else { return }
        wallet.balance += staked
        stakes = [:]
    }

    func rebet() {
        let total = lastBets.values.reduce(0, +)
        let held = (mainBet.flatMap { lastBets[$0] } ?? 0) * reserve
        guard phase == .betting, staked == 0, total > 0, wallet.balance >= total + held else { return }
        wallet.balance -= total
        stakes = lastBets
        for k in stakes.keys { changedAt[k] = now() }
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

    /// Fixed hands for review snapshots (ROULETTE_HOUSE_DEMO).
    static func demoDeck(_ k: Kind) -> [Card] {
        let s: String = switch k {
        case .uth: "As Kd 9c 9h Ah Kc 7s 4d 2c"
        case .caribbean: "5h 5d Kc Ks 2c As Kh 9d 6c 3s"
        case .letitride: "Th Tc 4d Ts 9c"
        case .dragontiger: "Ks 9h"
        case .war: "9s 9d 2c 7h 4d Qh 8c"
        case .mississippi: "Jh 4d Js 9c 4s"
        }
        return parse(s)
    }

    /// "As Kd 9c" -> cards.
    static func parse(_ s: String) -> [Card] {
        s.split(separator: " ").map { t in
            let suit: Card.Suit = ["s": .spades, "h": .hearts, "d": .diamonds, "c": .clubs][t.last!]!
            let r = String(t.dropLast())
            return Card(["A": 1, "T": 10, "J": 11, "Q": 12, "K": 13][r] ?? Int(r)!, suit)
        }
    }

    // MARK: the pointer

    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)? {
        guard phase == .betting else { return nil }
        for s in spots where s.target != nil && simd_distance(s.center, local) < s.radius * 1.2 { return (s.center, s.radius) }
        return nil
    }

    func click(_ local: SIMD2<Float>, remove: Bool) {
        guard let s = spots.first(where: { $0.target != nil && simd_distance($0.center, local) < $0.radius * 1.2 }) else { return }
        remove ? takeDown(s.id) : place(s.id)
    }

    // MARK: buttons and keys

    var actions: [Action] {
        switch phase {
        case .betting:
            if canTopUp { return [Action(id: "topup", label: "Add \(10_000.formatted()) credits", keys: "", prominent: true) { [unowned self] in topUp() }] }
            var a: [Action] = spots.filter { !$0.label.isEmpty && $0.target != nil && !$0.keys.isEmpty }.map { s in
                Action(id: s.id, label: s.label, keys: s.keys) { [unowned self] in place(s.id) }
            }
            a.append(Action(id: "clear", label: "CLEAR", keys: "x", enabled: staked > 0) { [unowned self] in clear() })
            a.append(Action(id: "rebet", label: "REBET", keys: "r", enabled: staked == 0 && !lastBets.isEmpty) { [unowned self] in rebet() })
            a.append(Action(id: "deal", label: "DEAL", keys: " ", prominent: true, enabled: canDeal) { [unowned self] in deal() })
            return a
        case .deciding:
            switch kind {
            case .uth:
                guard let r = uth else { return [] }
                var a: [Action] = r.betOptions.map { m in
                    Action(id: "bet\(m)", label: "RAISE \(m)×", keys: "\(m)", prominent: m == r.betOptions.first, enabled: wallet.balance >= r.ante * m) { [unowned self] in uthRaise(m) }
                }
                if r.canCheck { a.append(Action(id: "check", label: "CHECK", keys: "c ") { [unowned self] in uthCheck() }) }
                if r.canFold { a.append(Action(id: "fold", label: "FOLD", keys: "f") { [unowned self] in uthFold() }) }
                return a
            case .caribbean:
                guard let r = stud else { return [] }
                return [Action(id: "call", label: "CALL \((r.ante * 2).formatted())", keys: "c ", prominent: true, enabled: wallet.balance >= r.ante * 2) { [unowned self] in studDecide(call: true) },
                        Action(id: "fold", label: "FOLD", keys: "f") { [unowned self] in studDecide(call: false) }]
            case .letitride:
                guard let r = ride else { return [] }
                let n = r.stage == .first ? 1 : 2
                return [Action(id: "ride", label: "Let it stand", keys: "l ", prominent: true) { [unowned self] in rideDecide(pull: false) },
                        Action(id: "pull", label: "Take back bet \(n)", keys: "b") { [unowned self] in rideDecide(pull: true) }]
            case .dragontiger: return []
            case .war:
                guard let r = battle else { return [] }
                return [Action(id: "war", label: "GO TO WAR \(r.bet.formatted())", keys: "w ", prominent: true, enabled: wallet.balance >= r.bet) { [unowned self] in warDecide(go: true) },
                        Action(id: "surrender", label: "SURRENDER", keys: "s") { [unowned self] in warDecide(go: false) }]
            case .mississippi:
                guard let r = stud5 else { return [] }
                var a: [Action] = [3, 2, 1].map { m in
                    Action(id: "bet\(m)", label: "BET \(m)×", keys: m == 1 ? "1 " : "\(m)", prominent: m == 1, enabled: wallet.balance >= r.ante * m) { [unowned self] in msBet(m) }
                }
                a.append(Action(id: "fold", label: "FOLD", keys: "f") { [unowned self] in msFold() })
                return a
            }
        default: return []
        }
    }

    /// Runs the action bound to a key; true when one did.
    func key(_ ch: String) -> Bool {
        if ch == "t", phase == .deciding { showAdvice(); return true }
        if phase == .betting, let d = Int(ch), (1...Chips.values.count).contains(d) { chipIndex = d - 1; return true }
        guard let a = actions.first(where: { $0.enabled && $0.keys.contains(ch) }) else { return false }
        a.run()
        return true
    }

    // MARK: dealing

    private func cardAt(_ x: Float, _ z: Float, _ k: Int) -> SIMD3<Float> { SIMD3(x, 0.0002 + Float(k) * 0.0003, z) }

    private func draw(_ n: Int) -> [Card] {
        if kind == .dragontiger || kind == .war {
            if shoe.count < 40 { shoe = Deck.shuffled(decks: kind == .war ? 6 : 8, using: &rng) }
            let out = Array(shoe.suffix(n)); shoe.removeLast(n); return out
        }
        return Array(Deck.shuffled(using: &rng).prefix(n))
    }

    func deal() {
        guard canDeal else { return }
        lastBets = stakes
        lastResult = nil
        phase = .dealing
        dealt = []
        role = [:]
        pulled = []
        let need = [Kind.uth: 9, .caribbean: 10, .letitride: 5, .dragontiger: 2, .war: 7, .mississippi: 5][kind]!
        let deck: [Card]
        if let s = stacked, s.count >= need { deck = s; stacked = nil } else { deck = draw(need) }
        var t = now() + 0.15
        func add(_ c: Card, _ r: String, _ p: SIMD3<Float>, up: Bool, step: Double = 0.3) {
            dealt.append(TableCard(card: c, target: p, yaw: 0, at: t, faceUp: up, flipAt: nil, jitter: Float.random(in: -1...1)))
            role[r, default: []].append(dealt.count - 1)
            audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.30 - now()))
            t += step
        }
        switch kind {
        case .uth:
            let r = UTHRound(ante: stakes["ante"] ?? 0, trips: stakes["trips"] ?? 0, deck: deck)
            uth = r
            for k in 0..<2 {
                add(r.player[k], "player", cardAt((Float(k) - 0.5) * 0.072, 0.40, k), up: true)
                add(r.dealer[k], "dealer", cardAt((Float(k) - 0.5) * 0.072, -0.215, k), up: false)
            }
            for k in 0..<5 { add(r.board[k], "board", cardAt((Float(k) - 2) * 0.072, -0.085, k), up: false, step: 0.2) }
        case .caribbean:
            let r = CaribbeanRound(ante: stakes["ante"] ?? 0, deck: deck)
            stud = r
            for k in 0..<5 {
                add(r.player[k], "player", cardAt((Float(k) - 2) * 0.072, 0.42, k), up: true, step: 0.22)
                add(r.dealer[k], "dealer", cardAt((Float(k) - 2) * 0.072, -0.21, k), up: k == 0, step: 0.22)
            }
        case .letitride:
            let r = LetItRideRound(unit: stakes["1"] ?? 0, deck: deck)
            ride = r
            for k in 0..<3 { add(r.player[k], "player", cardAt((Float(k) - 1) * 0.072, 0.40, k), up: true) }
            for k in 0..<2 { add(r.community[k], "board", cardAt((Float(k) - 0.5) * 0.08, -0.12, k), up: false) }
        case .dragontiger:
            let c = DragonTigerCoup(dragon: deck[0], tiger: deck[1])
            coup = c
            add(c.dragon, "dragon", cardAt(-0.13, -0.17, 0), up: false, step: 0.45)
            add(c.tiger, "tiger", cardAt(0.13, -0.17, 1), up: false, step: 0.45)
        case .war:
            let r = CasinoWarRound(bet: stakes["bet"] ?? 0, tieBet: stakes["tie"] ?? 0, deck: deck)
            battle = r
            add(r.player, "player", cardAt(0, -0.02, 0), up: true, step: 0.4)
            add(r.dealer, "dealer", cardAt(0, -0.2, 1), up: true, step: 0.4)
        case .mississippi:
            let r = MississippiRound(ante: stakes["ante"] ?? 0, deck: deck)
            stud5 = r
            for k in 0..<2 { add(r.player[k], "player", cardAt((Float(k) - 0.5) * 0.084, 0.0, k), up: true) }
            for k in 0..<3 { add(r.community[k], "board", cardAt(Float(k - 1) * 0.08, -0.17, k), up: false, step: 0.22) }
        }
        let until = t + 0.2
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, until - self.now())))
            if self.kind == .dragontiger || (self.kind == .war && self.battle?.stage == .done) { self.finish() } else { self.phase = .deciding }
        }
    }

    /// Turns the face-down cards among `indices` one after another; returns when the last one lands.
    @discardableResult
    private func turn(_ indices: [Int], from start: Double, step: Double = 0.22) -> Double {
        var t = start
        for j in indices where !dealt[j].faceUp && dealt[j].flipAt == nil {
            dealt[j].flipAt = t
            audio?.schedule([(t: 0, strength: 0.25, kind: 5)], startingIn: max(0, t + 0.1 - now()))
            t += step
        }
        return t
    }

    private func afterTurning(until t: Double, _ then: @escaping @MainActor () -> Void) {
        phase = .revealing
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, t + 0.25 - self.now())))
            then()
        }
    }

    // MARK: decisions

    private func uthRaise(_ m: Int) {
        guard phase == .deciding, var r = uth, r.betOptions.contains(m), wallet.balance >= r.ante * m else { return }
        wallet.balance -= r.ante * m
        r.bet(m)
        uth = r
        stakes["play"] = r.play
        changedAt["play"] = now()
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.04, strength: 0.4, kind: 4)], startingIn: 0.1)
        finish()
    }

    private func uthCheck() {
        guard phase == .deciding, var r = uth, r.canCheck else { return }
        r.check()
        uth = r
        let board = role["board"] ?? []
        let t = turn(r.street == .flop ? Array(board.prefix(3)) : Array(board.suffix(2)), from: now() + 0.1)
        afterTurning(until: t) { self.phase = .deciding }
    }

    private func uthFold() {
        guard phase == .deciding, var r = uth, r.canFold else { return }
        r.fold()
        uth = r
        finish()
    }

    private func studDecide(call: Bool) {
        guard phase == .deciding, var r = stud, !r.isDecided else { return }
        if call {
            guard wallet.balance >= r.ante * 2 else { return }
            wallet.balance -= r.ante * 2
            r.callHand()
            stakes["call"] = r.call
            changedAt["call"] = now()
            audio?.schedule([(t: 0, strength: 0.7, kind: 4)], startingIn: 0.1)
        } else { r.fold() }
        stud = r
        finish()
    }

    private func rideDecide(pull: Bool) {
        guard phase == .deciding, var r = ride, r.stage != .done else { return }
        let id = r.stage == .first ? "1" : "2"
        r.decide(pull: pull)
        ride = r
        if pull, let a = stakes[id] {
            stakes[id] = nil
            wallet.balance += a
            pulled.append((id, now(), a))
        }
        let board = role["board"] ?? []
        if r.stage == .second {
            let t = turn([board[0]], from: now() + 0.25)
            afterTurning(until: t) { self.phase = .deciding }
        } else {
            finish()
        }
    }

    private func warDecide(go: Bool) {
        guard phase == .deciding, var r = battle, r.stage == .tied else { return }
        if go {
            guard wallet.balance >= r.bet else { return }
            wallet.balance -= r.bet
            r.goToWar()
            stakes["war"] = r.raise
            changedAt["war"] = now()
            audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.04, strength: 0.4, kind: 4)], startingIn: 0.1)
            // three burns, then a card each
            var t = now() + 0.35
            for (k, c) in r.burn.enumerated() {
                dealt.append(TableCard(card: c, target: SIMD3(-0.11 + Float(k) * 0.006, 0.0002 + Float(k) * 0.0003, -0.2), yaw: 0, at: t, faceUp: false, flipAt: nil, jitter: Float.random(in: -1...1)))
                audio?.schedule([(t: 0, strength: 0.3, kind: 5)], startingIn: max(0, t + 0.3 - now()))
                t += 0.22
            }
            for (c, z) in [(r.warPlayer, Float(-0.02)), (r.warDealer, -0.2)] {
                dealt.append(TableCard(card: c, target: cardAt(0.09, z, 2), yaw: 0, at: t, faceUp: true, flipAt: nil, jitter: Float.random(in: -1...1)))
                audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.3 - now()))
                t += 0.45
            }
            battle = r
            afterTurning(until: t + 0.2) { self.finish() }
        } else {
            r.surrender()
            battle = r
            finish()
        }
    }

    private func msBet(_ m: Int) {
        guard phase == .deciding, var r = stud5, r.street != .done, wallet.balance >= r.ante * m else { return }
        let id = MississippiRound.streets[r.bets.count]
        wallet.balance -= r.ante * m
        r.bet(m)
        stud5 = r
        stakes[id] = r.ante * m
        changedAt[id] = now()
        audio?.schedule([(t: 0, strength: 0.7, kind: 4), (t: 0.04, strength: 0.4, kind: 4)], startingIn: 0.1)
        if r.street == .done { finish(); return }
        let board = role["board"] ?? []
        let t = turn([board[r.communityShown - 1]], from: now() + 0.25)
        afterTurning(until: t) { self.phase = .deciding }
    }

    private func msFold() {
        guard phase == .deciding, var r = stud5, r.street != .done else { return }
        r.fold()
        stud5 = r
        finish()
    }

    // MARK: the showdown

    private func finish() {
        var t = now() + 0.35
        var outcomes: [BetOutcome] = []
        var words: [String] = []
        switch kind {
        case .uth:
            guard let r = uth else { return }
            t = turn(role["board"] ?? [], from: t)
            t = turn(role["dealer"] ?? [], from: t + 0.2, step: 0.28)
            outcomes = r.settle()
            let p = r.playerHand, d = r.dealerHand
            if r.folded { words.append("Folded with \(p.name)") }
            else {
                words.append(p > d ? "You win: \(p.name) beats \(d.name)" : p < d ? "Dealer wins with \(d.name)" : "Push: both \(p.name)")
                if !r.dealerQualifies { words.append("dealer doesn't open, ante pushes") }
                if p > d, let bp = UTHRound.blindPays(p) { words.append("blind pays \(bp.num) to \(bp.den)") }
            }
            if r.trips > 0 { words.append(UTHRound.tripsPays(p).map { "Trips pays \($0) to 1" } ?? "Trips loses") }
        case .caribbean:
            guard let r = stud else { return }
            t = turn(role["dealer"] ?? [], from: t, step: 0.26)
            outcomes = r.settle()
            let p = r.playerHand, d = r.dealerHand
            if r.folded { words.append("Folded") }
            else if !r.dealerQualifies { words.append("Dealer doesn't qualify (\(d.name)): ante pays, call pushes") }
            else if p > d { words.append("You win: \(p.name) beats \(d.name), call pays \(CaribbeanRound.callPays(p)) to 1") }
            else if p < d { words.append("Dealer wins with \(d.name)") }
            else { words.append("Push: both \(p.name)") }
        case .letitride:
            guard let r = ride else { return }
            t = turn(role["board"] ?? [], from: t + 0.1, step: 0.3)
            outcomes = r.settle()
            let h = r.hand
            words.append(LetItRideRound.pays(h).map { "\(h.name.prefix(1).uppercased() + h.name.dropFirst()) pays \($0) to 1" } ?? "\(h.name.prefix(1).uppercased() + h.name.dropFirst()): no pay")
        case .dragontiger:
            guard let c = coup else { return }
            t = turn(role["dragon"] ?? [], from: now() + 0.1, step: 0.5)
            t = turn(role["tiger"] ?? [], from: t + 0.5, step: 0.5)
            outcomes = stakes.map { BetOutcome($0.key, stake: $0.value, returned: c.returned(DragonTigerBet(rawValue: $0.key)!, stake: $0.value)) }
            let name = { (x: Card) -> String in ["", "Ace", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Jack", "Queen", "King"][x.rank] }
            switch c.winner {
            case .dragon: words.append("Dragon wins, \(name(c.dragon)) over \(name(c.tiger).lowercased())")
            case .tiger: words.append("Tiger wins, \(name(c.tiger)) over \(name(c.dragon).lowercased())")
            case .tie: words.append(c.suitedTie ? "Suited tie! \(name(c.dragon))s" : "Tie, \(name(c.dragon).lowercased())s: Dragon and Tiger lose half")
            }
        case .war:
            guard let r = battle else { return }
            outcomes = r.settle()
            let v = CasinoWarRound.value
            if !r.isTie { words.append(v(r.player) > v(r.dealer) ? "You win, \(cardWord(r.player).dropLast()) over \(cardWord(r.dealer).dropLast())" : "Dealer wins, \(cardWord(r.dealer).dropLast()) over \(cardWord(r.player).dropLast())") }
            else if r.surrendered { words.append("Surrendered: half the bet back") }
            else { words.append(v(r.warPlayer) >= v(r.warDealer) ? "You win the war: the raise pays, the bet pushes" : "Dealer wins the war") }
            if r.tieBet > 0 { words.append(r.isTie ? "Tie pays 10 to 1" : "Tie loses") }
        case .mississippi:
            guard let r = stud5 else { return }
            t = turn(role["board"] ?? [], from: t, step: 0.26)
            outcomes = r.settle()
            let h = r.hand, name = h.name.prefix(1).uppercased() + h.name.dropFirst()
            if r.folded { words.append("Folded") }
            else if let p = MississippiRound.pays(h) { words.append(p == 0 ? "\(name): every bet pushes" : "\(name) pays \(p) to 1 on every bet") }
            else { words.append("\(name): no pay") }
        }
        t += 0.6
        phase = .revealing
        settled = outcomes.compactMap { o in
            guard let s = spot(o.bet), o.stake > 0 else { return nil }
            return TableChips.Settled(spot: s.center, stake: o.stake, returned: o.returned, seed: s.seed)
        }
        let back = outcomes.reduce(0) { $0 + $1.returned }
        let net = back - outcomes.reduce(0) { $0 + $1.stake }
        wallet.record(kind.rawValue, staked: back - net, returned: back)
        let summary = words.joined(separator: "   ·   ") + (net > 0 ? "   ·   +\(net.formatted())" : "")
        let settleTime = t
        settleAt = settleTime
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, settleTime - self.now())))
            self.phase = .paying
            self.lastResult = summary
            if net > 0 { self.audio?.schedule([(t: 0.3, strength: 0.6, kind: 4), (t: 0.36, strength: 0.4, kind: 4), (t: 0.42, strength: 0.3, kind: 4)], startingIn: 0) }
            try? await Task.sleep(for: .seconds(4.0))
            self.wallet.balance += back
            self.uth = nil; self.stud = nil; self.ride = nil; self.coup = nil; self.battle = nil; self.stud5 = nil
            self.dealt = []
            self.role = [:]
            self.settleAt = nil
            self.settled = []
            self.stakes = [:]
            self.pulled = []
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
        for s in spots {
            guard let a = stakes[s.id], a > 0 else { continue }
            out += TableChips.stack(a, at: s.center, seed: s.seed, table: table, transform: TableChips.dropIn(a, changedAt: changedAt[s.id] ?? 0, t: t))
        }
        // a bet taken back slides to the player's rail
        for p in pulled {
            let k = Float((t - p.at) / 0.6)
            guard k < 1, let s = spot(p.id) else { continue }
            let e = max(0, k), sm = e * e * (3 - 2 * e)
            out += TableChips.stack(p.amount, at: s.center, seed: s.seed, table: table) { _, q in
                var r = simd_mix(q, SIMD3(q.x, q.y, 0.95), SIMD3(repeating: sm)); r.y += sin(sm * .pi) * 0.05; return r
            }
        }
        return out
    }
}
