import Testing
@testable import SlotCore

/// SplitMix64: a small seeded generator so tests are reproducible.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct ReelGameTests {
    /// What a line of these symbols pays, by finding stops that show it.
    func pay(_ g: ReelGame, _ line: [String], _ coins: Int = 1) -> Int? {
        let stops = (0..<3).map { r in g.strips[r].firstIndex { g.symbols[$0] == line[r] }! }
        #expect(g.line(stops: stops) == line)
        return g.evaluate(stops, coins)?.coins
    }

    @Test(arguments: ReelGame.all) func wellFormed(_ g: ReelGame) {
        #expect(g.strips.count == 3 && Set(g.strips.map(\.count)).count == 1)
        #expect(g.strips.allSatisfy { $0.allSatisfy(g.symbols.indices.contains) })
        #expect(Set(g.symbols).count == g.symbols.count)
        for s in g.strips { for i in s.indices { #expect(s[i] != s[(i + 1) % s.count], "\(g.id): the same symbol twice in a row") } }
        for row in g.paytable {
            #expect(row.label.count == 3 && row.coins.count == g.maxCoins)
            #expect(row.label.allSatisfy { $0.isEmpty || $0.hasPrefix("any:") || g.symbols.contains($0) })
        }
        let tops = g.paytable.map { $0.coins[0] }
        #expect(tops == tops.sorted(by: >), "\(g.id): best first")
    }

    @Test func exactReturns() {
        let expected: [String: (rtp: [Double], hit: Double)] = [
            "classic": ([0.9441, 0.9441, 0.9441], 0.1605), "vintage": ([0.9240, 0.9615], 0.21475), "liberty": ([0.8980], 0.1190),
            "doublegold": ([0.9337, 0.9337, 0.9493], 0.1921), "sevens": ([0.9314, 0.9314, 0.9471], 0.1736),
        ]
        #expect(Set(expected.keys) == Set(ReelGame.all.map(\.id)))
        for g in ReelGame.all {
            for c in 1...g.maxCoins { #expect(abs(g.returnToPlayer(coins: c) - expected[g.id]!.rtp[c - 1]) < 0.0005, "\(g.id) \(c): \(g.returnToPlayer(coins: c))") }
            #expect(abs(g.hitFrequency() - expected[g.id]!.hit) < 0.0005, "\(g.id) hit \(g.hitFrequency())")
        }
    }

    @Test func wrappedMachinesAreTheOriginals() {
        #expect(ReelGame.classic.returnToPlayer(coins: 1) == ReelSlot.returnToPlayer)
        #expect(ReelGame.classic.hitFrequency() == ReelSlot.hitFrequency)
        #expect(ReelGame.vintage.hitFrequency() == VintageSlot.hitFrequency())
        for c in 1...2 { #expect(ReelGame.vintage.returnToPlayer(coins: c) == VintageSlot.returnToPlayer(coins: c)) }
        var a = SplitMix64(seed: 5), b = SplitMix64(seed: 5)
        for _ in 0..<5000 {
            let s = ReelGame.classic.spin(using: &a)
            #expect(s == ReelSlot.spin(using: &b))
            let l = ReelSlot.line(stops: s), p = ReelSlot.pay(l), q = ReelGame.classic.evaluate(s, 3)
            #expect(ReelGame.classic.line(stops: s) == l.map(\.rawValue))
            #expect(q?.coins == p.map { $0.multiplier * 3 } && q?.name == p?.name)
            let v = ReelGame.vintage.spin(using: &a)
            #expect(v == VintageSlot.spin(using: &b))
            let w = VintageSlot.pay(VintageSlot.line(stops: v), coins: 2), x = ReelGame.vintage.evaluate(v, 2)
            #expect(x?.coins == w?.multiplier && x?.name == w?.name)
        }
    }

    /// Every win on every line is a row of the glass whose label the line matches, and no better row matches.
    /// (Double Gold's golds and any-position cherries are checked on their own.)
    @Test(arguments: [ReelGame.classic, .vintage, .liberty, .sevens]) func theGlassIsTheRules(_ g: ReelGame) {
        func matches(_ s: String, _ label: String) -> Bool {
            switch label {
            case "": true
            case "any:bar": s.lowercased().contains("bar")
            case "any:seven": s.lowercased().hasSuffix("seven")
            case let l where l.hasPrefix("any:"): s.hasPrefix(l.dropFirst(4))
            default: s == label
            }
        }
        for i in g.strips[0].indices { for j in g.strips[1].indices { for k in g.strips[2].indices {
            let line = g.line(stops: [i, j, k])
            let row = g.paytable.first { zip(line, $0.label).allSatisfy(matches) }
            for c in 1...g.maxCoins {
                let p = g.evaluate([i, j, k], c)
                if p?.coins != row?.coins[c - 1] || p?.name != row?.name { Issue.record("\(g.id) \(line)"); return }
            }
        } } }
    }

    @Test func libertyLines() {
        let g = ReelGame.liberty
        #expect(g.maxCoins == 1 && g.strips.allSatisfy { $0.count == 10 })
        #expect(pay(g, ["bell", "bell", "bell"]) == 50 && g.paytable[0].name == "Three bells")
        #expect(pay(g, ["horseshoe", "horseshoe", "star"]) == 8)
        #expect(pay(g, ["horseshoe", "horseshoe", "bell"]) == 4)
        #expect(pay(g, ["horseshoe", "bell", "star"]) == nil)
        #expect(pay(g, ["heart", "heart", "spade"]) == nil)
    }

    @Test func goldSubstitutesAndMultiplies() {
        let g = ReelGame.doubleGold
        #expect(g.strips.allSatisfy { $0.count == 22 && $0.filter { g.symbols[$0] == "wild" }.count == 1 })
        #expect((1...3).map { pay(g, ["wild", "wild", "wild"], $0) } == [1000, 2000, 3500])
        #expect(pay(g, ["seven", "seven", "seven"], 3) == 180)
        #expect(pay(g, ["wild", "seven", "seven"]) == 120)
        #expect(pay(g, ["wild", "seven", "wild"], 2) == 480)
        #expect(pay(g, ["bar3", "wild", "bar3"]) == 50)
        #expect(pay(g, ["bar1", "wild", "bar3"]) == 4)                 // mixed bars, doubled
        #expect(pay(g, ["bar1", "bar2", "bar3"]) == 2)
        #expect(pay(g, ["wild", "wild", "bar1"]) == 32)
        #expect(pay(g, ["wild", "wild", "cherry"]) == 40)
        #expect(pay(g, ["wild", "cherry", "blank"]) == 8)              // two cherries, doubled
        #expect(pay(g, ["blank", "cherry", "seven"]) == 1)             // a cherry counts on any reel
        #expect(pay(g, ["cherry", "blank", "cherry"]) == 4)
        #expect(pay(g, ["wild", "wild", "blank"]) == nil)
        #expect(pay(g, ["wild", "seven", "bar1"]) == nil)
        #expect(g.evaluate([0, 2, 4], 1)?.name.isEmpty != true)
    }

    @Test func sevensColours() {
        let g = ReelGame.sevens
        #expect((1...3).map { pay(g, ["redSeven", "whiteSeven", "goldSeven"], $0) } == [1000, 2000, 3500])
        #expect(pay(g, ["goldSeven", "whiteSeven", "redSeven"]) == 30)   // out of order: any sevens
        #expect(pay(g, ["goldSeven", "goldSeven", "goldSeven"]) == 200)
        #expect(pay(g, ["redBar", "whiteBar", "goldBar"], 2) == 100)
        #expect(pay(g, ["redBar", "redBar", "goldBar"]) == 10)
        #expect(pay(g, ["redBar", "whiteSeven", "goldBar"]) == 5)
        #expect(pay(g, ["goldBar", "goldSeven", "goldBar"]) == 3)
        #expect(pay(g, ["blank", "blank", "blank"], 3) == 3)
        #expect(pay(g, ["blank", "redSeven", "redSeven"]) == nil)
        #expect(pay(g, ["redBar", "redSeven", "goldBar"]) == nil)
    }
}
