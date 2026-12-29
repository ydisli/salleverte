import Foundation
import BlackjackCore

/// Three Card Poker, the standard casino game. Pure logic: no rendering.
///
/// - One 52-card deck, shuffled for every round. The player and the dealer get three cards each.
/// - Hand ranks, best first: straight flush, three of a kind, straight, flush, pair, high card.
///   (With three cards a straight is rarer than a flush, so it ranks higher.) Aces play high, or low
///   in A-2-3 only, which is the lowest straight; A-K-Q is the highest. Q-K-A-2 style wrap-arounds
///   are not straights.
/// - Ante / Play: after seeing the cards the player folds (losing the ante) or plays, placing a play
///   bet equal to the ante. The dealer qualifies with queen high or better. Dealer doesn't qualify:
///   ante pays 1:1, play pushes. Dealer qualifies: the higher hand wins; player higher pays ante and
///   play 1:1, dealer higher takes both, equal hands push both.
/// - Ante bonus, paid on a played hand whatever the dealer holds: straight 1:1, three of a kind 4:1,
///   straight flush 5:1 (paid on the ante, added to the ante's settlement).
/// - Pair Plus, settled on the player's hand alone (also when the player folds): pair 1:1, flush 4:1,
///   straight 6:1, three of a kind 30:1, straight flush 40:1. That table returns 97.68 % (edge 2.32 %).
public enum ThreeCardRank: Int, Comparable, Sendable, CustomStringConvertible {
    case highCard, pair, flush, straight, threeOfAKind, straightFlush

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var description: String {
        switch self {
        case .highCard: return "High card"
        case .pair: return "Pair"
        case .flush: return "Flush"
        case .straight: return "Straight"
        case .threeOfAKind: return "Three of a kind"
        case .straightFlush: return "Straight flush"
        }
    }
}

/// Three cards, ranked. Comparison is by hand strength only: two hands are `==` when they tie
/// (e.g. the same ranks in different suits), whatever their suits.
public struct ThreeCardHand: Comparable, Sendable, CustomStringConvertible {
    public let cards: [Card]
    public let rank: ThreeCardRank
    /// Tie-break values, most significant first, aces 14 (an A-2-3 straight counts its top card as 3).
    public let kickers: [Int]

    public init(_ cards: [Card]) {
        precondition(cards.count == 3)
        self.cards = cards
        let v = cards.map { $0.rank == 1 ? 14 : $0.rank }.sorted(by: >)
        let flush = cards[0].suit == cards[1].suit && cards[1].suit == cards[2].suit
        let distinct = v[0] != v[1] && v[1] != v[2]
        var straightTop: Int? = nil
        if distinct {
            if v[0] - v[2] == 2 { straightTop = v[0] }
            else if v == [14, 3, 2] { straightTop = 3 }
        }
        if let top = straightTop {
            rank = flush ? .straightFlush : .straight
            kickers = [top]
        } else if v[0] == v[2] {
            rank = .threeOfAKind
            kickers = [v[0]]
        } else if v[0] == v[1] || v[1] == v[2] {
            rank = .pair
            let pair = v[1], kicker = v[0] == v[1] ? v[2] : v[0]
            kickers = [pair, kicker]
        } else {
            rank = flush ? .flush : .highCard
            kickers = v
        }
    }

    public static func < (a: Self, b: Self) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        return a.kickers.lexicographicallyPrecedes(b.kickers)
    }

    public static func == (a: Self, b: Self) -> Bool { a.rank == b.rank && a.kickers == b.kickers }

    /// Queen high or better.
    public var qualifies: Bool { rank > .highCard || kickers[0] >= 12 }

    public var description: String { cards.map(\.description).joined(separator: " ") + " (\(rank))" }
}

public enum ThreeCardBet: Hashable, CaseIterable, Sendable { case ante, play, pairPlus }

public struct ThreeCardRound: Sendable {
    public static let tableMax = 10_000

