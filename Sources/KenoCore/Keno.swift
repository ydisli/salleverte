/// Video keno: the player marks 1 to 10 of the numbers 1...80, the machine draws 20, and the pay
/// depends on how many marked numbers ("spots") were drawn ("hits").
public enum Keno {
    public static let numbers = 80
    public static let drawn = 20
    public static let maxSpots = 10

    /// Credits paid per credit bet: spots -> [hits: pay]. Returns 75 % (1 spot) to about 93 %
    /// (computed exactly in the tests).
    public static let payTable: [Int: [Int: Int]] = [
        1: [1: 3],
        2: [2: 15],
        3: [2: 2, 3: 46],
        4: [2: 1, 3: 8, 4: 120],
        5: [3: 3, 4: 12, 5: 810],
        6: [3: 1, 4: 8, 5: 100, 6: 2000],
        7: [3: 1, 4: 2, 5: 21, 6: 400, 7: 7000],
        8: [4: 1, 5: 14, 6: 110, 7: 1700, 8: 10000],
        9: [4: 1, 5: 6, 6: 44, 7: 335, 8: 4700, 9: 10000],
        10: [5: 5, 6: 24, 7: 142, 8: 1000, 9: 4500, 10: 10000],
    ]

    /// Pay per credit for this many hits with this many spots marked.
    public static func pays(spots: Int, hits: Int) -> Int { payTable[spots]?[hits] ?? 0 }

    /// The 20 drawn numbers, in the order the balls come out.
    public static func draw<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        var pool = Array(1...numbers)
        for i in 0..<drawn {
            let j = Int.random(in: i..<numbers, using: &rng)
            pool.swapAt(i, j)
        }
        return Array(pool.prefix(drawn))
    }

    /// Credits returned for a game: marked numbers, the draw, the bet in credits.
    public static func settle(marked: Set<Int>, drawn: [Int], bet: Int) -> (hits: Int, won: Int) {
        let h = marked.intersection(drawn).count
        return (h, pays(spots: marked.count, hits: h) * bet)
    }

    /// Exact probability of `hits` hits with `spots` marked (hypergeometric).
    public static func probability(spots: Int, hits: Int) -> Double {
        guard hits >= 0, hits <= spots, hits <= drawn, drawn - hits <= numbers - spots else { return 0 }
        return choose(spots, hits) * choose(numbers - spots, drawn - hits) / choose(numbers, drawn)
    }

    /// Expected return per credit with this many spots marked.
    public static func returnToPlayer(spots: Int) -> Double {
        (0...spots).reduce(0) { $0 + Double(pays(spots: spots, hits: $1)) * probability(spots: spots, hits: $1) }
    }

    static func choose(_ n: Int, _ k: Int) -> Double {
        guard k >= 0, k <= n else { return 0 }
        var r = 1.0
        for i in 0..<min(k, n - k) { r = r * Double(n - i) / Double(i + 1) }
        return r
    }
}
