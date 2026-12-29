import BlackjackCore

/// Five-card poker hands, the best five of up to seven cards. Shared by the house poker games
/// (Ultimate Texas Hold'em, Caribbean Stud, Let It Ride) and the Texas Hold'em room.
public enum PokerCategory: Int, Comparable, Sendable, CaseIterable, CustomStringConvertible {
    case highCard, pair, twoPair, threeOfAKind, straight, flush, fullHouse, fourOfAKind, straightFlush

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var description: String {
        switch self {
        case .highCard: "High card"
        case .pair: "Pair"
        case .twoPair: "Two pair"
        case .threeOfAKind: "Three of a kind"
        case .straight: "Straight"
        case .flush: "Flush"
        case .fullHouse: "Full house"
        case .fourOfAKind: "Four of a kind"
        case .straightFlush: "Straight flush"
        }
    }
}

public struct PokerHand: Comparable, Sendable, CustomStringConvertible {
    /// The five cards that make the hand.
    public let cards: [Card]
    public let category: PokerCategory
    /// Tie-break values, most significant first; aces 14 (a 5-high straight counts 5).
    public let kickers: [Int]

    public var isRoyal: Bool { category == .straightFlush && kickers[0] == 14 }

    public init(five: [Card]) {
        precondition(five.count == 5)
        cards = five
        let v = five.map { $0.rank == 1 ? 14 : $0.rank }
        var count: [Int: Int] = [:]
        for x in v { count[x, default: 0] += 1 }
        // ranks ordered by (count, value), e.g. full house 8-8-8-K-K -> [8, 13]
        let groups = count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key > $1.key }
        let flush = Set(five.map(\.suit)).count == 1
        let distinct = count.keys.sorted(by: >)
        var straightTop: Int? = nil
        if distinct.count == 5 {
            if distinct[0] - distinct[4] == 4 { straightTop = distinct[0] }
            else if distinct == [14, 5, 4, 3, 2] { straightTop = 5 }
        }
        if let top = straightTop {
            category = flush ? .straightFlush : .straight
            kickers = [top]
        } else if flush {
            category = .flush
            kickers = distinct
        } else {
            let shape = groups.map(\.value)
            kickers = groups.map(\.key)
            switch shape {
            case [4, 1]: category = .fourOfAKind
            case [3, 2]: category = .fullHouse
            case [3, 1, 1]: category = .threeOfAKind
            case [2, 2, 1]: category = .twoPair
            case [2, 1, 1, 1]: category = .pair
            default: category = .highCard
            }
        }
    }

    /// The best five-card hand among 5 to 7 cards.
    public static func best(_ cards: [Card]) -> PokerHand {
        precondition((5...7).contains(cards.count))
        if cards.count == 5 { return PokerHand(five: cards) }
        var best: PokerHand? = nil
        let n = cards.count
        for a in 0..<n { for b in (a + 1)..<n { for c in (b + 1)..<n { for d in (c + 1)..<n { for e in (d + 1)..<n {
            let h = PokerHand(five: [cards[a], cards[b], cards[c], cards[d], cards[e]])
            if best == nil || h > best! { best = h }
        } } } } }
        return best!
    }

    public static func < (a: Self, b: Self) -> Bool {
        a.category != b.category ? a.category < b.category : a.kickers.lexicographicallyPrecedes(b.kickers)
    }
    public static func == (a: Self, b: Self) -> Bool { a.category == b.category && a.kickers == b.kickers }

    /// "Two pair, kings and eights" style wording for the status line.
    public var name: String {
        let n = ["", "", "twos", "threes", "fours", "fives", "sixes", "sevens", "eights", "nines", "tens", "jacks", "queens", "kings", "aces"]
        let one = ["", "", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "jack", "queen", "king", "ace"]
        switch category {
        case .highCard: return "\(one[kickers[0]]) high"
        case .pair: return "pair of \(n[kickers[0]])"
        case .twoPair: return "two pair, \(n[kickers[0]]) and \(n[kickers[1]])"
        case .threeOfAKind: return "three \(n[kickers[0]])"
        case .straight: return "\(one[kickers[0]])-high straight"
        case .flush: return "\(one[kickers[0]])-high flush"
        case .fullHouse: return "full house, \(n[kickers[0]]) full of \(n[kickers[1]])"
        case .fourOfAKind: return "four \(n[kickers[0]])"
        case .straightFlush: return isRoyal ? "royal flush" : "straight flush"
        }
    }

    public var description: String { cards.map(\.description).joined(separator: " ") + " (\(name))" }
}

