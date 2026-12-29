import Foundation

/// A classic mechanical three-reel slot. Pure logic: no rendering.
///
/// Each reel is a physical strip of 22 stops (11 symbols alternating with 11 blanks) and every stop
/// is equally likely, as on a real mechanical machine: there is no hidden "virtual reel" weighting.
/// One payline (the centre row). The return to player follows exactly from the strips and the
/// paytable and is computed by enumerating all 22^3 combinations (`returnToPlayer`, about 94 %).
public enum SlotSymbol: String, CaseIterable, Sendable {
    case seven, bar3, bar2, bar1, bell, cherry, blank

    public var isBar: Bool { self == .bar1 || self == .bar2 || self == .bar3 }
}

public enum ReelSlot {
    public static let stopsPerReel = 22

    private static func strip(_ s: [SlotSymbol]) -> [SlotSymbol] { s.flatMap { [$0, .blank] } }

    /// The printed reel strips, top to bottom as they pass the window.
    public static let strips: [[SlotSymbol]] = [
        strip([.seven, .bar1, .cherry, .bar2, .bell, .bar1, .cherry, .bar3, .bar1, .cherry, .bar2]),
        strip([.seven, .bar1, .bell, .bar2, .cherry, .bar1, .bar3, .bell, .bar1, .cherry, .bar2]),
        strip([.seven, .bar2, .bar1, .bell, .bar3, .bar1, .cherry, .bar1, .bell, .bar2, .bar1]),
    ]

    public struct Pay: Equatable, Sendable {
        public let multiplier: Int
        public let name: String
    }

    /// The paytable, best first, as printed on the machine's glass.
    public static let paytable: [(name: String, multiplier: Int)] = [
        ("7  7  7", 300), ("3BAR  3BAR  3BAR", 100), ("2BAR  2BAR  2BAR", 50), ("BELL  BELL  BELL", 40),
        ("BAR  BAR  BAR", 25), ("CHERRY  CHERRY  CHERRY", 20), ("ANY 3 BARS", 15), ("CHERRY  CHERRY  –", 8), ("CHERRY  –  –", 3),
    ]

    /// What the centre line pays, as a multiple of the bet (nil = nothing).
    public static func pay(_ line: [SlotSymbol]) -> Pay? {
        precondition(line.count == 3)
        let (a, b, c) = (line[0], line[1], line[2])
        if a == b && b == c {
            switch a {
            case .seven: return Pay(multiplier: 300, name: "Three sevens")
            case .bar3: return Pay(multiplier: 100, name: "Three triple bars")
            case .bar2: return Pay(multiplier: 50, name: "Three double bars")
            case .bell: return Pay(multiplier: 40, name: "Three bells")
            case .bar1: return Pay(multiplier: 25, name: "Three bars")
            case .cherry: return Pay(multiplier: 20, name: "Three cherries")
            case .blank: break
            }
        }
        if a.isBar && b.isBar && c.isBar { return Pay(multiplier: 15, name: "Any three bars") }
        if a == .cherry && b == .cherry { return Pay(multiplier: 8, name: "Cherries on the first two reels") }
        if a == .cherry { return Pay(multiplier: 3, name: "Cherry on the first reel") }
        return nil
    }

    public static func line(stops: [Int]) -> [SlotSymbol] { (0..<3).map { strips[$0][stops[$0]] } }

    /// The authoritative outcome: one uniformly random stop per reel, decided before the reels move.
    public static func spin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        (0..<3).map { _ in Int.random(in: 0..<stopsPerReel, using: &rng) }
    }

    /// Exact long-run return per credit bet, over every combination of stops.
    public static let returnToPlayer: Double = {
        var total = 0
        for i in 0..<stopsPerReel { for j in 0..<stopsPerReel { for k in 0..<stopsPerReel {
            total += pay(line(stops: [i, j, k]))?.multiplier ?? 0
        } } }
        return Double(total) / Double(stopsPerReel * stopsPerReel * stopsPerReel)
    }()

    /// Exact chance that a spin pays anything.
    public static let hitFrequency: Double = {
        var hits = 0
        for i in 0..<stopsPerReel { for j in 0..<stopsPerReel { for k in 0..<stopsPerReel {
            if pay(line(stops: [i, j, k])) != nil { hits += 1 }
        } } }
        return Double(hits) / Double(stopsPerReel * stopsPerReel * stopsPerReel)
    }()
}
