import Foundation
import BlackjackCore

/// Jacks or Better video poker, full-pay 9/6 table. Pure logic: no rendering.
///
/// - One 52-card deck, shuffled for every hand. Five cards are dealt; the player holds any of them
///   and the rest are replaced once from the same deck. The final hand is paid by the table below.
/// - 1 to 5 coins. Pays per coin: royal flush 250 (4000 in total at 5 coins), straight flush 50,
///   four of a kind 25, full house 9, flush 6, straight 4, three of a kind 3, two pair 2,
///   a pair of jacks, queens, kings or aces 1. A pays-1 hand returns the coins played (an even push).
/// - Aces play high or low in straights (A-2-3-4-5 and 10-J-Q-K-A), never wrapping (Q-K-A-2-3 is nothing).
/// - Optimal play returns about 99.54 %.
public enum PokerHand: Int, CaseIterable, Sendable, CustomStringConvertible {
    case royalFlush, straightFlush, fourOfAKind, fullHouse, flush, straight, threeOfAKind, twoPair, jacksOrBetter, nothing

    public var description: String {
        switch self {
        case .royalFlush: return "Royal flush"
        case .straightFlush: return "Straight flush"
        case .fourOfAKind: return "Four of a kind"
        case .fullHouse: return "Full house"
        case .flush: return "Flush"
        case .straight: return "Straight"
        case .threeOfAKind: return "Three of a kind"
        case .twoPair: return "Two pair"
        case .jacksOrBetter: return "Jacks or better"
        case .nothing: return "Nothing"
        }
    }
}

/// A card a video poker machine can deal: one of the 52, or the joker of Joker Poker.
public enum VPCard: Hashable, Sendable, CustomStringConvertible {
    case card(Card)
    case joker

    /// The ordinary card, or nil for the joker.
    public var card: Card? { if case .card(let c) = self { c } else { nil } }
    public var isJoker: Bool { self == .joker }
    public var description: String { card?.description ?? "Joker" }

    // Index for the fast evaluation: rank 0 (ace) … 12 (king), the joker 13.
    static let jokerRank = 13
    var rankIndex: Int { card.map { $0.rank - 1 } ?? Self.jokerRank }
    var suitIndex: Int { card?.suit.rawValue ?? -1 }
}

/// The pay tables the machine offers. Each names its pay lines best first; `line(...)` classifies a
/// final hand into one of them (or `lines.count` for no win).
public enum VideoPokerGame: String, CaseIterable, Sendable {
    case jacksOrBetter, bonusPoker, doubleDoubleBonus, deucesWild
    /// Kings or better, 53 cards: one joker, wild. The 18 / 7 / 5 table (four of a kind, full house,
    /// flush) returns 98.94 %; the full-pay 20 / 7 / 5 would return 100.65 %.
    case jokerPoker

