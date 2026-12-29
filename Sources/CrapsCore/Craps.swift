import Foundation

/// Casino craps for one player, the standard rules and payouts. Pure logic: no rendering.
///
/// - Pass / Don't Pass on the come-out roll; Come / Don't Come once a point is on. A come bet that
///   gets a number travels to that number's box and works like a pass bet on it.
/// - Free odds behind pass and come bets, 3x / 4x / 5x (on 4-10 / 5-9 / 6-8), paid at true odds.
///   Lay odds behind don't bets, up to six times the flat bet. Come odds are off on the come-out roll.
/// - Place 4, 5, 6, 8, 9, 10 (9:5, 7:5, 7:6) and hardways (hard 4/10 7:1, hard 6/8 9:1): off on the
///   come-out roll, they stay up after a win.
/// - Field (2 pays 2:1, 12 pays 3:1) and the one-roll propositions: any seven 4:1, any craps 7:1,
///   eleven 15:1, ace-deuce 15:1, aces 30:1, twelve 30:1.
/// Winnings are rounded down to whole credits (bet multiples of 5 on 4/5/9/10 and of 6 on 6/8 for exact pays).
public enum CrapsBet: Hashable, Sendable, CustomStringConvertible {
    case pass, dontPass, passOdds, dontPassOdds
    case come, dontCome
    case comePoint(Int), comeOdds(Int), dontComePoint(Int), dontComeOdds(Int)
    case field
    case place(Int)
    case hard(Int)
    case anySeven, anyCraps, eleven, aceDeuce, aces, twelve

    public static let pointNumbers = [4, 5, 6, 8, 9, 10]

    /// Lose on a 7 unless off; can't be taken down once the bet has a point (contract bets).
    public var isContract: Bool {
        switch self {
        case .pass: return true
        case .comePoint: return true
        default: return false
        }
    }

    public var isOneRoll: Bool {
        switch self {
        case .field, .anySeven, .anyCraps, .eleven, .aceDeuce, .aces, .twelve: return true
        default: return false
        }
    }

    public var description: String {
        switch self {
        case .pass: return "Pass line"
        case .dontPass: return "Don't pass"
        case .passOdds: return "Pass odds"
        case .dontPassOdds: return "Don't pass odds"
        case .come: return "Come"
        case .dontCome: return "Don't come"
        case .comePoint(let n): return "Come \(n)"
        case .comeOdds(let n): return "Come \(n) odds"
        case .dontComePoint(let n): return "Don't come \(n)"
        case .dontComeOdds(let n): return "Don't come \(n) odds"
        case .field: return "Field"
        case .place(let n): return "Place \(n)"
        case .hard(let n): return "Hard \(n)"
        case .anySeven: return "Any seven"
        case .anyCraps: return "Any craps"
        case .eleven: return "Eleven"
        case .aceDeuce: return "Ace-deuce"
        case .aces: return "Aces"
        case .twelve: return "Twelve"
        }
    }
}

public struct Roll: Equatable, Sendable {
    public let a: Int, b: Int
    public init(_ a: Int, _ b: Int) { precondition((1...6).contains(a) && (1...6).contains(b)); self.a = a; self.b = b }
    public var total: Int { a + b }
    public var isHard: Bool { a == b }
    public static func random<G: RandomNumberGenerator>(using g: inout G) -> Roll { Roll(Int.random(in: 1...6, using: &g), Int.random(in: 1...6, using: &g)) }
}

public struct Resolution: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case win, lose, push, moved(to: CrapsBet) }
    public let bet: CrapsBet
    public let stake: Int
    /// Credits handed back to the player: stake + winnings on a win, the stake on a push, 0 on a loss.
    /// For a place or hard bet that wins and stays up, only the winnings.
    public let returned: Int
    public let kind: Kind
}

public enum CrapsError: Error, Equatable { case notNow, overLimit, nothingToTake, contract }

public struct CrapsGame: Sendable {
    public private(set) var point: Int?
    public private(set) var bets: [CrapsBet: Int] = [:]
    public static let tableMax = 10_000

    public init() {}

    public var isComeOut: Bool { point == nil }

    // MARK: limits

