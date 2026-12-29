import Foundation

/// Rules for single-zero (European) roulette. Pure logic: no rendering, no animation.
public enum EuropeanRoulette {
    /// Pocket order around the wheel, in the direction of increasing rotor angle.
    public static let wheelOrder: [Int] = [
        0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10,
        5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26,
    ]
    public static let pocketCount = 37
    public static let redNumbers: Set<Int> = [1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36]

    public enum Colour: String, Sendable { case red, black, green }

    public static func colour(of n: Int) -> Colour {
        n == 0 ? .green : (redNumbers.contains(n) ? .red : .black)
    }

    public static func pocketIndex(of number: Int) -> Int {
        wheelOrder.firstIndex(of: number)!
    }

    /// The authoritative outcome. Decided before any animation runs.
    public static func drawNumber<G: RandomNumberGenerator>(using rng: inout G) -> Int {
        Int.random(in: 0...36, using: &rng)
    }

    public enum Bet: Hashable, Sendable {
        case straight(Int)
        case split(Int, Int)
        case street(row: Int)          // 1...12  -> numbers 3r-2...3r
        case corner(Int, Int, Int, Int)
        case trio(Int, Int)            // 0 with two adjacent numbers: (1, 2) or (2, 3)
        case firstFour                 // 0, 1, 2, 3
        case sixLine(firstRow: Int)    // rows r and r+1
        case column(Int)               // 1...3
        case dozen(Int)                // 1...3
        case red, black, even, odd, low, high

        public var numbers: Set<Int> {
            switch self {
            case .straight(let n): return [n]
            case .split(let a, let b): return [a, b]
            case .street(let r): return [3 * r - 2, 3 * r - 1, 3 * r]
            case .corner(let a, let b, let c, let d): return [a, b, c, d]
            case .trio(let a, let b): return [0, a, b]
            case .firstFour: return [0, 1, 2, 3]
            case .sixLine(let r): return Set((3 * r - 2)...(3 * r + 3))
            case .column(let c): return Set(stride(from: c, through: 36, by: 3))
            case .dozen(let d): return Set((12 * (d - 1) + 1)...(12 * d))
            case .red: return EuropeanRoulette.redNumbers
            case .black: return Set(1...36).subtracting(EuropeanRoulette.redNumbers)
            case .even: return Set(stride(from: 2, through: 36, by: 2))
            case .odd: return Set(stride(from: 1, through: 35, by: 2))
            case .low: return Set(1...18)
            case .high: return Set(19...36)
            }
        }

        /// Payout odds "x to 1".
        public var odds: Int {
            switch self {
            case .straight: return 35
            case .split: return 17
            case .street, .trio: return 11
            case .corner, .firstFour: return 8
            case .sixLine: return 5
            case .column, .dozen: return 2
            case .red, .black, .even, .odd, .low, .high: return 1
            }
        }
    }

    /// Total returned to the player for a stake on `bet` (stake included on a win, 0 on a loss).
    /// With `laPartage` (the French rule) an even-money bet gets half its stake back when zero wins,
    /// which halves the house edge on those bets to 1.35 %.
    public static func payout(stake: Int, bet: Bet, result: Int, laPartage: Bool = false) -> Int {
        if bet.numbers.contains(result) { return stake * (bet.odds + 1) }
        if laPartage && result == 0 && bet.odds == 1 { return stake / 2 }
        return 0
    }
}
