import BlackjackCore

/// Dragon Tiger, the two-card cousin of baccarat. Eight decks; one card to Dragon, one to Tiger, both
/// face up; the higher card wins (ace low 1, king high 13, suits don't rank).
/// - Dragon / Tiger pay 1:1. On a tie they lose half the stake.
/// - Tie pays 8:1. Suited tie (same rank and suit) pays 50:1.
/// - Big / Small on each side: Dragon Big wins on 8 to K, Dragon Small on A to 6; a 7 loses both.
///   Pays 1:1. (Same for Tiger.)
public enum DragonTigerBet: String, Hashable, CaseIterable, Sendable {
    case dragon, tiger, tie, suitedTie

    public var pays: Int {
        switch self {
        case .dragon, .tiger: 1
        case .tie: 8
        case .suitedTie: 50
        }
    }
}

public struct DragonTigerCoup: Sendable {
    public let dragon: Card, tiger: Card
    public init(dragon: Card, tiger: Card) { self.dragon = dragon; self.tiger = tiger }

    public enum Winner: Sendable { case dragon, tiger, tie }
    public var winner: Winner { dragon.rank > tiger.rank ? .dragon : dragon.rank < tiger.rank ? .tiger : .tie }
    public var suitedTie: Bool { dragon.rank == tiger.rank && dragon.suit == tiger.suit }

    /// Credits handed back for a stake on `bet`, stake included.
    public func returned(_ bet: DragonTigerBet, stake: Int) -> Int {
        switch bet {
        case .dragon: return winner == .dragon ? stake * 2 : winner == .tie ? stake / 2 : 0
        case .tiger: return winner == .tiger ? stake * 2 : winner == .tie ? stake / 2 : 0
        case .tie: return winner == .tie ? stake * 9 : 0
        case .suitedTie: return suitedTie ? stake * 51 : 0
        }
    }

    /// Exact expected return per credit with an infinite shoe approximated by 8 decks drawn without
    /// replacement for the second card.
    public static func expectedReturn(_ bet: DragonTigerBet, decks: Int = 8) -> Double {
        let n = Double(52 * decks)
        let sameRank = Double(4 * decks - 1) / (n - 1)
        let sameCard = Double(decks - 1) / (n - 1)
        let higher = (1 - sameRank) / 2
        switch bet {
        case .dragon, .tiger: return higher * 2 + sameRank * 0.5
        case .tie: return sameRank * 9
        case .suitedTie: return sameCard * 51
        }
    }
}