    static func oddsMultiple(_ n: Int) -> Int { [4: 3, 10: 3, 5: 4, 9: 4, 6: 5, 8: 5][n] ?? 0 }

    /// The most that may be on this bet in total right now (0 = can't be made now).
    public func limit(_ b: CrapsBet) -> Int {
        switch b {
        case .pass, .dontPass: return isComeOut ? Self.tableMax : 0
        case .passOdds:
            guard let p = point, let flat = bets[.pass] else { return 0 }
            return flat * Self.oddsMultiple(p)
        case .dontPassOdds:
            guard point != nil, let flat = bets[.dontPass] else { return 0 }
            return flat * 6
        case .come, .dontCome: return isComeOut ? 0 : Self.tableMax
        case .comeOdds(let n):
            guard let flat = bets[.comePoint(n)] else { return 0 }
            return flat * Self.oddsMultiple(n)
        case .dontComeOdds(let n):
            guard let flat = bets[.dontComePoint(n)] else { return 0 }
            return flat * 6
        case .comePoint, .dontComePoint: return 0
        case .place(let n): return CrapsBet.pointNumbers.contains(n) ? Self.tableMax : 0
        case .hard(let n): return [4, 6, 8, 10].contains(n) ? Self.tableMax : 0
        default: return Self.tableMax
        }
    }

    public func canAdd(_ b: CrapsBet, _ amount: Int) -> Bool {
        amount > 0 && (bets[b] ?? 0) + amount <= limit(b)
    }

    public mutating func add(_ b: CrapsBet, _ amount: Int) throws {
        guard limit(b) > 0 else { throw CrapsError.notNow }
        guard canAdd(b, amount) else { throw CrapsError.overLimit }
        bets[b, default: 0] += amount
    }

    /// Take a bet (or part of it) down. Contract bets that have a point can't be taken down, and
    /// taking down a flat don't bet also takes down its odds (returned together).
    @discardableResult
    public mutating func take(_ b: CrapsBet, _ amount: Int? = nil) throws -> Int {
        guard let have = bets[b] else { throw CrapsError.nothingToTake }
        if b == .pass && !isComeOut { throw CrapsError.contract }
        if b.isContract && b != .pass { throw CrapsError.contract }
        let n = min(have, amount ?? have)
        if n == have { bets[b] = nil } else { bets[b] = have - n }
        var back = n
        if bets[b] == nil {
            // odds go with their flat bet
            let odds: CrapsBet? = switch b {
            case .pass: .passOdds
            case .dontPass: .dontPassOdds
            case .dontComePoint(let p): .dontComeOdds(p)
            default: nil
            }
            if let o = odds, let s = bets.removeValue(forKey: o) { back += s }
        }
        return back
    }

    // MARK: payouts

    static func trueOdds(_ n: Int, _ stake: Int) -> Int {
        switch n {
        case 4, 10: return stake * 2
        case 5, 9: return stake * 3 / 2
        case 6, 8: return stake * 6 / 5
        default: return 0
        }
    }
    static func layOdds(_ n: Int, _ stake: Int) -> Int {
        switch n {
        case 4, 10: return stake / 2
        case 5, 9: return stake * 2 / 3
        case 6, 8: return stake * 5 / 6
        default: return 0
        }
    }
    static func placePays(_ n: Int, _ stake: Int) -> Int {
        switch n {
        case 4, 10: return stake * 9 / 5
        case 5, 9: return stake * 7 / 5
        case 6, 8: return stake * 7 / 6
        default: return 0
        }
    }

    // MARK: the roll