    public var title: String {
        switch self {
        case .jacksOrBetter: "Jacks or Better"
        case .bonusPoker: "Bonus Poker"
        case .doubleDoubleBonus: "Double Double Bonus"
        case .deucesWild: "Deuces Wild"
        case .jokerPoker: "Joker Poker"
        }
    }
    /// How players name the pay table.
    public var tableName: String {
        switch self {
        case .jacksOrBetter: "9 / 6"
        case .bonusPoker: "8 / 5"
        case .doubleDoubleBonus: "9 / 6"
        case .deucesWild: "NOT SO UGLY DUCKS"
        case .jokerPoker: "18 / 7 / 5"
        }
    }
    /// The return with perfect play at five coins, in percent. The tests work each one out exactly over every deal and hold.
    public var returnPercent: Double {
        switch self {
        case .jacksOrBetter: 99.54
        case .bonusPoker: 99.17
        case .doubleDoubleBonus: 98.98
        case .deucesWild: 99.73
        case .jokerPoker: 98.94
        }
    }
    public var lines: [String] {
        switch self {
        case .jacksOrBetter: ["Royal flush", "Straight flush", "Four of a kind", "Full house", "Flush", "Straight", "Three of a kind", "Two pair", "Jacks or better"]
        case .bonusPoker: ["Royal flush", "Straight flush", "Four aces", "Four 2s 3s 4s", "Four 5s thru kings", "Full house", "Flush", "Straight",
                           "Three of a kind", "Two pair", "Jacks or better"]
        case .doubleDoubleBonus: ["Royal flush", "Straight flush", "Four aces + 2, 3, 4", "Four 2s 3s 4s + A–4", "Four aces", "Four 2s 3s 4s",
                                  "Four 5s thru kings", "Full house", "Flush", "Straight", "Three of a kind", "Two pair", "Jacks or better"]
        case .deucesWild: ["Natural royal", "Four deuces", "Wild royal", "Five of a kind", "Straight flush", "Four of a kind", "Full house",
                           "Flush", "Straight", "Three of a kind"]
        case .jokerPoker: ["Natural royal", "Five of a kind", "Wild royal", "Straight flush", "Four of a kind", "Full house", "Flush",
                           "Straight", "Three of a kind", "Two pair", "Kings or better"]
        }
    }
    /// Pay per coin for 1–4 coins, line by line; the top line pays 4,000 at five coins.
    public var perCoin: [Int] {
        switch self {
        case .jacksOrBetter: [250, 50, 25, 9, 6, 4, 3, 2, 1]
        case .bonusPoker: [250, 50, 80, 40, 25, 8, 5, 4, 3, 2, 1]
        case .doubleDoubleBonus: [250, 50, 400, 160, 160, 80, 50, 9, 6, 4, 3, 1, 1]
        case .deucesWild: [250, 200, 25, 16, 10, 4, 4, 3, 2, 1]
        case .jokerPoker: [250, 200, 100, 50, 18, 7, 5, 3, 2, 1, 1]
        }
    }
    public var wildDeuces: Bool { self == .deucesWild }
    /// One joker is shuffled in with the 52 cards.
    public var hasJoker: Bool { self == .jokerPoker }
    /// The deck this game deals from, in order.
    public var deck: [VPCard] {
        Card.Suit.allCases.flatMap { s in (1...13).map { .card(Card($0, s)) } } + (hasJoker ? [.joker] : [])
    }
    /// Rank index of the wild card (none: -1).
    var wildRank: Int { wildDeuces ? 1 : hasJoker ? VPCard.jokerRank : -1 }

    public func pays(line: Int, coins: Int) -> Int {
        guard line < lines.count else { return 0 }
        if line == 0 && coins == VideoPoker.maxCoins { return 4000 }
        return perCoin[line] * coins
    }

    /// The pay line for a final hand from its rank counts (4 bits per rank, ace = 0, the joker 13), rank
    /// mask and flush flag (with wild cards: whether the cards that aren't wild share a suit).
    @inline(__always)
    public func line(counts: UInt64, mask: UInt16, flush: Bool) -> Int {
        switch self {
        case .jacksOrBetter:
            return VideoPoker.classify(counts: counts, mask: mask, flush: flush).rawValue
        case .bonusPoker, .doubleDoubleBonus:
            let base = VideoPoker.classify(counts: counts, mask: mask, flush: flush)
            let ddb = self == .doubleDoubleBonus
            switch base {
            case .royalFlush: return 0
            case .straightFlush: return 1
            case .fourOfAKind:
                let quad = ((counts >> 2) & VideoPoker.nibbleLow).trailingZeroBitCount / 4
                if !ddb { return quad == 0 ? 2 : quad <= 3 ? 3 : 4 }
                let kicker = (mask & ~(1 << UInt16(quad))).trailingZeroBitCount
                if quad == 0 { return (1...3).contains(kicker) ? 2 : 4 }
                if quad <= 3 { return kicker <= 3 ? 3 : 5 }
                return 6
            default:
                // full house ... jacks or better, nothing: after the quad lines
                return base.rawValue + (ddb ? 4 : 2)
            }
        case .deucesWild:
            let w = Int((counts >> 4) & 0xF)
            if w == 4 { return 1 }
            if w == 0 {
                switch VideoPoker.classify(counts: counts, mask: mask, flush: flush) {
                case .royalFlush: return 0
                case .straightFlush: return 4
                case .fourOfAKind: return 5
                case .fullHouse: return 6
                case .flush: return 7
                case .straight: return 8
                case .threeOfAKind: return 9
                default: return 10
                }
            }
            let (maxc, distinct, noPairs, royal, fits) = Self.shape(counts & ~(UInt64(0xF) << 4), mask & ~UInt16(1 << 1), wilds: w)
            if flush && noPairs && royal { return 2 }
            if maxc + w >= 5 { return 3 }
            if flush && fits { return 4 }
            if maxc + w >= 4 { return 5 }
            if w == 1 && distinct == 2 { return 6 }
            if flush { return 7 }
            if fits { return 8 }
            if maxc + w >= 3 { return 9 }
            return 10
        case .jokerPoker:
            guard mask & (1 << UInt16(VPCard.jokerRank)) != 0 else {
                switch VideoPoker.classify(counts: counts, mask: mask, flush: flush) {
                case .royalFlush: return 0
                case .straightFlush: return 3
                case .fourOfAKind: return 4
                case .fullHouse: return 5
                case .flush: return 6
                case .straight: return 7
                case .threeOfAKind: return 8
                case .twoPair: return 9
                case .jacksOrBetter: return counts & VideoPoker.acesKings & (VideoPoker.nibbleLow << 1) != 0 ? 10 : 11
                case .nothing: return 11
                }
            }
            // The joker and four others. Two pair can't happen: a pair and the joker are three of a kind.
            let (maxc, distinct, noPairs, royal, fits) = Self.shape(counts & ~(UInt64(0xF) << UInt64(4 * VPCard.jokerRank)),
                                                                    mask & ~(1 << UInt16(VPCard.jokerRank)), wilds: 1)
            if maxc == 4 { return 1 }
            if flush && noPairs && royal { return 2 }
            if flush && fits { return 3 }
            if maxc == 3 { return 4 }
            if distinct == 2 { return 5 }
            if flush { return 6 }
            if fits { return 7 }
            if maxc == 2 { return 8 }
            return counts & VideoPoker.acesKings != 0 ? 10 : 11
        }
    }