public enum Deck {
    public static func fresh() -> [Card] {
        var d: [Card] = []
        for s in Card.Suit.allCases { for r in 1...13 { d.append(Card(r, s)) } }
        return d
    }
    public static func shuffled<G: RandomNumberGenerator>(decks: Int = 1, using rng: inout G) -> [Card] {
        var d: [Card] = []
        for _ in 0..<decks { d += fresh() }
        d.shuffle(using: &rng)
        return d
    }
}

/// One bet's settlement: credits handed back, stake included (0 = lost, stake = push).
public struct BetOutcome: Sendable, Equatable {
    public let bet: String
    public let stake: Int
    public let returned: Int
    public init(_ bet: String, stake: Int, returned: Int) { self.bet = bet; self.stake = stake; self.returned = returned }
}

/// A fast comparable score for the best five of 5–7 cards (bigger is better): category in the top
/// bits, then up to five kicker ranks. Orders hands exactly as `PokerHand.best` does; used by the bots'
/// simulations, where `PokerHand.best` would be far too slow.
public enum FastRank {
    @inline(__always)
    public static func score(_ cards: [Card]) -> Int {
        var counts = [Int](repeating: 0, count: 15)
        var suitMask = [Int](repeating: 0, count: 4)
        var suitCount = [Int](repeating: 0, count: 4)
        var mask = 0
        for c in cards {
            let v = c.rank == 1 ? 14 : c.rank
            counts[v] += 1
            mask |= 1 << v
            suitMask[c.suit.rawValue] |= 1 << v
            suitCount[c.suit.rawValue] += 1
        }
        func straightTop(_ m: Int) -> Int {
            let m = m | ((m >> 14) & 1) << 1          // ace also plays low
            var v = 14
            while v >= 5 {
                let run = 0b11111 << (v - 4)
                if m & run == run { return v }
                v -= 1
            }
            return 0
        }
        func pack(_ cat: Int, _ k: [Int]) -> Int {
            var s = cat
            for i in 0..<5 { s = s << 4 | (i < k.count ? k[i] : 0) }
            return s
        }
        func top(_ m: Int, _ n: Int, except: Set<Int> = []) -> [Int] {
            var out: [Int] = []
            var v = 14
            while v >= 2 && out.count < n {
                if m & (1 << v) != 0 && !except.contains(v) { out.append(v) }
                v -= 1
            }
            return out
        }
        if let fs = (0..<4).first(where: { suitCount[$0] >= 5 }) {
            let sf = straightTop(suitMask[fs])
            if sf > 0 { return pack(8, [sf]) }
        }
        var quads = 0, trips: [Int] = [], pairs: [Int] = []
        var v = 14
        while v >= 2 {
            switch counts[v] {
            case 4: quads = v
            case 3: trips.append(v)
            case 2: pairs.append(v)
            default: break
            }
            v -= 1
        }
        if quads > 0 { return pack(7, [quads] + top(mask, 1, except: [quads])) }
        if let t = trips.first, let p = (trips.dropFirst() + pairs).max() { return pack(6, [t, p]) }
        if let fs = (0..<4).first(where: { suitCount[$0] >= 5 }) { return pack(5, top(suitMask[fs], 5)) }
        let st = straightTop(mask)
        if st > 0 { return pack(4, [st]) }
        if let t = trips.first { return pack(3, [t] + top(mask, 2, except: [t])) }
        if pairs.count >= 2 { return pack(2, [pairs[0], pairs[1]] + top(mask, 1, except: [pairs[0], pairs[1]])) }
        if let p = pairs.first { return pack(1, [p] + top(mask, 3, except: [p])) }
        return pack(0, top(mask, 5))
    }
}