    /// Settle every bet against a roll, move come bets, and advance the point.
    public mutating func roll(_ r: Roll) -> [Resolution] {
        let t = r.total
        let comeOut = isComeOut
        var out: [Resolution] = []
        var next = bets
        var moves: [(CrapsBet, Int)] = []
        func win(_ b: CrapsBet, _ s: Int, _ profit: Int, stays: Bool = false) {
            out.append(Resolution(bet: b, stake: s, returned: stays ? profit : s + profit, kind: .win))
            if !stays { next[b] = nil }
        }
        func lose(_ b: CrapsBet, _ s: Int) { out.append(Resolution(bet: b, stake: s, returned: 0, kind: .lose)); next[b] = nil }
        func push(_ b: CrapsBet, _ s: Int) { out.append(Resolution(bet: b, stake: s, returned: s, kind: .push)); next[b] = nil }

        for (b, s) in bets.sorted(by: { $0.key.description < $1.key.description }) {
            switch b {
            case .pass:
                if comeOut {
                    if t == 7 || t == 11 { win(b, s, s) } else if [2, 3, 12].contains(t) { lose(b, s) }
                } else if t == point { win(b, s, s) } else if t == 7 { lose(b, s) }
            case .dontPass:
                if comeOut {
                    if t == 2 || t == 3 { win(b, s, s) } else if t == 7 || t == 11 { lose(b, s) }
                    else if t == 12 { out.append(Resolution(bet: b, stake: s, returned: 0, kind: .push)) }   // bar 12: stays
                } else if t == 7 { win(b, s, s) } else if t == point { lose(b, s) }
            case .passOdds:
                if let p = point { if t == p { win(b, s, Self.trueOdds(p, s)) } else if t == 7 { lose(b, s) } }
            case .dontPassOdds:
                if let p = point { if t == 7 { win(b, s, Self.layOdds(p, s)) } else if t == p { lose(b, s) } }
            case .come:
                if t == 7 || t == 11 { win(b, s, s) } else if [2, 3, 12].contains(t) { lose(b, s) }
                else {
                    next[b] = nil
                    moves.append((.comePoint(t), s))
                    out.append(Resolution(bet: b, stake: s, returned: 0, kind: .moved(to: .comePoint(t))))
                }
            case .dontCome:
                if t == 2 || t == 3 { win(b, s, s) } else if t == 7 || t == 11 { lose(b, s) }
                else if t == 12 { out.append(Resolution(bet: b, stake: s, returned: 0, kind: .push)) }
                else {
                    next[b] = nil
                    moves.append((.dontComePoint(t), s))
                    out.append(Resolution(bet: b, stake: s, returned: 0, kind: .moved(to: .dontComePoint(t))))
                }
            case .comePoint(let n):
                if t == n { win(b, s, s) } else if t == 7 { lose(b, s) }
            case .comeOdds(let n):
                // off on the come-out roll: returned if its come bet is decided then
                if comeOut { if t == n || t == 7 { push(b, s) } }
                else if t == n { win(b, s, Self.trueOdds(n, s)) } else if t == 7 { lose(b, s) }
            case .dontComePoint(let n):
                if t == 7 { win(b, s, s) } else if t == n { lose(b, s) }
            case .dontComeOdds(let n):
                if t == 7 { win(b, s, Self.layOdds(n, s)) } else if t == n { lose(b, s) }
            case .field:
                switch t {
                case 2: win(b, s, 2 * s)
                case 12: win(b, s, 3 * s)
                case 3, 4, 9, 10, 11: win(b, s, s)
                default: lose(b, s)
                }
            case .place(let n):
                guard !comeOut else { break }
                if t == n { win(b, s, Self.placePays(n, s), stays: true) } else if t == 7 { lose(b, s) }
            case .hard(let n):
                guard !comeOut else { break }
                if t == n && r.isHard { win(b, s, s * (n == 4 || n == 10 ? 7 : 9), stays: true) }
                else if t == n || t == 7 { lose(b, s) }
            case .anySeven: if t == 7 { win(b, s, 4 * s) } else { lose(b, s) }
            case .anyCraps: if [2, 3, 12].contains(t) { win(b, s, 7 * s) } else { lose(b, s) }
            case .eleven: if t == 11 { win(b, s, 15 * s) } else { lose(b, s) }
            case .aceDeuce: if t == 3 { win(b, s, 15 * s) } else { lose(b, s) }
            case .aces: if t == 2 { win(b, s, 30 * s) } else { lose(b, s) }
            case .twelve: if t == 12 { win(b, s, 30 * s) } else { lose(b, s) }
            }
        }
        // come bets travel after everything already on the numbers has been settled
        for (b, s) in moves { next[b, default: 0] += s }
        bets = next
        // the puck
        if comeOut {
            if CrapsBet.pointNumbers.contains(t) { point = t }
        } else if t == point || t == 7 {
            point = nil
        }
        return out
    }
}