    /// What the cards that aren't wild look like: the most of one rank, how many ranks, whether all
    /// differ, whether all are 10 J Q K A, and whether the wild cards can fill them to a straight.
    @inline(__always)
    private static func shape(_ nc: UInt64, _ nm: UInt16, wilds w: Int) -> (maxc: Int, distinct: Int, noPairs: Bool, royal: Bool, fits: Bool) {
        var maxc = 0
        var c = nc
        while c != 0 { maxc = max(maxc, Int(c & 0xF)); c >>= 4 }
        let distinct = nm.nonzeroBitCount
        let noPairs = distinct == 5 - w
        let royal = nm & ~VideoPoker.royalMask == 0
        var fits = false
        if noPairs {
            if royal { fits = true }
            else {
                for start in 0...8 where nm & ~(UInt16(0b11111) << UInt16(start)) == 0 { fits = true; break }
            }
        }
        return (maxc, distinct, noPairs, royal, fits)
    }

    public func evaluate(_ hand: [Card]) -> Int { evaluate(hand.map(VPCard.card)) }

    /// The pay line of a final hand that may hold the joker (`lines.count` = no win).
    public func evaluate(_ hand: [VPCard]) -> Int {
        precondition(hand.count == 5)
        var counts: UInt64 = 0, mask: UInt16 = 0
        var suit = -1, flush = true
        for c in hand {
            let r = c.rankIndex
            counts &+= 1 << UInt64(4 * r)
            mask |= 1 << UInt16(r)
            if r == wildRank { continue }
            if suit < 0 { suit = c.suitIndex } else if suit != c.suitIndex { flush = false }
        }
        return line(counts: counts, mask: mask, flush: flush)
    }

    /// The hand with the joker replaced by the card it plays as: the best-paying one, preferring a card
    /// not already in the hand. A hand without a joker comes back as it is.
    public func standIn(_ hand: [VPCard]) -> [Card] {
        guard let j = hand.firstIndex(of: .joker) else { return hand.compactMap(\.card) }
        var best: (line: Int, taken: Bool, card: Card)?
        for r in [1, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2] {
            for s in Card.Suit.allCases {
                let c = Card(r, s), taken = hand.contains(.card(c))
                var h = hand
                h[j] = .card(c)
                // Five of a kind is the one hand only a repeated card can show; `classify` has no such
                // hand, so it is spotted by its single rank.
                let l = Set(h.map(\.rankIndex)).count == 1 ? 1 : evaluate(h)
                if best == nil || l < best!.line || (l == best!.line && best!.taken && !taken) { best = (l, taken, c) }
            }
        }
        return hand.map { $0.card ?? best!.card }
    }
}

public enum VideoPoker {
    public static let maxCoins = 5

