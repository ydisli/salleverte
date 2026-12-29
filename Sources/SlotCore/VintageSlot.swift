import Foundation

/// "Silver Crown": a 1950s chrome three-reel machine. Pure logic: no rendering.
///
/// Each reel is a physical strip of 20 stops and every stop is equally likely (no hidden virtual
/// reels). One payline, the centre row. The player plays one or two coins; the second coin doubles
/// every pay and, on top of that, lifts three crowns from 200 to the 1000-coin jackpot.
///
/// Pays, in coins for 1 coin / 2 coins played:
/// - CROWN CROWN CROWN 200 / 1000
/// - three red sevens 100 / 200, three blue sevens 80 / 160, any three sevens (red and blue mixed) 40 / 80
/// - three bells 20 / 40, three plums 16 / 32, three oranges 10 / 20, three cherries 10 / 20
/// - cherry on reels 1 and 2 5 / 10, cherry on reel 1 2 / 4 (cherries count from the left only)
/// Only the best pay on the line is paid. Return to player, exact over all 20^3 stops: 92.40 % with
/// one coin, 96.15 % with two (`returnToPlayer`); hit frequency 21.5 %.
public enum VintageSymbol: String, CaseIterable, Sendable {
    case crown, redSeven, blueSeven, bell, plum, orange, cherry, blank

    public var isSeven: Bool { self == .redSeven || self == .blueSeven }
}

public enum VintageSlot {
    public static let stopsPerReel = 20
    public static let maxCoins = 2

    /// The printed reel strips, top to bottom as they pass the window. Per reel: 1 crown, 1 red seven,
    /// 2 blue sevens, 3 bells, 3 plums, 3 blanks, and 3–4 oranges / 4–3 cherries.
    public static let strips: [[VintageSymbol]] = [
        [.cherry, .bell, .plum, .orange, .blank, .blueSeven, .cherry, .crown, .redSeven, .bell,
         .plum, .orange, .blank, .cherry, .blueSeven, .bell, .plum, .cherry, .blank, .orange],
        [.bell, .plum, .orange, .cherry, .blank, .bell, .cherry, .plum, .orange, .blueSeven,
         .blank, .cherry, .crown, .bell, .plum, .redSeven, .orange, .blank, .cherry, .blueSeven],
        [.orange, .redSeven, .cherry, .blueSeven, .bell, .blank, .orange, .plum, .cherry, .bell,
         .orange, .blank, .plum, .blueSeven, .crown, .orange, .cherry, .bell, .blank, .plum],
    ]

    public struct Pay: Equatable, Sendable {
        /// Total coins won (credits won / coin value), for the coins actually played.
        public let multiplier: Int
        public let name: String
    }

    /// The paytable, best first, as printed on the glass: `perCoin[0]` is what one coin pays,
    /// `perCoin[1]` what two coins pay (both in coins).
    public static let paytable: [(name: String, perCoin: [Int])] = [
        ("CROWN  CROWN  CROWN", [200, 1000]),
        ("RED 7  RED 7  RED 7", [100, 200]),
        ("BLUE 7  BLUE 7  BLUE 7", [80, 160]),
        ("ANY  7  7  7", [40, 80]),
        ("BELL  BELL  BELL", [20, 40]),
        ("PLUM  PLUM  PLUM", [16, 32]),
        ("ORANGE  ORANGE  ORANGE", [10, 20]),
        ("CHERRY  CHERRY  CHERRY", [10, 20]),
        ("CHERRY  CHERRY  –", [5, 10]),
        ("CHERRY  –  –", [2, 4]),
    ]

    /// What the centre line pays for `coins` (1 or 2) played; nil = nothing.
    public static func pay(_ line: [VintageSymbol], coins: Int) -> Pay? {
        precondition(line.count == 3 && (1...maxCoins).contains(coins))
        let (a, b, c) = (line[0], line[1], line[2])
        func paid(_ perCoin: Int, _ name: String) -> Pay { Pay(multiplier: perCoin * coins, name: name) }
        if a == b && b == c {
            switch a {
            case .crown: return Pay(multiplier: coins == maxCoins ? 1000 : 200, name: "Three crowns")
            case .redSeven: return paid(100, "Three red sevens")
            case .blueSeven: return paid(80, "Three blue sevens")
            case .bell: return paid(20, "Three bells")
            case .plum: return paid(16, "Three plums")
            case .orange: return paid(10, "Three oranges")
            case .cherry: return paid(10, "Three cherries")
            case .blank: break
            }
        }
        if a.isSeven && b.isSeven && c.isSeven { return paid(40, "Any three sevens") }
        if a == .cherry && b == .cherry { return paid(5, "Cherries on the first two reels") }
        if a == .cherry { return paid(2, "Cherry on the first reel") }
        return nil
    }

    /// The centre line for the given stops.
    public static func line(stops: [Int]) -> [VintageSymbol] { (0..<3).map { strips[$0][stops[$0]] } }

    /// The authoritative outcome: one uniformly random stop per reel, decided before the reels move.
    public static func spin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        (0..<3).map { _ in Int.random(in: 0..<stopsPerReel, using: &rng) }
    }

    private static func everyLine(_ body: ([VintageSymbol]) -> Void) {
        for i in 0..<stopsPerReel { for j in 0..<stopsPerReel { for k in 0..<stopsPerReel {
            body(line(stops: [i, j, k]))
        } } }
    }

    /// Exact long-run return per coin played, over every combination of stops.
    public static func returnToPlayer(coins: Int) -> Double {
        var total = 0
        everyLine { total += pay($0, coins: coins)?.multiplier ?? 0 }
        return Double(total) / Double(stopsPerReel * stopsPerReel * stopsPerReel * coins)
    }

    /// Exact chance that a spin pays anything (the same for one or two coins).
    public static func hitFrequency() -> Double {
        var hits = 0
        everyLine { if pay($0, coins: 1) != nil { hits += 1 } }
        return Double(hits) / Double(stopsPerReel * stopsPerReel * stopsPerReel)
    }
}
