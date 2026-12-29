import Foundation

/// A mechanical three-reel machine as data: strips, glass, rules. Pure logic: no rendering.
///
/// Each reel is a physical strip and every stop is equally likely (no hidden virtual reels). One
/// payline, the centre row; only the best pay on it is paid. Every return is exact, by enumerating
/// all the stops.
///
/// | machine | stops | return, by coins played | hit frequency |
/// |---|---|---|---|
/// | `classic` | 22 | 94.41 % | 16.0 % |
/// | `vintage` | 20 | 92.40 / 96.15 % | 21.5 % |
/// | `liberty` | 10 | 89.80 % | 11.9 % |
/// | `doubleGold` | 22 | 93.37 / 93.37 / 94.93 % | 19.2 % |
/// | `sevens` | 22 | 93.14 / 93.14 / 94.71 % | 17.4 % |
public struct ReelGame: Sendable, Identifiable {
    public let id: String
    public let title: String
    /// Symbol names; the index is the symbol id used in `strips`.
    public let symbols: [String]
    /// The printed reel strips as symbol ids, top to bottom as they pass the window.
    public let strips: [[Int]]
    public let maxCoins: Int

    /// One row of the glass.
    public struct PayLine: Sendable {
        /// Three symbol names as printed, reel 1 to 3. "" = anything; "any:bar", "any:seven",
        /// "any:red", "any:white", "any:gold" = any symbol of that kind.
        public let label: [String]
        public let name: String
        /// Total coins paid with 1…`maxCoins` coins played.
        public let coins: [Int]
    }

    /// The glass, best first.
    public let paytable: [PayLine]
    /// What the centre line pays for the stops and the coins played (total coins), and the win's name; nil = nothing.
    public let evaluate: @Sendable (_ stops: [Int], _ coins: Int) -> (coins: Int, name: String)?

    // Worked out once, when the machine is first used (at most 22^3 lines per coin).
    private let returns: [Double]
    private let hits: Double

    init(id: String, title: String, symbols: [String], strips: [[Int]], maxCoins: Int, paytable: [PayLine],
         evaluate: @escaping @Sendable (_ stops: [Int], _ coins: Int) -> (coins: Int, name: String)?) {
        self.id = id; self.title = title; self.symbols = symbols; self.strips = strips
        self.maxCoins = maxCoins; self.paytable = paytable; self.evaluate = evaluate
        var paid = [Int](repeating: 0, count: maxCoins), hit = 0
        for i in strips[0].indices { for j in strips[1].indices { for k in strips[2].indices {
            for c in 1...maxCoins {
                guard let p = evaluate([i, j, k], c) else { continue }
                paid[c - 1] += p.coins
                if c == 1 { hit += 1 }
            }
        } } }
        let combos = Double(strips.reduce(1) { $0 * $1.count })
        returns = paid.enumerated().map { Double($1) / (combos * Double($0 + 1)) }
        hits = Double(hit) / combos
    }

    /// The authoritative outcome: one uniformly random stop per reel, decided before the reels move.
    public func spin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        strips.map { Int.random(in: 0..<$0.count, using: &rng) }
    }

    /// The symbol names on the centre line for the given stops.
    public func line(stops: [Int]) -> [String] { zip(strips, stops).map { symbols[$0[$1]] } }

    /// Exact long-run return per coin played, over every combination of stops.
    public func returnToPlayer(coins: Int) -> Double { returns[coins - 1] }

    /// Exact chance that a spin pays anything (the same for any number of coins).
    public func hitFrequency() -> Double { hits }

    /// All the machines.
    public static let all: [ReelGame] = [classic, vintage, liberty, doubleGold, sevens]
}

// MARK: - the machines that already had their own type

