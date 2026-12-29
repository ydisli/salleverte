import Foundation
import BlackjackCore

/// No-limit Texas Hold'em at a ring table: blinds, four betting rounds, all-ins and side pots, and
/// the showdown. Pure logic, no timing: the app asks whose turn it is, what they may do, and applies
/// the action. Seats with no chips sit the hand out.
public struct HoldemHand: Sendable {
    public enum Street: Int, Sendable, Comparable {
        case preflop, flop, turn, river, showdown
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Action: Sendable, Equatable {
        case fold, check, call
        /// Raise (or bet) so this seat's total for the street becomes `to`.
        case raise(to: Int)
    }

    public struct Seat: Sendable {
        public var stack: Int
        public var hole: [Card] = []
        /// Chips put in during the current street.
        public var bet = 0
        /// Chips put in during the whole hand.
        public var committed = 0
        public var folded = false
        public var inHand = false
        public var allIn: Bool { inHand && !folded && stack == 0 }
        public var live: Bool { inHand && !folded }
        public init(stack: Int) { self.stack = stack }
    }

    public struct Award: Sendable, Equatable {
        public let amount: Int
        public let winners: [Int]
        /// The best hand among the winners (nil when everybody else folded).
        public let handName: String?
    }

    public let smallBlind: Int, bigBlind: Int
    public private(set) var seats: [Seat]
    public let button: Int
    public private(set) var board: [Card] = []
    public private(set) var street: Street = .preflop
    /// The seat to act, nil once the betting is over for the hand (or between streets).
    public private(set) var toAct: Int?
    public private(set) var currentBet = 0
    public private(set) var minRaise: Int
    public private(set) var awards: [Award] = []
    private var deck: [Card]
    private var acted: Set<Int> = []
    public private(set) var sbSeat = 0, bbSeat = 0

    /// Deals a hand: blinds posted left of the button, two cards to every seat with chips. `deck` is
    /// the shuffled deck (cards are taken from the front).
    public init(stacks: [Int], button: Int, smallBlind: Int, bigBlind: Int, deck: [Card]) {
        self.smallBlind = smallBlind; self.bigBlind = bigBlind
        self.button = button
        self.deck = deck
        minRaise = bigBlind
        seats = stacks.map { Seat(stack: $0) }
        for i in seats.indices where seats[i].stack > 0 { seats[i].inHand = true }
        precondition(seats.filter(\.inHand).count >= 2 && seats[button].inHand)
        let active = activeOrder(from: button)
        if active.count == 2 { sbSeat = button; bbSeat = active[1] }        // heads-up: the button posts the small blind
        else { sbSeat = active[1]; bbSeat = active[2] }
        post(sbSeat, smallBlind)
        post(bbSeat, bigBlind)
        currentBet = bigBlind
        for _ in 0..<2 { for s in activeOrder(from: sbSeat) { seats[s].hole.append(self.deck.removeFirst()) } }
        toAct = nextToAct(after: bbSeat)
        if toAct == nil { runOut() }
    }

    /// Seats in the hand, clockwise starting at `from` (included when it is in the hand).
    private func activeOrder(from: Int) -> [Int] {
        (0..<seats.count).map { (from + $0) % seats.count }.filter { seats[$0].inHand }
    }

    private mutating func post(_ s: Int, _ amount: Int) {
        let a = min(amount, seats[s].stack)
        seats[s].stack -= a; seats[s].bet += a; seats[s].committed += a
    }

    public var pot: Int { seats.reduce(0) { $0 + $1.committed } }
    public var isOver: Bool { street == .showdown }
    public var liveSeats: [Int] { seats.indices.filter { seats[$0].live } }

    public func toCall(_ s: Int) -> Int { max(0, min(currentBet - seats[s].bet, seats[s].stack)) }

    /// The smallest and largest "raise to" totals allowed for a seat (nil when it may not raise).
    public func raiseRange(_ s: Int) -> ClosedRange<Int>? {
        let seat = seats[s]
        let maxTo = seat.bet + seat.stack
        guard maxTo > currentBet else { return nil }
        // a full raise clears `acted`; a seat that acted and still faces a bet was only raised by an
        // incomplete all-in, and may call or fold but not re-raise
        if acted.contains(s) && seat.bet < currentBet { return nil }
        let minTo = min(currentBet + minRaise, maxTo)
        return minTo...maxTo
    }

