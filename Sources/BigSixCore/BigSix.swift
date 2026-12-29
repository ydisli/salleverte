import Foundation

/// The Big Six money wheel. Pure logic: no rendering.
///
/// A vertical wheel of 54 equal segments: 23 × $1, 15 × $2, 8 × $5, 4 × $10, 2 × $20, one joker and
/// one logo. The player bets on a symbol; when the clapper stops on a segment showing that symbol the
/// bet pays its face value to 1 ($1 1:1, $2 2:1, $5 5:1, $10 10:1, $20 20:1, joker and logo 45:1),
/// otherwise it loses. Every segment is equally likely.
public enum BigSixSymbol: Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case one, two, five, ten, twenty, joker, logo

    /// Winnings per unit staked (to 1).
    public var pays: Int {
        switch self {
        case .one: return 1
        case .two: return 2
        case .five: return 5
        case .ten: return 10
        case .twenty: return 20
        case .joker, .logo: return 45
        }
    }

    public var description: String {
        switch self {
        case .one: return "$1"
        case .two: return "$2"
        case .five: return "$5"
        case .ten: return "$10"
        case .twenty: return "$20"
        case .joker: return "Joker"
        case .logo: return "Logo"
        }
    }
}

public enum BigSix {
    public static let tableMax = 5_000

    /// The wheel's segments clockwise from the top: 23×1, 15×2, 8×5, 4×10, 2×20, 1 joker, 1 logo,
    /// interleaved like a real wheel: the joker at the top (0) and the logo opposite it (27), the two
    /// $20s opposite each other (13, 40), the $10s and $5s spaced evenly round the wheel, and no two
    /// identical segments other than $1 next to each other.
    public static let segments: [BigSixSymbol] = [
        .joker, .one, .two, .five, .one, .two, .one, .ten, .one, .two,
        .five, .one, .two, .twenty, .one, .one, .two, .five, .one, .two,
        .ten, .one, .one, .two, .five, .one, .two, .logo, .one, .one,
        .five, .two, .one, .one, .ten, .two, .one, .five, .two, .one,
        .twenty, .two, .one, .one, .five, .two, .one, .ten, .one, .two,
        .one, .five, .two, .one,
    ]

    /// How many segments show the symbol.
    public static func count(_ s: BigSixSymbol) -> Int { segments.filter { $0 == s }.count }

    /// The authoritative outcome: a uniformly random segment index, decided before the wheel moves.
    public static func spin<G: RandomNumberGenerator>(using rng: inout G) -> Int {
        Int.random(in: 0..<segments.count, using: &rng)
    }

    /// Credits handed back: stake × (1 + pays) if the segment shows the bet's symbol, else 0.
    public static func returned(_ bet: BigSixSymbol, stake: Int, segment: Int) -> Int {
        segments[segment] == bet ? stake * (1 + bet.pays) : 0
    }

    /// Exact expected return per unit staked: count × (1 + pays) / 54.
    public static func returnToPlayer(_ bet: BigSixSymbol) -> Double {
        Double(count(bet) * (1 + bet.pays)) / Double(segments.count)
    }
}