extension ReelGame {
    /// The three-reel classic: `ReelSlot`, up to three coins, every coin paid alike. 94.41 %.
    public static let classic: ReelGame = {
        let all = SlotSymbol.allCases
        let labels = [["seven", "seven", "seven"], ["bar3", "bar3", "bar3"], ["bar2", "bar2", "bar2"], ["bell", "bell", "bell"],
                      ["bar1", "bar1", "bar1"], ["cherry", "cherry", "cherry"], ["any:bar", "any:bar", "any:bar"], ["cherry", "cherry", ""], ["cherry", "", ""]]
        let names = ["Three sevens", "Three triple bars", "Three double bars", "Three bells", "Three bars", "Three cherries",
                     "Any three bars", "Cherries on the first two reels", "Cherry on the first reel"]
        return ReelGame(
            id: "classic", title: "Three Reel Classic", symbols: all.map(\.rawValue),
            strips: ReelSlot.strips.map { $0.map { all.firstIndex(of: $0)! } }, maxCoins: 3,
            paytable: ReelSlot.paytable.indices.map { i in
                PayLine(label: labels[i], name: names[i], coins: (1...3).map { ReelSlot.paytable[i].multiplier * $0 })
            },
            evaluate: { stops, coins in ReelSlot.pay(ReelSlot.line(stops: stops)).map { ($0.multiplier * coins, $0.name) } })
    }()

    /// "Silver Crown": `VintageSlot`, one or two coins. 92.40 / 96.15 %.
    public static let vintage: ReelGame = {
        let all = VintageSymbol.allCases
        let labels = [["crown", "crown", "crown"], ["redSeven", "redSeven", "redSeven"], ["blueSeven", "blueSeven", "blueSeven"],
                      ["any:seven", "any:seven", "any:seven"], ["bell", "bell", "bell"], ["plum", "plum", "plum"], ["orange", "orange", "orange"],
                      ["cherry", "cherry", "cherry"], ["cherry", "cherry", ""], ["cherry", "", ""]]
        let names = ["Three crowns", "Three red sevens", "Three blue sevens", "Any three sevens", "Three bells", "Three plums",
                     "Three oranges", "Three cherries", "Cherries on the first two reels", "Cherry on the first reel"]
        return ReelGame(
            id: "vintage", title: "Silver Crown", symbols: all.map(\.rawValue),
            strips: VintageSlot.strips.map { $0.map { all.firstIndex(of: $0)! } }, maxCoins: VintageSlot.maxCoins,
            paytable: VintageSlot.paytable.indices.map { PayLine(label: labels[$0], name: names[$0], coins: VintageSlot.paytable[$0].perCoin) },
            evaluate: { stops, coins in VintageSlot.pay(VintageSlot.line(stops: stops), coins: coins).map { ($0.multiplier, $0.name) } })
    }()
}

// MARK: - new machines

extension ReelGame {
    /// Builds a machine whose rules pick a row of its own glass. `pick` gets the three symbol names of
    /// the line and returns the row, and what the row's pay is multiplied by.
    private static func machine(id: String, title: String, symbols: [String], strips: [[String]], maxCoins: Int, paytable: [PayLine],
                                pick: @escaping @Sendable (_ line: [String]) -> (row: Int, times: Int)?) -> ReelGame {
        let ids = strips.map { $0.map { symbols.firstIndex(of: $0)! } }
        return ReelGame(id: id, title: title, symbols: symbols, strips: ids, maxCoins: maxCoins, paytable: paytable, evaluate: { stops, coins in
            precondition((1...maxCoins).contains(coins))
            guard let p = pick((0..<3).map { strips[$0][stops[$0]] }) else { return nil }
            let row = paytable[p.row]
            return (row.coins[coins - 1] * p.times, p.times == 1 ? row.name : "\(row.name) × \(p.times)")
        })
    }

    /// Every symbol followed by a blank, as on `ReelSlot`.
    private static func spaced(_ s: [String]) -> [String] { s.flatMap { [$0, "blank"] } }