    /// Pay per coin for 1-4 coins, by `PokerHand.rawValue`.
    static let perCoin = [250, 50, 25, 9, 6, 4, 3, 2, 1, 0]

    /// Credits returned for this hand at `coins` coins (1...5): per-coin pay × coins, except a royal
    /// flush at five coins pays 4000.
    public static func pays(_ h: PokerHand, coins: Int) -> Int {
        precondition((1...maxCoins).contains(coins))
        if h == .royalFlush && coins == maxCoins { return 4000 }
        return perCoin[h.rawValue] * coins
    }

    /// The table printed on the glass, best hand first, one column per coin count (1...5).
    public static let payTable: [(hand: PokerHand, perCoin: [Int])] =
        PokerHand.allCases.filter { $0 != .nothing }.map { h in (h, (1...maxCoins).map { pays(h, coins: $0) }) }

    /// Classifies a five-card hand.
    public static func evaluate(_ hand: [Card]) -> PokerHand {
        precondition(hand.count == 5)
        var counts: UInt64 = 0, mask: UInt16 = 0
        var flush = true
        let s0 = hand[0].suit
        for c in hand {
            let r = c.rank - 1
            counts &+= 1 << UInt64(4 * r)
            mask |= 1 << UInt16(r)
            flush = flush && c.suit == s0
        }
        return classify(counts: counts, mask: mask, flush: flush)
    }

    // MARK: fast evaluation
    //
    // Ranks are indexed 0 (ace) ... 12 (king). `counts` holds a 4-bit count per rank, `mask` a bit per
    // rank present.

    static let royalMask: UInt16 = 0b1_1110_0000_0001            // 10 J Q K A
    static let nibbleLow: UInt64 = 0x1_1111_1111_1111            // bit 0 of each of the 13 nibbles
    static let acesKings: UInt64 = (0xF << 0) | (0xF << 48)
    static let highNibbles: UInt64 = (0xF << 0) | (0xF << 40) | (0xF << 44) | (0xF << 48)   // A, J, Q, K

    @inline(__always)
    static func classify(counts: UInt64, mask: UInt16, flush: Bool) -> PokerHand {
        switch mask.nonzeroBitCount {
        case 5:
            let straight: Bool
            if mask == royalMask { straight = true }
            else { straight = (mask >> UInt16(mask.trailingZeroBitCount)) == 0b11111 }
            if straight && flush { return mask == royalMask ? .royalFlush : .straightFlush }
            if flush { return .flush }
            if straight { return .straight }
            return .nothing
        case 4:
            // One pair: count 2 has bit 1 set.
            return (counts >> 1) & nibbleLow & highNibbles != 0 ? .jacksOrBetter : .nothing
        case 3:
            // Trips (a nibble of 3 has bits 0 and 1) or two pair.
            return counts & (counts >> 1) & nibbleLow != 0 ? .threeOfAKind : .twoPair
        default:
            // Two ranks: quads (a nibble of 4 has bit 2) or a full house.
            return (counts >> 2) & nibbleLow != 0 ? .fourOfAKind : .fullHouse
        }
    }

    /// Expected credits returned for each of the 32 hold patterns (bit i set = hold card i), by full
    /// enumeration of the draws from the 47 unseen cards (48 with a joker in the deck).
    public static func holdValues(_ hand: [Card], coins: Int, game: VideoPokerGame = .jacksOrBetter) -> [Double] {
        holdValues(hand.map(VPCard.card), coins: coins, game: game)
    }