    /// Pair Plus winnings per credit, by hand rank (high card loses).
    public static let pairPlusPays: [ThreeCardRank: Int] = [.pair: 1, .flush: 4, .straight: 6, .threeOfAKind: 30, .straightFlush: 40]
    /// Ante bonus winnings per credit of ante, by hand rank, paid on any played hand.
    public static let anteBonusPays: [ThreeCardRank: Int] = [.straight: 1, .threeOfAKind: 4, .straightFlush: 5]

    public let player: ThreeCardHand, dealer: ThreeCardHand
    public let ante: Int, pairPlus: Int
    /// 0 until the player plays (then equal to the ante); stays 0 on a fold.
    public private(set) var play = 0
    public private(set) var folded = false

    /// Shuffles a 52-card deck and deals the player three cards, then the dealer three.
    public init<G: RandomNumberGenerator>(ante: Int, pairPlus: Int, using rng: inout G) {
        var d: [Card] = []
        for s in Card.Suit.allCases { for r in 1...13 { d.append(Card(r, s)) } }
        d.shuffle(using: &rng)
        self.init(ante: ante, pairPlus: pairPlus, stacked: d)
    }

    /// The player gets deck[0..<3], the dealer deck[3..<6].
    public init(ante: Int, pairPlus: Int, stacked deck: [Card]) {
        precondition(deck.count >= 6 && ante >= 0 && pairPlus >= 0 && ante + pairPlus > 0)
        self.ante = ante; self.pairPlus = pairPlus
        player = ThreeCardHand(Array(deck[0..<3]))
        dealer = ThreeCardHand(Array(deck[3..<6]))
    }

    /// The player has played or folded.
    public var isDecided: Bool { play > 0 || folded }

    /// Places the play bet, equal to the ante.
    public mutating func playHand() {
        precondition(!isDecided && ante > 0)
        play = ante
    }

    public mutating func fold() {
        precondition(!isDecided)
        folded = true
    }

    /// Queen high or better.
    public var dealerQualifies: Bool { dealer.qualifies }

    /// Ante bonus winnings for a played hand (0 otherwise).
    public var anteBonus: Int { play > 0 ? ante * (Self.anteBonusPays[player.rank] ?? 0) : 0 }

    public struct Outcome: Sendable, Equatable {
        public let bet: ThreeCardBet
        public let stake: Int
        /// Credits handed back to the player, stake included: 0 = lost, `stake` = push. The ante's
        /// includes any ante bonus (so it can be positive even when the ante itself lost).
        public let returned: Int

        public init(bet: ThreeCardBet, stake: Int, returned: Int) {
            self.bet = bet; self.stake = stake; self.returned = returned
        }
    }

    /// Settles every bet with a stake, in order ante, play, pair plus. Call after `playHand()` or
    /// `fold()`. A pair plus bet alone (no ante) can be settled straight away.
    public func settle() -> [Outcome] {
        var out: [Outcome] = []
        if ante > 0 {
            precondition(isDecided, "play or fold first")
            if folded {
                out.append(Outcome(bet: .ante, stake: ante, returned: 0))
            } else {
                let anteBack: Int, playBack: Int
                if !dealerQualifies {
                    anteBack = 2 * ante; playBack = play
                } else if player > dealer {
                    anteBack = 2 * ante; playBack = 2 * play
                } else if player < dealer {
                    anteBack = 0; playBack = 0
                } else {
                    anteBack = ante; playBack = play
                }
                out.append(Outcome(bet: .ante, stake: ante, returned: anteBack + anteBonus))
                out.append(Outcome(bet: .play, stake: play, returned: playBack))
            }
        }
        if pairPlus > 0 {
            let m = Self.pairPlusPays[player.rank]
            out.append(Outcome(bet: .pairPlus, stake: pairPlus, returned: m.map { pairPlus * ($0 + 1) } ?? 0))
        }
        return out
    }
}