    /// "The 1899": the first three-reel machine. Ten stops, no blanks, one coin.
    ///
    /// Pays, in coins: three bells 50, three hearts 20, three diamonds 12, three spades 10, two
    /// horseshoes and a star 8, two horseshoes on reels 1 and 2 with anything else 4. The star is on
    /// reel 3 only and the horseshoe on reels 1 and 2 only.
    /// Return 89.80 %, exact over all 10^3 stops; hit frequency 11.9 %.
    public static let liberty = machine(
        id: "liberty", title: "The 1899",
        symbols: ["horseshoe", "spade", "diamond", "heart", "bell", "star"],
        strips: [
            ["horseshoe", "spade", "heart", "horseshoe", "diamond", "bell", "horseshoe", "heart", "spade", "diamond"],
            ["diamond", "horseshoe", "heart", "spade", "horseshoe", "diamond", "heart", "horseshoe", "bell", "spade"],
            ["star", "heart", "spade", "diamond", "heart", "star", "spade", "bell", "heart", "diamond"],
        ],
        maxCoins: 1,
        paytable: [
            PayLine(label: ["bell", "bell", "bell"], name: "Three bells", coins: [50]),
            PayLine(label: ["heart", "heart", "heart"], name: "Three hearts", coins: [20]),
            PayLine(label: ["diamond", "diamond", "diamond"], name: "Three diamonds", coins: [12]),
            PayLine(label: ["spade", "spade", "spade"], name: "Three spades", coins: [10]),
            PayLine(label: ["horseshoe", "horseshoe", "star"], name: "Two horseshoes and a star", coins: [8]),
            PayLine(label: ["horseshoe", "horseshoe", ""], name: "Two horseshoes", coins: [4]),
        ],
        pick: { l in
            if l[0] == "horseshoe" && l[1] == "horseshoe" { return (l[2] == "star" ? 4 : 5, 1) }
            guard l[0] == l[1] && l[1] == l[2] else { return nil }
            return (["bell", "heart", "diamond", "spade"].firstIndex(of: l[0])!, 1)
        })

    /// "Gilt Edge": 22 stops (11 symbols, 11 blanks), up to three coins.
    ///
    /// The gold bar (`wild`, one per reel) stands for any symbol that completes a win and doubles it;
    /// two of them pay it four times. Three pay the jackpot, 1000 / 2000 / 3500 for 1 / 2 / 3 coins.
    /// Pays per coin: three sevens 60, triple bars 25, double bars 15, single bars 8, any three bars 2,
    /// three cherries 10, any two cherries 4, any cherry 1 (cherries count on any reel). A blank is
    /// never replaced: gold with a blank pays only beside a cherry.
    /// Return 93.37 / 93.37 / 94.93 % for 1 / 2 / 3 coins, exact over all 22^3 stops; hit frequency 19.2 %.
    public static let doubleGold: ReelGame = {
        let sym = ["seven", "bar3", "bar2", "bar1"]
        func row(_ label: [String], _ name: String, _ per: Int) -> PayLine { PayLine(label: label, name: name, coins: [per, per * 2, per * 3]) }
        return machine(
            id: "doublegold", title: "Gilt Edge",
            symbols: ["wild", "seven", "bar3", "bar2", "bar1", "cherry", "blank"],
            strips: [
                spaced(["wild", "bar1", "bar2", "bar1", "seven", "bar3", "bar1", "cherry", "bar2", "bar1", "bar3"]),
                spaced(["bar1", "seven", "bar2", "bar1", "wild", "bar1", "bar3", "seven", "bar1", "bar2", "cherry"]),
                spaced(["bar2", "bar1", "bar3", "cherry", "bar2", "bar1", "seven", "bar3", "bar2", "wild", "bar1"]),
            ],
            maxCoins: 3,
            paytable: [
                PayLine(label: ["wild", "wild", "wild"], name: "Three golds", coins: [1000, 2000, 3500]),
                row(["seven", "seven", "seven"], "Three sevens", 60),
                row(["bar3", "bar3", "bar3"], "Three triple bars", 25),
                row(["bar2", "bar2", "bar2"], "Three double bars", 15),
                row(["cherry", "cherry", "cherry"], "Three cherries", 10),
                row(["bar1", "bar1", "bar1"], "Three bars", 8),
                row(["cherry", "cherry", ""], "Two cherries", 4),
                row(["any:bar", "any:bar", "any:bar"], "Any three bars", 2),
                row(["cherry", "", ""], "Cherry", 1),
            ],
            pick: { l in
                let rest = l.filter { $0 != "wild" }, golds = 3 - rest.count
                guard let first = rest.first else { return (0, 1) }
                let times = 1 << golds
                let cherries = rest.filter { $0 == "cherry" }.count
                if cherries > 0 { return ([8, 6, 4][cherries + golds - 1], times) }
                if rest.contains("blank") { return nil }
                if rest.allSatisfy({ $0 == first }) { return ([1, 2, 3, 5][sym.firstIndex(of: first)!], times) }
                return rest.contains("seven") ? nil : (7, times)
            })
    }()

