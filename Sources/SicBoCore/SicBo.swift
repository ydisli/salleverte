import Foundation

/// A Sic Bo bet, with the Macau pay table. Pure logic: no rendering.
///
/// Three fair dice are thrown; every bet is settled on that one throw.
/// - Small (total 4–10) and Big (total 11–17) pay 1:1 and lose on any triple.
///   Odd and Even (the total) pay 1:1 and also lose on any triple.
/// - Total 4…17 (triples count towards the total): 4/17 pay 60:1, 5/16 30:1, 6/15 17:1, 7/14 12:1,
///   8/13 8:1, 9/12 6:1, 10/11 6:1.
/// - Any triple 30:1. A specific triple (1…6) 180:1.
/// - Double n: at least two dice show n (a triple of n counts), 10:1.
/// - Combination a–b (two different faces, a < b): both faces show, 5:1.
/// - Single n: pays 1:1 if n shows on one die, 2:1 on two dice, 3:1 on all three.
/// Stakes are returned with the winnings; losing bets are taken.
public enum SicBoBet: Hashable, Sendable, CustomStringConvertible {
    case small, big, odd, even
    case total(Int)
    case anyTriple
    case triple(Int)
    case double(Int)
    case combination(Int, Int)
    case single(Int)

    /// Every distinct bet on the layout (52): small, big, odd, even, totals 4…17, any triple,
    /// the six specific triples, the six doubles, the 15 combinations (a < b) and the six singles.
    public static let all: [SicBoBet] = {
        var out: [SicBoBet] = [.small, .big, .odd, .even]
        out += (4...17).map { .total($0) }
        out.append(.anyTriple)
        out += (1...6).map { .triple($0) }
        out += (1...6).map { .double($0) }
        for a in 1...5 { for b in (a + 1)...6 { out.append(.combination(a, b)) } }
        out += (1...6).map { .single($0) }
        return out
    }()

    /// False for bets that aren't on the layout (total 3, triple 7, combination 4–4, ...).
    public var isValid: Bool {
        let faces = 1...6
        switch self {
        case .small, .big, .odd, .even, .anyTriple: return true
        case .total(let t): return (4...17).contains(t)
        case .triple(let n), .double(let n), .single(let n): return faces.contains(n)
        case .combination(let a, let b): return faces.contains(a) && faces.contains(b) && a < b
        }
    }

    public var description: String {
        switch self {
        case .small: return "Small"
        case .big: return "Big"
        case .odd: return "Odd"
        case .even: return "Even"
        case .total(let t): return "Total \(t)"
        case .anyTriple: return "Any triple"
        case .triple(let n): return "Triple \(n)"
        case .double(let n): return "Double \(n)"
        case .combination(let a, let b): return "Combination \(a)-\(b)"
        case .single(let n): return "Single \(n)"
        }
    }

    /// The odds as printed on the layout, e.g. "1:1", "60:1"; "1-3:1" for singles.
    public var oddsText: String {
        switch self {
        case .small, .big, .odd, .even: return "1:1"
        case .total(let t): return "\(SicBo.totalPays(t)):1"
        case .anyTriple: return "30:1"
        case .triple: return "180:1"
        case .double: return "10:1"
        case .combination: return "5:1"
        case .single: return "1-3:1"
        }
    }
}

public enum SicBo {
    public static let tableMax = 10_000

    /// Profit for a winning total bet (60, 30, 17, 12, 8, 6, 6, symmetric about 10.5); 0 off the layout.
    public static func totalPays(_ t: Int) -> Int {
        switch t {
        case 4, 17: return 60
        case 5, 16: return 30
        case 6, 15: return 17
        case 7, 14: return 12
        case 8, 13: return 8
        case 9, 12, 10, 11: return 6
        default: return 0
        }
    }

    /// Profit multiple for a winning bet (e.g. 1 for 1:1), nil if it loses. dice: three values 1…6.
    public static func profit(_ bet: SicBoBet, dice: [Int]) -> Int? {
        precondition(dice.count == 3 && dice.allSatisfy { (1...6).contains($0) }, "three dice 1…6")
        guard bet.isValid else { return nil }
        let total = dice[0] + dice[1] + dice[2]
        let isTriple = dice[0] == dice[1] && dice[1] == dice[2]
        func shows(_ n: Int) -> Int { dice.filter { $0 == n }.count }
        switch bet {
        case .small: return !isTriple && total <= 10 ? 1 : nil
        case .big: return !isTriple && total >= 11 ? 1 : nil
        case .odd: return !isTriple && total % 2 == 1 ? 1 : nil
        case .even: return !isTriple && total % 2 == 0 ? 1 : nil
        case .total(let t): return total == t ? totalPays(t) : nil
        case .anyTriple: return isTriple ? 30 : nil
        case .triple(let n): return isTriple && dice[0] == n ? 180 : nil
        case .double(let n): return shows(n) >= 2 ? 10 : nil
        case .combination(let a, let b): return shows(a) > 0 && shows(b) > 0 ? 5 : nil
        case .single(let n):
            let k = shows(n)
            return k > 0 ? k : nil
        }
    }

    /// Credits handed back: stake × (1 + profit) on a win, 0 on a loss.
    public static func returned(_ bet: SicBoBet, stake: Int, dice: [Int]) -> Int {
        guard let p = profit(bet, dice: dice) else { return 0 }
        return stake * (1 + p)
    }

    /// One throw of three fair dice, decided before the shaker animates.
    public static func roll<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        (0..<3).map { _ in Int.random(in: 1...6, using: &rng) }
    }

    /// All 216 equally likely throws.
    public static let allThrows: [[Int]] = {
        var out: [[Int]] = []
        for a in 1...6 { for b in 1...6 { for c in 1...6 { out.append([a, b, c]) } } }
        return out
    }()

    /// Exact expected return per unit staked over all 216 outcomes.
    public static func returnToPlayer(_ bet: SicBoBet) -> Double {
        let back = allThrows.reduce(0) { $0 + returned(bet, stake: 1, dice: $1) }
        return Double(back) / 216
    }
}