    /// The same for a hand that may hold the joker.
    public static func holdValues(_ hand: [VPCard], coins: Int, game: VideoPokerGame) -> [Double] {
        precondition(hand.count == 5 && Set(hand).count == 5)
        let pay = (0...game.lines.count).map { Double(game.pays(line: $0, coins: coins)) }
        let wildRank = game.wildRank, wild = UInt64(bitPattern: Int64(wildRank))
        let dealt = Set(hand)
        let rest = game.deck.filter { !dealt.contains($0) }
        let restRank = rest.map { UInt64($0.rankIndex) }, restSuit = rest.map(\.suitIndex)
        let n = rest.count   // 47, or 48 with the joker's deck

        var values = [Double](repeating: 0, count: 32)
        for hold in 0..<32 {
            var counts: UInt64 = 0, mask: UInt16 = 0
            var suit = -1, flush = true
            var k = 0
            for i in 0..<5 where hold & (1 << i) != 0 {
                let r = hand[i].rankIndex
                counts &+= 1 << UInt64(4 * r); mask |= 1 << UInt16(r)
                k += 1
                if r == wildRank { continue }
                if suit < 0 { suit = hand[i].suitIndex } else if suit != hand[i].suitIndex { flush = false }
            }
            var tally = [Int](repeating: 0, count: game.lines.count + 1)
            var total = 0
            restRank.withUnsafeBufferPointer { rr in
                restSuit.withUnsafeBufferPointer { rs in
                    tally.withUnsafeMutableBufferPointer { t in
                        func go(_ start: Int, _ left: Int, _ counts: UInt64, _ mask: UInt16, _ suit: Int, _ flush: Bool) {
                            if left == 0 {
                                t[game.line(counts: counts, mask: mask, flush: flush)] += 1
                                total += 1
                                return
                            }
                            var j = start
                            while j <= n - left {
                                let s = rs[j]
                                let isWild = rr[j] == wild
                                let f = flush && (isWild || suit < 0 || suit == s)
                                go(j + 1, left - 1, counts &+ (1 << (4 &* rr[j])), mask | (1 << UInt16(rr[j])), isWild ? suit : (suit < 0 ? s : suit), f)
                                j += 1
                            }
                        }
                        go(0, 5 - k, counts, mask, suit, flush)
                    }
                }
            }
            var ev = 0.0
            for h in 0..<tally.count { ev += Double(tally[h]) * pay[h] }
            values[hold] = ev / Double(total)
        }
        return values
    }

    /// The hold pattern with the highest expected return at `coins` coins, over all 32 hold patterns
    /// with full enumeration of the draws from the unseen cards. Ties go to the pattern holding
    /// more cards (then the lower bit pattern). Used for the hint button.
    public static func bestHold(_ hand: [Card], coins: Int, game: VideoPokerGame = .jacksOrBetter) -> [Bool] {
        bestHold(hand.map(VPCard.card), coins: coins, game: game)
    }

    /// The same for a hand that may hold the joker.
    public static func bestHold(_ hand: [VPCard], coins: Int, game: VideoPokerGame) -> [Bool] {
        let values = holdValues(hand, coins: coins, game: game)
        var best = 0
        for h in 1..<32 {
            let better = values[h] > values[best] + 1e-9
            let tie = abs(values[h] - values[best]) <= 1e-9 && h.nonzeroBitCount > best.nonzeroBitCount
            if better || tie { best = h }
        }
        return (0..<5).map { best & (1 << $0) != 0 }
    }
}

/// One hand of video poker: deal, hold, draw.
public struct VideoPokerRound: Sendable {
    public let coins: Int
    public let game: VideoPokerGame
    /// The five cards as dealt, the joker included. Draw these.
    public private(set) var cards: [VPCard] { didSet { hand = game.standIn(cards) } }
    /// The five cards as ordinary cards: a joker shows as the card it plays as (`VideoPokerGame.standIn`),
    /// which may repeat one in the hand. The same as `cards` in every game without a joker.
    public private(set) var hand: [Card]
    /// Which cards to keep on the draw. Changes after the draw have no effect.
    public var held: [Bool] = Array(repeating: false, count: 5)
    public private(set) var drawn = false
    private let deck: [VPCard]
    private var next = 5

    /// Shuffles the game's deck (52 cards, 53 with the joker) and deals five.
    public init<G: RandomNumberGenerator>(coins: Int, game: VideoPokerGame = .jacksOrBetter, using rng: inout G) {
        self.init(coins: coins, game: game, stackedCards: game.deck.shuffled(using: &rng))
    }

    /// Deals from exactly this deck order: the first five cards are the hand, replacements follow in order.
    public init(coins: Int, game: VideoPokerGame = .jacksOrBetter, stacked deck: [Card]) {
        self.init(coins: coins, game: game, stackedCards: deck.map(VPCard.card))
    }

    /// The same for a deck order that may hold the joker.
    public init(coins: Int, game: VideoPokerGame, stackedCards deck: [VPCard]) {
        precondition((1...VideoPoker.maxCoins).contains(coins))
        precondition(deck.count >= 5)
        self.coins = coins
        self.game = game
        self.deck = deck
        cards = Array(deck.prefix(5))
        hand = game.standIn(cards)
    }

