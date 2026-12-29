import Foundation
import simd
import Observation
import QuartzCore
import BlackjackCore
import PokerCore

/// No-limit Texas Hold'em on the oval table: the player (seat 0, where the camera sits) against five
/// computer players. Blinds 5 / 10; the buy-in comes from the wallet and goes back when the player
/// stands up. The betting itself is PokerCore's `HoldemHand`; this model paces it, moves the cards and
/// chips, and asks the bots (`HoldemBot`) for their decisions.
@MainActor @Observable
final class HoldemModel: LiveCardTable {
    enum Phase: Equatable { case standing, dealing, waiting, yourTurn, showdown, between, busted }

    static let seatCount = 6
    static let hero = 0
    static let smallBlind = 5, bigBlind = 10
    static let buyIn = 1_000
    static let names = ["You", "Marlowe", "Vesper", "Okafor", "Lindqvist", "Sato"]
    static let bots: [HoldemBot] = [HoldemBot(looseness: 0.5, bluff: 0.05),
                                    HoldemBot(looseness: 0.25, bluff: 0.03),      // Marlowe: tight
                                    HoldemBot(looseness: 0.75, bluff: 0.09),      // Vesper: loose, aggressive
                                    HoldemBot(looseness: 0.5, bluff: 0.05),
                                    HoldemBot(looseness: 0.35, bluff: 0.12),      // Lindqvist: tight, bluffs
                                    HoldemBot(looseness: 0.9, bluff: 0.04)]       // Sato: calls everything

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let table: HalfTable
    let lamp: SceneSpec.BlackjackSpec.Lamp?
    let camera = "holdem"
    let a: Float, b: Float

