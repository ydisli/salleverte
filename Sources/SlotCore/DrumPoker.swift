import Foundation

/// A card printed on a drum. rank 1 (ace) … 13 (king); suit 0 spades, 1 hearts, 2 diamonds, 3 clubs.
public struct DrumCard: Hashable, Sendable {
    public let rank: Int
    public let suit: Int
    public init(rank: Int, suit: Int) { self.rank = rank; self.suit = suit }
}

/// "Five Card Drum": the 1890s poker machine. Pure logic: no rendering.
///
/// Five mechanical drums carry ten cards each. The player pulls and all five spin; any of them may
/// then be held and the others spun once more (a drum can stop on the card it left). The final hand,
/// one card per drum, is paid by the glass. Every stop is equally likely, so there are 10^5 hands.
///
/// - 50 of the 52 cards are on the drums, each on exactly one. The ten of spades and the jack of
///   hearts are missing, the usual two on these machines: without them only diamonds and clubs can
///   make a royal flush.
/// - The cards are spread so that every kind of hand can come up: the four cards of a rank are
///   always on different drums, no drum has a rank twice, and every five-card run of a suit is on
///   five different drums, except the runs through the two missing cards, the low run
///   (A 2 3 4 5) in diamonds and clubs, and the royals in spades and hearts.
/// - One to five coins, every coin paid alike. Pays per coin: royal flush 100, straight flush 30, four
///   of a kind 10, full house 6, flush 5, straight 4, three of a kind 2, two pair 1, a pair of kings
///   or aces 1. Pairs come far more often than from a shuffled deck, so they pay less than usual.
/// - Return with best play 96.54 %, exact over all hands and all 32 ways to hold (`returnToPlayer`);
///   about 43 % of games then end on a paying hand.
public enum DrumPoker {
    public static let maxCoins = 5
    public static let stopsPerDrum = 10

    private static func c(_ rank: Int, _ suit: Int) -> DrumCard { DrumCard(rank: rank, suit: suit) }

    /// The printed drums, top to bottom as they pass the window.
    public static let drums: [[DrumCard]] = [
        [c(6, 3), c(12, 0), c(9, 2), c(11, 3), c(5, 1), c(1, 2), c(7, 0), c(4, 2), c(10, 1), c(2, 0)],
        [c(12, 1), c(3, 2), c(9, 3), c(2, 1), c(8, 2), c(1, 3), c(7, 1), c(5, 0), c(13, 2), c(4, 3)],
        [c(6, 0), c(4, 1), c(13, 3), c(11, 0), c(5, 2), c(8, 3), c(1, 0), c(9, 1), c(3, 3), c(10, 2)],
        [c(5, 3), c(3, 0), c(10, 3), c(2, 2), c(8, 0), c(12, 2), c(6, 1), c(13, 0), c(7, 2), c(1, 1)],
        [c(7, 3), c(4, 0), c(6, 2), c(2, 3), c(13, 1), c(9, 0), c(12, 3), c(8, 1), c(11, 2), c(3, 1)],
    ]

    /// The glass, best hand first: what each hand pays per coin.
    public static let paytable: [(name: String, perCoin: Int)] = [
        ("Royal flush", 100), ("Straight flush", 30), ("Four of a kind", 10), ("Full house", 6), ("Flush", 5),
        ("Straight", 4), ("Three of a kind", 2), ("Two pair", 1), ("Pair of kings or aces", 1),
    ]

    // MARK: playing