    /// Replaces every card not held, left to right, with the next cards from the deck. Only once.
    public mutating func draw() {
        guard !drawn else { return }
        var c = cards
        for i in 0..<5 where !held[i] {
            precondition(next < deck.count, "deck exhausted")
            c[i] = deck[next]
            next += 1
        }
        cards = c
        drawn = true
    }

    /// The Jacks or Better class of `hand`. For the other games use `line`.
    public var result: PokerHand { VideoPoker.evaluate(hand) }

    /// Credits returned for the current hand at `coins` coins (0 for nothing) on the Jacks or Better
    /// table. Before the draw this is what the dealt hand would pay if every card were held.
    public var payout: Int { VideoPoker.pays(result, coins: coins) }

    /// The hint: the expected-value-maximising hold for the dealt hand.
    public var bestHold: [Bool] { VideoPoker.bestHold(cards, coins: coins, game: game) }

    /// The pay line the hand makes in this round's game (`game.lines.count` = no win).
    public var line: Int { game.evaluate(cards) }
    public var lineName: String? { line < game.lines.count ? game.lines[line] : nil }
    /// Credits returned in this round's game.
    public var gamePayout: Int { game.pays(line: line, coins: coins) }
}

/// "Triple Play": one dealt hand played three times. The held cards stay in all three hands and each
/// hand draws its replacements from its own copy of the 47 cards left, so the three draws are
/// independent and may show the same card. Each hand is paid on its own.
///
/// The bet is 3 × `coins`. Every hand on its own is an ordinary hand of the game, so the return per
/// coin and the best hold are those of the single-hand game: Jacks or Better 9/6, 99.54 %.
public struct MultiHandRound: Sendable {
    public static let handCount = 3
    /// Coins bet on each of the three hands, 1 to 5.
    public let coins: Int
    public let game: VideoPokerGame = .jacksOrBetter
    /// The five cards dealt.
    public let dealt: [Card]
    /// The three hands. Before the draw all three are the dealt hand.
    public private(set) var hands: [[Card]]
    /// Which cards to keep on the draw. Changes after the draw have no effect.
    public var held: [Bool] = Array(repeating: false, count: 5)
    public private(set) var drawn = false
    private let decks: [[Card]]

    /// Shuffles a 52-card deck, deals five, and shuffles three separate copies of the 47 left.
    public init<G: RandomNumberGenerator>(coins: Int, using rng: inout G) {
        let d = VideoPokerGame.jacksOrBetter.deck.compactMap(\.card).shuffled(using: &rng)
        let rest = Array(d.dropFirst(5))
        self.init(coins: coins, dealt: Array(d.prefix(5)), decks: (0..<Self.handCount).map { _ in rest.shuffled(using: &rng) })
    }

    /// Exactly this deal, and for each hand the order its replacements come in (tests and replays).
    public init(coins: Int, dealt: [Card], decks: [[Card]]) {
        precondition((1...VideoPoker.maxCoins).contains(coins))
        precondition(dealt.count == 5 && decks.count == Self.handCount)
        self.coins = coins
        self.dealt = dealt
        self.decks = decks
        hands = Array(repeating: dealt, count: Self.handCount)
    }

    /// Coins bet in all: 3 × `coins`.
    public var bet: Int { Self.handCount * coins }

    /// In each hand, replaces every card not held, left to right, with the next cards of that hand's own deck. Only once.
    public mutating func draw() {
        guard !drawn else { return }
        for h in hands.indices {
            var next = 0
            for i in 0..<5 where !held[i] {
                precondition(next < decks[h].count, "deck exhausted")
                hands[h][i] = decks[h][next]
                next += 1
            }
        }
        drawn = true
    }

    /// The hint: the expected-value-maximising hold for the dealt hand.
    public var bestHold: [Bool] { VideoPoker.bestHold(dealt, coins: coins, game: game) }

    /// The pay line each hand makes (`game.lines.count` = no win).
    public var lines: [Int] { hands.map { game.evaluate($0) } }
    public var lineNames: [String?] { lines.map { $0 < game.lines.count ? game.lines[$0] : nil } }
    /// Credits each hand returns.
    public var payouts: [Int] { lines.map { game.pays(line: $0, coins: coins) } }
    /// Credits returned in all.
    public var totalPayout: Int { payouts.reduce(0, +) }
}