    public mutating func apply(_ a: Action) {
        guard let s = toAct else { return }
        switch a {
        case .fold:
            seats[s].folded = true
        case .check:
            precondition(toCall(s) == 0, "check facing a bet")
        case .call:
            post(s, toCall(s))
        case .raise(let to):
            guard let r = raiseRange(s) else { post(s, toCall(s)); break }
            let target = min(max(to, r.lowerBound), r.upperBound)
            let raiseBy = target - currentBet
            post(s, target - seats[s].bet)
            if raiseBy >= minRaise { minRaise = raiseBy; acted = [] }      // a full raise reopens the betting
            currentBet = max(currentBet, target)
        }
        acted.insert(s)
        if liveSeats.count == 1 { finishUncontested(); return }
        toAct = nextToAct(after: s)
        if toAct == nil { endStreet() }
    }

    /// The next seat that still has to act this street, or nil when the round is complete.
    private func nextToAct(after s: Int) -> Int? {
        let canAct = seats.indices.filter { seats[$0].live && seats[$0].stack > 0 }
        if canAct.isEmpty { return nil }
        // only one player can still bet: they act only when facing a bet
        if canAct.count == 1 { return seats[canAct[0]].bet < currentBet ? canAct[0] : nil }
        for k in 1...seats.count {
            let i = (s + k) % seats.count
            guard seats[i].live, seats[i].stack > 0 else { continue }
            if !acted.contains(i) || seats[i].bet < currentBet { return i }
        }
        return nil
    }

    private mutating func endStreet() {
        for i in seats.indices { seats[i].bet = 0 }
        currentBet = 0
        minRaise = bigBlind
        acted = []
        let canAct = seats.indices.filter { seats[$0].live && seats[$0].stack > 0 }
        switch street {
        case .preflop: board += deck.prefix(3); deck.removeFirst(3); street = .flop
        case .flop: board.append(deck.removeFirst()); street = .turn
        case .turn: board.append(deck.removeFirst()); street = .river
        case .river: street = .showdown; showdown(); return
        case .showdown: return
        }
        if canAct.count < 2 { toAct = nil; endStreet(); return }      // everybody's all in: run the board out
        toAct = activeOrder(from: (button + 1) % seats.count).first { seats[$0].live && seats[$0].stack > 0 }
    }

    /// Deals the rest of the board with no more betting (everyone left is all in).
    private mutating func runOut() {
        while street != .showdown { toAct = nil; endStreet() }
    }

    /// Advances to the next street when the betting stopped between streets.
    public var needsRunOut: Bool { toAct == nil && street != .showdown }

    private mutating func finishUncontested() {
        let w = liveSeats[0]
        let amount = pot
        // return any uncalled part of the bet first: the winner just takes everything
        seats[w].stack += amount
        awards = [Award(amount: amount, winners: [w], handName: nil)]
        toAct = nil
        street = .showdown
        for i in seats.indices { seats[i].bet = 0 }
    }

    private mutating func showdown() {
        toAct = nil
        let hands: [Int: PokerHand] = Dictionary(uniqueKeysWithValues: liveSeats.map { ($0, PokerHand.best(seats[$0].hole + board)) })
        let levels = Array(Set(seats.filter(\.inHand).map(\.committed).filter { $0 > 0 })).sorted()
        var prev = 0
        var out: [Award] = []
        for level in levels {
            var amount = 0
            for s in seats { amount += max(0, min(s.committed, level) - prev) }
            let eligible = liveSeats.filter { seats[$0].committed >= level }
            prev = level
            guard amount > 0 else { continue }
            guard !eligible.isEmpty else {
                // only folded money at this level (e.g. a folded player's overbet): goes to the best live hand
                if let last = out.indices.last { out[last] = Award(amount: out[last].amount + amount, winners: out[last].winners, handName: out[last].handName) }
                continue
            }
            let best = eligible.map { hands[$0]! }.max()!
            let winners = eligible.filter { hands[$0]! == best }
            // merge with the previous pot when the same players win it
            if let last = out.last, last.winners == winners {
                out[out.count - 1] = Award(amount: last.amount + amount, winners: winners, handName: best.name)
            } else {
                out.append(Award(amount: amount, winners: winners, handName: best.name))
            }
        }
        for a in out {
            let share = a.amount / a.winners.count
            var odd = a.amount - share * a.winners.count
            // odd chips go to the first winner left of the button
            for w in activeOrder(from: (button + 1) % seats.count) where a.winners.contains(w) {
                seats[w].stack += share + (odd > 0 ? 1 : 0)
                if odd > 0 { odd -= 1 }
            }
        }
        awards = out
    }