    private(set) var phase: Phase = .standing
    private(set) var hand: HoldemHand?
    private(set) var stacks = Array(repeating: 0, count: seatCount)
    private(set) var button = 0
    /// Words under each seat: the last action, or the hand shown down.
    private(set) var seatNote = Array(repeating: "", count: seatCount)
    private(set) var winners: Set<Int> = []
    private(set) var notice: String?
    private(set) var lastResult: String?
    private(set) var handsPlayed = 0
    /// The amount the RAISE button raises to.
    var raiseTo = 0

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var dealt: [TableCard] = []
    @ObservationIgnored private var seatCards: [[Int]] = Array(repeating: [], count: seatCount)
    @ObservationIgnored private var boardCards: [Int] = []
    @ObservationIgnored private var streetStart = Array(repeating: 0, count: seatCount)
    /// Chips shown in front of each seat, in the pot, and in each seat's stack.
    @ObservationIgnored private var shownBets = Array(repeating: 0, count: seatCount)
    @ObservationIgnored private var shownPot = 0
    @ObservationIgnored private var shownStacks = Array(repeating: 0, count: seatCount)
    @ObservationIgnored private var collecting: (bets: [Int], at: Double)?
    @ObservationIgnored private var awarding: [(amount: Int, seat: Int, at: Double)] = []
    @ObservationIgnored private var betChangedAt = Array(repeating: 0.0, count: seatCount)
    @ObservationIgnored private var decision: CheckedContinuation<HoldemHand.Action, Never>?
    @ObservationIgnored private var stacked: [Card]?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored var autoHero = false
    @ObservationIgnored private var wantsToStand = false
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet) {
        self.wallet = wallet
        let s = (try? Assets.spec())?.holdem
        let c = s.map { SIMD3($0.center[0], $0.center[1], $0.center[2]) } ?? SIMD3<Float>(-1.2, 0, -8.8)
        var t = HalfTable(origin: c)
        t.shoeMouth = SIMD3(0, 0.05, -0.30)
        t.discard = SIMD3(0.10, 0.03, -0.32)
        t.tray = SIMD3(0, 0.02, 0.12)
        table = t
        lamp = s?.lamp
        a = s?.a ?? 1.2
        b = s?.b ?? 0.7
    }

    // MARK: geometry (table-local x, z)

    static func angle(_ seat: Int) -> Float { -Float(seat) * .pi / 3 }
    func onRing(_ u: Float, _ seat: Int, along: Float = 0) -> SIMD2<Float> {
        let th = Self.angle(seat)
        let p = SIMD2(u * a * sin(th), u * b * cos(th))
        let tangent = simd_normalize(SIMD2(a * cos(th), -b * sin(th)))
        return p + tangent * along
    }
    func cardSpot(_ seat: Int, _ k: Int) -> SIMD2<Float> { seat == 0 ? onRing(0.76, 0, along: (Float(k) - 0.5) * 0.075) : onRing(0.70, seat, along: (Float(k) - 0.5) * 0.05) }
    func stackSpot(_ seat: Int) -> SIMD2<Float> { onRing(0.84, seat, along: seat == 0 ? 0.20 : 0.17) }
    func betSpot(_ seat: Int) -> SIMD2<Float> { onRing(0.49, seat) }
    let potSpot = SIMD2<Float>(0, 0.13)
    func boardSpot(_ k: Int) -> SIMD2<Float> { SIMD2((Float(k) - 2) * 0.075, -0.02) }
    /// Where a seat's name plate floats (world), for the overlay.
    func labelAnchor(_ seat: Int) -> SIMD3<Float> {
        let p = onRing(1.16, seat)
        return table.world(p.x, p.y, 0.12)
    }

    // MARK: sitting down and standing up

    var canLeave: Bool { phase == .standing || phase == .between || phase == .busted }

    func sitDown() {
        guard phase == .standing else { return }
        let buy = min(Self.buyIn, wallet.balance)
        guard buy >= Self.bigBlind * 10 else { flash("You need at least \(Self.bigBlind * 10) credits to sit down"); return }
        wallet.balance -= buy
        stacks = (0..<Self.seatCount).map { $0 == Self.hero ? buy : Self.buyIn }
        shownStacks = stacks
        button = Int.random(in: 0..<Self.seatCount)
        seatNote = Array(repeating: "", count: Self.seatCount)
        phase = .between
        lastResult = "Bought in for \(buy.formatted())"
        scheduleNextHand(after: 1.2)
    }

    /// Cash out to the wallet (between hands only).
    func standUp() {
        guard canLeave else { return }
        loop?.cancel()
        loop = nil
        if phase != .standing { wallet.balance += stacks[Self.hero] }
        stacks[Self.hero] = 0
        phase = .standing
        dealt = []
        hand = nil
    }

    func rebuy() {
        guard phase == .busted else { return }
        let buy = min(Self.buyIn, wallet.balance)
        guard buy >= Self.bigBlind * 10 else { flash("Not enough credits for a rebuy"); return }
        wallet.balance -= buy
        stacks[Self.hero] = buy
        shownStacks[Self.hero] = buy
        phase = .between
        scheduleNextHand(after: 0.8)
    }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            if self.notice == s { self.notice = nil }
        }
    }

    func stackForReview(_ cards: [Card]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        stacked = cards
    }

    private func scheduleNextHand(after delay: Double) {
        loop?.cancel()
        loop = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, self.phase == .between else { return }
            await self.playHand()
        }
    }

    /// Review snapshots: the player on the button with ace-king of hearts against five set hands.
    func startDemo(showdown: Bool) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        autoHero = showdown
        let holes = [["Ah", "Kh"], ["Qc", "Qd"], ["8s", "9s"], ["4d", "4c"], ["Jc", "Td"], ["3s", "7d"]]
        var d: [Card] = []
        for r in 0..<2 { for s in [1, 2, 3, 4, 5, 0] { d += HouseCardModel.parse(holes[s][r]) } }
        d += HouseCardModel.parse("Ks 7h 2h 9c Qh")
        let used = Set(d)
        stacked = d + Deck.fresh().filter { !used.contains($0) }
        sitDown()
        button = 5
        scheduleNextHand(after: 0.3)
    }

    func dealNow() { if phase == .between { scheduleNextHand(after: 0) } }

    // MARK: the hand

    private func sleep(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private func playHand() async {
        // seats with no chips sit out; a busted bot is replaced by a fresh stack
        for i in 1..<Self.seatCount where stacks[i] == 0 { stacks[i] = Self.buyIn }
        guard stacks[Self.hero] > 0 else { phase = .busted; return }
        repeat { button = (button + 1) % Self.seatCount } while stacks[button] == 0
        let deck = stacked ?? Deck.shuffled(using: &rng)
        stacked = nil
        var h = HoldemHand(stacks: stacks, button: button, smallBlind: Self.smallBlind, bigBlind: Self.bigBlind, deck: deck)
        hand = h
        phase = .dealing
        winners = []
        lastResult = nil
        seatNote = Array(repeating: "", count: Self.seatCount)
        seatNote[h.sbSeat] = "SMALL BLIND"
        seatNote[h.bbSeat] = "BIG BLIND"
        dealt = []
        seatCards = Array(repeating: [], count: Self.seatCount)
        boardCards = []
        streetStart = Array(repeating: 0, count: Self.seatCount)
        shownPot = 0
        collecting = nil
        awarding = []
        shownStacks = h.seats.map(\.stack)
        shownBets = h.seats.map(\.bet)
        for i in 0..<Self.seatCount { betChangedAt[i] = now() }
        audio?.schedule([(t: 0, strength: 0.6, kind: 4), (t: 0.2, strength: 0.6, kind: 4)], startingIn: 0)

        // two cards each, one at a time from the small blind
        var t = now() + 0.25
        let order = (0..<Self.seatCount).map { (h.sbSeat + $0) % Self.seatCount }.filter { h.seats[$0].inHand }
        for k in 0..<2 {
            for s in order {
                let p = cardSpot(s, k)
                dealt.append(TableCard(card: h.seats[s].hole[k], target: SIMD3(p.x, 0.0002 + Float(k) * 0.0004, p.y), yaw: Self.angle(s),
                                       at: t, faceUp: s == Self.hero, flipAt: nil, jitter: Float.random(in: -1...1)))
                seatCards[s].append(dealt.count - 1)
                audio?.schedule([(t: 0, strength: 0.3, kind: 5)], startingIn: max(0, t + 0.28 - now()))
                t += 0.13
            }
        }
        await sleep(t - now() + 0.35)

        // the betting
        while let s = h.toAct {
            if Task.isCancelled { return }
            let before = h
            let act: HoldemHand.Action
            if s == Self.hero {
                act = await heroDecision(h)
            } else {
                phase = .waiting
                seatNote[s] = "Thinking"
                await sleep(Double.random(in: 0.55...1.15) * (hand.map { $0.seats[Self.hero].folded } == true ? 0.5 : 1))
                act = Self.bots[s].decide(h, seat: s, using: &rng)
            }
            h.apply(act)
            hand = h
            seatNote[s] = words(act, seat: s, before: before, after: h)
            shownStacks[s] = h.seats[s].stack
            let committed = h.seats[s].committed - streetStart[s]
            if committed != shownBets[s] { shownBets[s] = committed; betChangedAt[s] = now() }
            switch act {
            case .fold: muck(s)
            case .check: audio?.schedule([(t: 0, strength: 0.25, kind: 5), (t: 0.12, strength: 0.25, kind: 5)], startingIn: 0)
            default: audio?.schedule([(t: 0, strength: 0.6, kind: 4), (t: 0.05, strength: 0.4, kind: 4)], startingIn: 0.05)
            }
            if h.street != before.street || h.isOver {
                await endOfStreet(h)
                if h.isOver { break }
            }
        }
        if h.isOver { await showdown(h) }
    }

    private func words(_ a: HoldemHand.Action, seat s: Int, before: HoldemHand, after: HoldemHand) -> String {
        let allIn = after.seats[s].stack == 0 && after.seats[s].live
        switch a {
        case .fold: return "FOLD"
        case .check: return "CHECK"
        case .call: return allIn ? "ALL IN" : "CALL \(before.toCall(s).formatted())"
        case .raise:
            if allIn { return "ALL IN" }
            return before.currentBet == 0 ? "BET \((after.seats[s].committed - streetStart[s]).formatted())" : "RAISE TO \((after.seats[s].committed - streetStart[s]).formatted())"
        }
    }

    private func muck(_ s: Int) {
        let t = now() + 0.15
        for j in seatCards[s] { dealt[j].sweepAt = t }
        audio?.schedule([(t: 0, strength: 0.2, kind: 5)], startingIn: 0.15)
    }

    /// Bets slide into the pot, then the new board cards are dealt (several streets at once after an all-in).
    private func endOfStreet(_ h: HoldemHand) async {
        // the bets of the street just finished: everything put in since the street began
        if shownBets.contains(where: { $0 > 0 }) {
            await sleep(0.45)
            collecting = (shownBets, now())
            audio?.schedule([(t: 0.1, strength: 0.5, kind: 4), (t: 0.2, strength: 0.4, kind: 4), (t: 0.3, strength: 0.3, kind: 4)], startingIn: 0)
            await sleep(0.5)
            shownPot += shownBets.reduce(0, +)
            shownBets = Array(repeating: 0, count: Self.seatCount)
            collecting = nil
        }
        streetStart = h.seats.map(\.committed)
        // uncontested: no more cards
        if h.isOver && h.liveSeats.count == 1 { return }
        var t = now() + 0.2
        for k in boardCards.count..<h.board.count {
            let p = boardSpot(k)
            dealt.append(TableCard(card: h.board[k], target: SIMD3(p.x, 0.0002, p.y), yaw: 0, at: t, faceUp: true, flipAt: nil, jitter: Float.random(in: -0.5...0.5)))
            boardCards.append(dealt.count - 1)
            audio?.schedule([(t: 0, strength: 0.35, kind: 5)], startingIn: max(0, t + 0.28 - now()))
            t += k >= 3 && h.isOver ? 0.9 : 0.22         // an all-in run-out deals the turn and river slowly
        }
        if !h.isOver {
            for i in 0..<Self.seatCount where h.seats[i].live && h.seats[i].stack > 0 { seatNote[i] = "" }
        }
        await sleep(max(0.2, t - now() + 0.45))
    }

    private func showdown(_ h: HoldemHand) async {
        phase = .showdown
        let live = h.liveSeats
        if live.count > 1 {
            var t = now() + 0.2
            for s in live where s != Self.hero {
                for j in seatCards[s] { dealt[j].flipAt = t }
                t += 0.35
            }
            for s in live { if let hh = h.hand(s) { seatNote[s] = hh.name.uppercased() } }
            await sleep(t - now() + 0.6)
        }
        var lines: [String] = []
        var heroWon = 0
        for aw in h.awards {
            winners.formUnion(aw.winners)
            let share = aw.amount / aw.winners.count
            for w in aw.winners {
                awarding.append((share, w, now()))
                if w == Self.hero { heroWon += share }
            }
            let who = aw.winners.map { Self.names[$0] }.joined(separator: " and ")
            let verb = aw.winners == [Self.hero] ? "win" : "wins"
            lines.append("\(who) \(aw.winners.count > 1 ? "split" : verb) \(aw.amount.formatted())\(aw.handName.map { " with \($0)" } ?? "")")
        }
        shownPot = 0
        audio?.schedule([(t: 0.1, strength: 0.6, kind: 4), (t: 0.18, strength: 0.5, kind: 4), (t: 0.26, strength: 0.4, kind: 4)], startingIn: 0)
        lastResult = lines.joined(separator: "   ·   ")
        await sleep(0.8)
        stacks = h.seats.map(\.stack)
        shownStacks = stacks
        awarding = []
        if h.seats[Self.hero].committed > 0 { wallet.record("holdem", staked: h.seats[Self.hero].committed, returned: heroWon) }
        handsPlayed += 1
        await sleep(2.6)
        // cards back to the dealer
        let t = now()
        for j in dealt.indices where dealt[j].sweepAt == nil { dealt[j].sweepAt = t + Double(j % 6) * 0.02 }
        await sleep(0.7)
        dealt = []
        hand = nil
        if stacks[Self.hero] == 0 {
            phase = .busted
            lastResult = "Out of chips. Rebuy, or stand up"
            return
        }
        phase = .between
        if wantsToStand { wantsToStand = false; return }
        scheduleNextHand(after: 1.6)
    }

    // MARK: the player's decisions

    private func heroDecision(_ h: HoldemHand) async -> HoldemHand.Action {
        if let r = h.raiseRange(Self.hero) {
            let open = h.currentBet <= Self.bigBlind && h.street == .preflop ? Self.bigBlind * 3 : h.currentBet + max(h.minRaise, h.pot / 2)
            raiseTo = min(max(open, r.lowerBound), r.upperBound)
        }
        if autoHero {
            await sleep(0.8)
            return h.toCall(Self.hero) == 0 ? .check : .call
        }
        phase = .yourTurn
        audio?.schedule([(t: 0, strength: 0.15, kind: 5)], startingIn: 0)
        return await withCheckedContinuation { decision = $0 }
    }

    private func decide(_ a: HoldemHand.Action) {
        guard phase == .yourTurn, let c = decision else { return }
        decision = nil
        phase = .waiting
        c.resume(returning: a)
    }

    var toCall: Int { hand.map { $0.toCall(Self.hero) } ?? 0 }
    var raiseRange: ClosedRange<Int>? { hand.flatMap { $0.raiseRange(Self.hero) } }
    var isBet: Bool { (hand?.currentBet ?? 0) == 0 }

    func fold() { decide(.fold) }
    func checkOrCall() { decide(toCall == 0 ? .check : .call) }
    func raise() { guard raiseRange != nil else { return }; decide(.raise(to: raiseTo)) }
    func allIn() { guard let r = raiseRange else { decide(.call); return }; decide(.raise(to: r.upperBound)) }
    func adjustRaise(_ steps: Int) {
        guard let r = raiseRange else { return }
        raiseTo = min(max(raiseTo + steps * Self.bigBlind, r.lowerBound), r.upperBound)
    }
    func potRaise(_ fraction: Double) {
        guard let h = hand, let r = raiseRange else { return }
        let target = h.currentBet + Int(Double(h.pot + toCall) * fraction)
        raiseTo = min(max(target, r.lowerBound), r.upperBound)
    }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .standing: return "Sit down to buy in for \(Self.buyIn.formatted())"
        case .dealing: return "Dealing"
        case .waiting:
            if let h = hand, let s = h.toAct { return "\(Self.names[s]) to act" }
            return ""
        case .yourTurn:
            guard let h = hand else { return "" }
            let mine = h.board.count >= 3 ? PokerHand.best(h.seats[Self.hero].hole + h.board).name : holeName(h.seats[Self.hero].hole)
            return toCall > 0 ? "You have \(mine)   ·   \(toCall.formatted()) to call, pot \(h.pot.formatted())" : "You have \(mine)   ·   pot \(h.pot.formatted())"
        case .showdown, .between, .busted: return lastResult ?? ""
        }
    }

    private func holeName(_ c: [Card]) -> String {
        let n = ["", "aces", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings"]
        let one = ["", "ace", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king"]
        if c[0].rank == c[1].rank { return "a pair of \(n[c[0].rank])" }
        let v = c.map { $0.rank == 1 ? 14 : $0.rank }.sorted(by: >)
        return "\(one[v[0] == 14 ? 1 : v[0]])-\(one[v[1] == 14 ? 1 : v[1]])\(c[0].suit == c[1].suit ? " suited" : "")"
    }

    /// Words for a seat's plate: the chips it has behind, as shown.
    func shownStack(_ seat: Int) -> Int { shownStacks[seat] }
    var pot: Int { hand?.pot ?? 0 }

    // MARK: drawing

    func cards(at t: Double) -> [BlackjackModel.CardDraw] {
        TableCard.draw(dealt, table: table, at: t, sweepAt: nil)
    }

    /// A seat's stack as a few neat columns of chips.
    private func columns(_ amount: Int, at c: SIMD2<Float>, seed: Int, tangent: SIMD2<Float>, lift: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) -> [GameModel.ChipDraw] {
        // a real player's stack: a few small chips, then hundreds, the rest in the biggest chips
        var count = Array(repeating: 0, count: Chips.values.count)
        var left = amount
        for (i, cap) in [(0, 4), (1, 6), (2, 10), (3, 10)] {
            let n = min(cap, left / Chips.values[i]); count[i] += n; left -= n * Chips.values[i]
        }
        for i in stride(from: Chips.values.count - 1, through: 0, by: -1) {
            let n = left / Chips.values[i]; count[i] += n; left -= n * Chips.values[i]
        }
        var denoms: [Int] = []
        for i in stride(from: Chips.values.count - 1, through: 0, by: -1) { denoms += Array(repeating: i, count: min(count[i], 20)) }
        var cols: [[Int]] = []
        for d in denoms {
            if let last = cols.last, last.first == d, last.count < 10 { cols[cols.count - 1].append(d) } else { cols.append([d]) }
        }
        var out: [GameModel.ChipDraw] = []
        let normal = SIMD2(-tangent.y, tangent.x)
        for (k, col) in cols.prefix(8).enumerated() {
            let off = tangent * (Float(k % 4) - 1.5) * 0.041 + normal * Float(k / 4) * 0.041
            for (i, d) in col.enumerated() {
                let h = (seed &* 31 &+ k &* 7 &+ i &* 7919) & 0xFFFF
                let j = SIMD2<Float>(Float(h % 13 - 6), Float((h / 13) % 13 - 6)) * 0.0002
                let p = c + off + j
                let q = lift(SIMD3(p.x, Float(i) * Chips.height, p.y))
                out.append(GameModel.ChipDraw(position: table.world(q), angle: Float(h % 628) / 100, denomination: d))
            }
        }
        return out
    }

    func chips(at t: Double) -> [GameModel.ChipDraw] {
        guard phase != .standing else { return [] }
        var out: [GameModel.ChipDraw] = []
        for s in 0..<Self.seatCount {
            let th = Self.angle(s)
            let tangent = simd_normalize(SIMD2(a * cos(th), -b * sin(th)))
            if shownStacks[s] > 0 { out += columns(shownStacks[s], at: stackSpot(s), seed: 70 + s, tangent: tangent) }
            if shownBets[s] > 0, collecting == nil {
                out += TableChips.stack(shownBets[s], at: betSpot(s), seed: 80 + s, table: table, transform: TableChips.dropIn(shownBets[s], changedAt: betChangedAt[s], t: t))
            }
        }
        if let c = collecting {
            let k = Float(max(0, min(1, (t - c.at) / 0.45))), e = k * k * (3 - 2 * k)
            for s in 0..<Self.seatCount where c.bets[s] > 0 {
                let from = betSpot(s)
                out += TableChips.stack(c.bets[s], at: from, seed: 80 + s, table: table) { [potSpot] _, q in
                    var r = SIMD3(q.x + (potSpot.x - from.x) * e, q.y, q.z + (potSpot.y - from.y) * e)
                    r.y += sin(e * .pi) * 0.03
                    return r
                }
            }
        }
        if shownPot > 0 { out += columns(shownPot, at: potSpot, seed: 99, tangent: [1, 0]) }
        for aw in awarding {
            let k = Float(max(0, min(1, (t - aw.at) / 0.6))), e = k * k * (3 - 2 * k)
            let to = stackSpot(aw.seat) + simd_normalize(-stackSpot(aw.seat)) * 0.08
            let p = potSpot + (to - potSpot) * e
            out += columns(aw.amount, at: p, seed: 120 + aw.seat, tangent: [1, 0]) { q in var r = q; r.y += sin(e * .pi) * 0.04; return r }
        }
        return out
    }

    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)? { nil }
    func click(_ local: SIMD2<Float>, remove: Bool) {}
}