    /// "Tricolore": 22 stops (11 symbols, 11 blanks), sevens and bars in three colours, up
    /// to three coins. The colours in order, red on reel 1, white on 2, gold on 3, are the bonus.
    ///
    /// Pays per coin: red-white-gold sevens 1000 (3500 in all with three coins), three gold sevens 200,
    /// three white sevens 100, three red sevens 80, red-white-gold bars 50, three gold bars 40, any
    /// three sevens 30, three white bars 20, three red bars 15, any three bars 10, sevens and bars
    /// mixed with the colours in order 5 or all of one colour 3, three blanks 1 (the coins come back).
    /// Return 93.14 / 93.14 / 94.71 % for 1 / 2 / 3 coins, exact over all 22^3 stops; hit frequency 17.4 %.
    public static let sevens: ReelGame = {
        func row(_ label: [String], _ name: String, _ per: Int) -> PayLine { PayLine(label: label, name: name, coins: [per, per * 2, per * 3]) }
        func three(_ s: String) -> [String] { [s, s, s] }
        let colours = ["red", "white", "gold"]
        return machine(
            id: "sevens", title: "Tricolore",
            symbols: ["redSeven", "whiteSeven", "goldSeven", "redBar", "whiteBar", "goldBar", "blank"],
            strips: [
                spaced(["redSeven", "whiteBar", "redBar", "whiteSeven", "goldBar", "redBar", "goldSeven", "whiteBar", "whiteSeven", "redBar", "goldBar"]),
                spaced(["whiteSeven", "redBar", "whiteBar", "redSeven", "goldBar", "whiteBar", "goldSeven", "redBar", "redSeven", "whiteBar", "goldBar"]),
                spaced(["goldSeven", "redBar", "whiteSeven", "goldBar", "redSeven", "whiteBar", "redBar", "whiteSeven", "goldBar", "redSeven", "whiteBar"]),
            ],
            maxCoins: 3,
            paytable: [
                PayLine(label: ["redSeven", "whiteSeven", "goldSeven"], name: "Red, white and gold sevens", coins: [1000, 2000, 3500]),
                row(three("goldSeven"), "Three gold sevens", 200),
                row(three("whiteSeven"), "Three white sevens", 100),
                row(three("redSeven"), "Three red sevens", 80),
                row(["redBar", "whiteBar", "goldBar"], "Red, white and gold bars", 50),
                row(three("goldBar"), "Three gold bars", 40),
                row(three("any:seven"), "Any three sevens", 30),
                row(three("whiteBar"), "Three white bars", 20),
                row(three("redBar"), "Three red bars", 15),
                row(three("any:bar"), "Any three bars", 10),
                row(["any:red", "any:white", "any:gold"], "Red, white and gold", 5),
                row(three("any:red"), "All red", 3),
                row(three("any:white"), "All white", 3),
                row(three("any:gold"), "All gold", 3),
                row(three("blank"), "Three blanks", 1),
            ],
            pick: { l in
                let blanks = l.filter { $0 == "blank" }.count
                if blanks > 0 { return blanks == 3 ? (14, 1) : nil }
                let colour = l.map { s in colours.firstIndex { s.hasPrefix($0) }! }
                let same = colour[0] == colour[1] && colour[1] == colour[2], inOrder = colour == [0, 1, 2]
                if l.allSatisfy({ $0.hasSuffix("Seven") }) { return (inOrder ? 0 : same ? [3, 2, 1][colour[0]] : 6, 1) }
                if l.allSatisfy({ $0.hasSuffix("Bar") }) { return (inOrder ? 4 : same ? [8, 7, 5][colour[0]] : 9, 1) }
                return inOrder ? (10, 1) : same ? (11 + colour[0], 1) : nil
            })
    }()
}