    /// The best hand a live seat shows at the showdown.
    public func hand(_ s: Int) -> PokerHand? { board.count >= 3 && seats[s].live ? PokerHand.best(seats[s].hole + board) : nil }
}

// MARK: - The computer players

public struct HoldemBot: Sendable {
    /// 0 = rock, 1 = maniac.
    public let looseness: Double
    /// How often weak hands bet or raise anyway.
    public let bluff: Double
    public init(looseness: Double, bluff: Double) { self.looseness = looseness; self.bluff = bluff }

    /// Chance to win against `opponents` random hands, by simulation.
    public static func equity<G: RandomNumberGenerator>(hole: [Card], board: [Card], opponents: Int, trials: Int, using rng: inout G) -> Double {
        let known = Set(hole + board)
        let rest = Deck.fresh().filter { !known.contains($0) }
        var score = 0.0
        for _ in 0..<trials {
            var d = rest
            // partial shuffle: only the cards needed
            let need = opponents * 2 + (5 - board.count)
            for i in 0..<need { d.swapAt(i, Int.random(in: i..<d.count, using: &rng)) }
            let fullBoard = board + d[(opponents * 2)..<need]
            let mine = FastRank.score(hole + fullBoard)
            var best = true, ties = 1
            for o in 0..<opponents {
                let h = FastRank.score([d[o * 2], d[o * 2 + 1]] + fullBoard)
                if h > mine { best = false; break }
                if h == mine { ties += 1 }
            }
            if best { score += 1.0 / Double(ties) }
        }
        return score / Double(trials)
    }

    /// A fast preflop strength in 0...1 (pairs, high cards, suited, connected).
    public static func preflopStrength(_ hole: [Card]) -> Double {
        let v = hole.map { $0.rank == 1 ? 14 : $0.rank }.sorted(by: >)
        var s: Double
        if v[0] == v[1] { s = 0.5 + Double(v[0] - 2) / 12 * 0.5 }
        else {
            s = Double(v[0] + v[1] - 5) / 25 * 0.55
            if hole[0].suit == hole[1].suit { s += 0.06 }
            let gap = v[0] - v[1]
            s += gap == 1 ? 0.05 : gap == 2 ? 0.025 : gap > 4 ? -0.05 : 0
            if v[0] == 14 { s += 0.08 }
        }
        return max(0, min(1, s))
    }

    public func decide<G: RandomNumberGenerator>(_ h: HoldemHand, seat s: Int, using rng: inout G) -> HoldemHand.Action {
        let me = h.seats[s]
        let opponents = max(1, h.liveSeats.count - 1)
        let toCall = h.toCall(s)
        let pot = h.pot
        let strength: Double
        if h.street == .preflop {
            // scale the chart strength to a rough equity against the field
            let p = Self.preflopStrength(me.hole)
            strength = pow(p, 0.6 + 0.25 * Double(opponents - 1)) * (0.85 + looseness * 0.3)
        } else {
            strength = Self.equity(hole: me.hole, board: h.board, opponents: opponents, trials: 260, using: &rng) * (0.9 + looseness * 0.2)
        }
        let roll = Double.random(in: 0..<1, using: &rng)
        let potOdds = toCall == 0 ? 0 : Double(toCall) / Double(pot + toCall)
        let fair = 1.0 / Double(opponents + 1)
        let wantsRaise = strength > fair * 1.9 + 0.12 || (roll < bluff && h.street != .river) || (roll < bluff * 0.5)
        if let r = h.raiseRange(s), wantsRaise {
            let size: Double = strength > 0.75 ? 1.0 : strength > 0.55 ? 0.75 : 0.55
            let target = h.currentBet + Int(Double(pot + toCall) * size)
            let rounded = max(r.lowerBound, (target / h.bigBlind) * h.bigBlind)
            // don't shove light: cap the bet unless the hand is strong
            let cap = strength > 0.7 ? r.upperBound : min(r.upperBound, me.bet + me.stack / 3)
            let to = min(max(rounded, r.lowerBound), max(r.lowerBound, cap))
            if to > h.currentBet { return .raise(to: to) }
        }
        if toCall == 0 { return .check }
        if strength > potOdds + 0.04 - looseness * 0.06 { return .call }
        // cheap calls with something
        if toCall <= h.bigBlind && strength > fair * 0.7 { return .call }
        return .fold
    }
}