    /// The authoritative first pull: one uniformly random stop per drum, decided before the drums move.
    public static func firstSpin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        drums.map { _ in Int.random(in: 0..<stopsPerDrum, using: &rng) }
    }

    /// The second pull: held drums stay, every other drum gets a fresh uniformly random stop.
    public static func respin<G: RandomNumberGenerator>(stops: [Int], held: [Bool], using rng: inout G) -> [Int] {
        precondition(stops.count == 5 && held.count == 5)
        return (0..<5).map { held[$0] ? stops[$0] : Int.random(in: 0..<stopsPerDrum, using: &rng) }
    }

    /// The five cards showing for the given stops.
    public static func hand(stops: [Int]) -> [DrumCard] { (0..<5).map { drums[$0][stops[$0]] } }

    /// What the hand pays: the row of `paytable`, its name and the total coins won; nil = nothing.
    public static func evaluate(stops: [Int], coins: Int) -> (line: Int, name: String, coins: Int)? {
        precondition((1...maxCoins).contains(coins))
        guard let l = line(hand(stops: stops)) else { return nil }
        return (l, paytable[l].name, paytable[l].perCoin * coins)
    }

    /// The row of `paytable` a hand of five different cards makes; nil = nothing. Aces play high or low in straights.
    static func line(_ hand: [DrumCard]) -> Int? {
        var counts = [Int](repeating: 0, count: 14)
        for c in hand { counts[c.rank] += 1 }
        let ranks = hand.map(\.rank).sorted()
        let flush = hand.allSatisfy { $0.suit == hand[0].suit }
        switch counts.filter({ $0 > 0 }).count {
        case 5:
            let royal = ranks == [1, 10, 11, 12, 13]
            let straight = royal || ranks[4] - ranks[0] == 4
            if straight && flush { return royal ? 0 : 1 }
            return flush ? 4 : straight ? 5 : nil
        case 4: return counts[1] == 2 || counts[13] == 2 ? 8 : nil
        case 3: return counts.contains(3) ? 6 : 7
        default: return counts.contains(4) ? 2 : 3
        }
    }

    // MARK: best play

    /// Coins won per coin, summed over the drums still to spin: index Σ digit(d) × 11^d, the digit
    /// being the stop of a held drum or 10 for a drum that spins. Built once, on first use.
    private static let sums: [Int] = {
        let size = 161_051   // 11^5
        var t = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var stops: [Int] = [], x = i
            for _ in 0..<5 { stops.append(x % 11); x /= 11 }
            if !stops.contains(10), let l = line(hand(stops: stops)) { t[i] = paytable[l].perCoin }
        }
        var place = 1
        for _ in 0..<5 {
            for i in 0..<size where (i / place) % 11 == 10 {
                t[i] = (1...10).reduce(0) { $0 + t[i - $1 * place] }
            }
            place *= 11
        }
        return t
    }()

    /// Expected coins won per coin for a hold pattern (bit d set = drum d held).
    @inline(__always)
    private static func expected(_ stops: [Int], _ hold: Int) -> Double {
        var i = 0, place = 1, ways = 1
        for d in 0..<5 {
            if hold & (1 << d) != 0 { i += stops[d] * place } else { i += 10 * place; ways *= 10 }
            place *= 11
        }
        return Double(sums[i]) / Double(ways)
    }

    private static func best(_ stops: [Int]) -> (hold: Int, value: Double) {
        var b = (hold: 0, value: expected(stops, 0))
        for h in 1..<32 {
            let v = expected(stops, h)
            if v > b.value + 1e-12 || (v > b.value - 1e-12 && h.nonzeroBitCount > b.hold.nonzeroBitCount) { b = (h, v) }
        }
        return b
    }

    /// The hold with the highest expected win, over all 32, and that expectation in coins. Exact. Ties
    /// go to holding more drums. Used for the hint.
    public static func bestHold(stops: [Int], coins: Int) -> (held: [Bool], expected: Double) {
        precondition(stops.count == 5 && (1...maxCoins).contains(coins))
        let b = best(stops)
        return ((0..<5).map { b.hold & (1 << $0) != 0 }, b.value * Double(coins))
    }

    private static let bestReturn: Double = {
        var total = 0.0
        for n in 0..<100_000 { total += best([n % 10, n / 10 % 10, n / 100 % 10, n / 1000 % 10, n / 10_000]).value }
        return total / 100_000
    }()

    /// Exact long-run return per coin with best play, over all 10^5 first hands and 32 holds. The
    /// same for any number of coins.
    public static func returnToPlayer(coins: Int) -> Double {
        precondition((1...maxCoins).contains(coins))
        return bestReturn
    }
}
