import Testing
@testable import VideoSlotCore

@Suite struct VideoSlotGameTests {
    /// A window from three rows written left to right.
    func window(_ top: [VSymbol], _ middle: [VSymbol], _ bottom: [VSymbol]) -> [[VSymbol]] { (0..<5).map { [top[$0], middle[$0], bottom[$0]] } }

    func middle(_ g: VideoSlotGame, _ m: [VSymbol], bet: Int = 1, free: Bool = false) -> [LineWin] {
        // fillers that share nothing from reel to reel, so nothing else wins
        let w = window([.ace, .king, .queen, .jack, .ten], m, [.king, .ace, .ten, .queen, .jack])
        return g.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: bet, freeSpin: free).lineWins.filter { $0.line == 0 }
    }

    struct Expected { let base, total, triggerOdds, hit: Double; let lines: Int }
    static let expected: [String: Expected] = [
        "midnight": .init(base: 0.8212, total: 0.9508, triggerOdds: 164, hit: 0.37, lines: 20),
        "emperor": .init(base: 0.7270, total: 0.9489, triggerOdds: 78, hit: 0.22, lines: 25),
        "pharaoh": .init(base: 0.6336, total: 0.9516, triggerOdds: 82, hit: 0.31, lines: 20),
        "klondike": .init(base: 0.8302, total: 0.9462, triggerOdds: 230, hit: 0.14, lines: 20),
        "jewels": .init(base: 0.8325, total: 0.9496, triggerOdds: 124, hit: 0.475, lines: 10),
        "deepwater": .init(base: 0.7086, total: 0.9516, triggerOdds: 55, hit: 0.50, lines: 25),
        "orchard": .init(base: 0.9520, total: 0.9520, triggerOdds: .infinity, hit: 0.415, lines: 10),
    ]

    @Test(arguments: VideoSlotGame.all) func wellFormed(_ g: VideoSlotGame) {
        #expect(g.strips.count == 5 && g.lines == Self.expected[g.id]?.lines)
        #expect(Set(g.paylines).count == g.lines && g.paylines.allSatisfy { $0.count == 5 && $0.allSatisfy((0...2).contains) })
        for s in g.strips {
            #expect((30...45).contains(s.count))
            // scatters far enough apart that a window never shows two on one reel
            for i in s.indices where s[i] == .scatter { #expect(s[(i + 1) % s.count] != .scatter && s[(i + 2) % s.count] != .scatter) }
            if g.id != "emperor" { for i in s.indices { #expect(s[i] != s[(i + 1) % s.count], "\(g.id): stacked \(s[i])") } }
            for k in Set(s) {
                #expect(g.names[k] != nil)
                #expect(k == .scatter || k == .wild || g.paytable[k] != nil, "\(g.id): \(k) never pays")
            }
        }
        for (s, p) in g.paytable {
            #expect(s != .scatter && p.count == 3 && p[0] < p[1] && p[1] < p[2])
            #expect(g.strips.allSatisfy { $0.contains(s) })
        }
        for (a, b) in zip(VSymbol.high, VSymbol.high.dropFirst()) { #expect(g.paytable[a]![2] > g.paytable[b]![2]) }
        #expect(!g.feature.isEmpty && VSymbol.high.count == 5 && VSymbol.high.allSatisfy(\.isHigh))
    }

    @Test(arguments: VideoSlotGame.all) func exactReturn(_ g: VideoSlotGame) {
        let e = g.exactReturn(), x = Self.expected[g.id]!
        #expect(abs(e.base - x.base) < 0.0005, "\(g.id) base \(e.base)")
        #expect(abs(e.total - x.total) < 0.0005, "\(g.id) total \(e.total)")
        #expect(e.total >= 0.94 && e.total <= 0.96)
        #expect(g.hasFreeSpins ? abs(1 / e.freeSpinFrequency - x.triggerOdds) < 0.6 : e.freeSpinFrequency == 0, "\(g.id) 1 in \(1 / e.freeSpinFrequency)")
    }

    @Test(arguments: VideoSlotGame.all) func simulationAgrees(_ g: VideoSlotGame) {
        let e = g.exactReturn(), s = g.simulateReturn(spins: 10_000_000, seed: 2026), x = Self.expected[g.id]!
        #expect(abs(s.rtp - e.total) < 0.01, "\(g.id) simulated \(s.rtp), exact \(e.total)")
        #expect(abs(s.freeSpinFrequency - e.freeSpinFrequency) < 0.0005)
        #expect(abs(s.hitFrequency - x.hit) < 0.006, "\(g.id) hit \(s.hitFrequency)")
    }

    @Test(arguments: VideoSlotGame.all) func fastPathMatchesEvaluate(_ g: VideoSlotGame) {
        var a = SplitMix64(seed: 99), b = SplitMix64(seed: 99)
        var cells = [VSymbol](repeating: .ten, count: 15)
        for i in 0..<20_000 {
            let free = i % 2 == 1
            let r = g.evaluate(stops: g.spin(using: &a), betPerLine: 1, freeSpin: free)
            let q = g.quickSpin(&cells, freeSpin: free, using: &b)
            guard q.won == r.total && q.freeSpins == r.freeSpinsAwarded else { Issue.record("\(g.id) \(r.stops)"); return }
            #expect(r.paid == r.total * (free ? g.freeSpinMultiplier : 1))
            #expect(r.scatterPositions.count == r.scatterCount && r.scatterPositions.allSatisfy { r.window[$0.reel][$0.row] == .scatter })
            // every highlighted cell shows the symbol paid or a wild, and lies on its line
            for w in r.lineWins {
                #expect(w.positions.count == w.count && w.positions.allSatisfy { p in
                    let s = r.expandedReels.contains(p.reel) ? .wild : r.window[p.reel][p.row]
                    return (s == w.symbol || s == .wild) && g.paylines[w.line][p.reel] == p.row
                })
            }
        }
    }

    @Test func midnightIsVideoSlot() {
        let g = VideoSlotGame.midnight
        #expect(g.strips == VideoSlot.strips && g.paylines == VideoSlot.paylines && g.paytable == VideoSlot.paytable)
        #expect(g.scatterPays == VideoSlot.scatterPays && g.freeSpinAwards == VideoSlot.freeSpinAwards)
        #expect(g.freeSpinMultiplier == VideoSlot.freeSpinMultiplier && g.lines == VideoSlot.lines)
        #expect(g.exactReturn() == VideoSlot.exactReturn())
        #expect(g.simulateReturn(spins: 50_000, seed: 7) == VideoSlot.simulateReturn(spins: 50_000, seed: 7))
        #expect(g.evaluate(stops: [3, 9, 12, 5, 21], betPerLine: 2).lineWins == VideoSlot.evaluate(stops: [3, 9, 12, 5, 21], betPerLine: 2).lineWins)
    }

    @Test func emperorStacks() {
        for s in VideoSlotGame.emperor.strips {
            for h in VSymbol.high {
                let n = s.filter { $0 == h }.count
                #expect(n >= 3 && s.indices.contains { i in (0..<n).allSatisfy { s[(i + $0) % s.count] == h } }, "\(h) is one stack")
            }
        }
    }

    @Test func wildsSpreadInFreeSpinsOnly() {
        let g = VideoSlotGame.pharaoh
        #expect([0, 4].allSatisfy { !g.strips[$0].contains(.wild) } && g.paytable[.wild] == nil)
        // the wild is on the bottom row of reel 2, off the middle line
        let w = window([.ace, .king, .queen, .jack, .ten], [.koi, .ten, .koi, .ace, .queen], [.king, .wild, .ten, .queen, .jack])
        let paid = g.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: 1)
        #expect(paid.expandedReels.isEmpty && !paid.lineWins.contains { $0.line == 0 })
        let free = g.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: 1, freeSpin: true)
        #expect(free.expandedReels == [1] && free.window == w)
        #expect(free.lineWins.first { $0.line == 0 } == LineWin(line: 0, symbol: .koi, count: 3, pay: 25, positions: [(0, 1), (1, 1), (2, 1)]))
        // scatters under a spreading wild still count
        var v = w
        v[1][0] = .scatter; v[0][0] = .scatter; v[4][0] = .scatter
        let s = g.evaluate(window: v, stops: [0, 0, 0, 0, 0], betPerLine: 1, freeSpin: true)
        #expect(s.expandedReels == [1] && s.scatterCount == 3 && s.scatterPay == 2 * 20 && s.freeSpinsAwarded == 10)
    }

    @Test func nuggetsDouble() {
        let g = VideoSlotGame.klondike
        #expect(middle(g, [.ruby, .ruby, .ruby, .ace, .ten]).first?.pay == 40)
        let one = middle(g, [.ruby, .wild, .ruby, .ace, .ten], bet: 3).first
        #expect(one?.pay == 240 && one?.multiplier == 2 && one?.count == 3)
        #expect(middle(g, [.wild, .wild, .ruby, .ace, .ten]).first?.pay == 80)       // once, however many
        #expect(middle(g, [.wild, .wild, .wild, .ace, .ten]).first == LineWin(line: 0, symbol: .wild, count: 3, pay: 200, positions: [(0, 1), (1, 1), (2, 1)]))
        #expect(middle(g, [.wild, .wild, .wild, .ruby, .ten]).first?.pay == 300)     // four rubies doubled beat three nuggets
        #expect(middle(g, [.ace, .ace, .ace, .koi, .ten]).isEmpty)                   // three royals pay nothing
        #expect(middle(g, [.ace, .ace, .wild, .ace, .ten]).first?.pay == 100)
        #expect(g.evaluate(stops: [0, 0, 0, 0, 0], betPerLine: 1, freeSpin: true).multiplier == 3)
    }

    @Test func jewelsPayBothWays() {
        let g = VideoSlotGame.jewels
        #expect(g.paysBothWays && g.strips.enumerated().allSatisfy { $1.contains(.wild) == ($0 == 2) })
        #expect(g.strips.allSatisfy { $0.allSatisfy { !$0.isRoyal } })
        let right = middle(g, [.koi, .jade, .ruby, .ruby, .ruby])
        #expect(right == [LineWin(line: 0, symbol: .ruby, count: 3, pay: 8, positions: [(4, 1), (3, 1), (2, 1)], fromRight: true)])
        #expect(middle(g, [.ruby, .ruby, .ruby, .jade, .koi]) == [LineWin(line: 0, symbol: .ruby, count: 3, pay: 8, positions: [(0, 1), (1, 1), (2, 1)])])
        // the crown in the middle completes both sides
        let both = middle(g, [.jade, .jade, .wild, .lotus, .lotus])
        #expect(both.map(\.pay) == [10, 6] && both.map(\.fromRight) == [false, true])
        // five of a kind is one win; four in a row from one side is not a win from the other
        #expect(middle(g, [.koi, .koi, .wild, .koi, .koi]).map(\.pay) == [60])
        #expect(middle(g, [.koi, .koi, .koi, .koi, .jade]).map(\.pay) == [15])
        #expect(middle(g, [.jade, .koi, .koi, .koi, .ruby]).isEmpty)
        // other machines pay from the left only
        #expect(middle(.orchard, [.koi, .jade, .ruby, .ruby, .ruby]).isEmpty)
    }

    @Test func twoPearlsRetrigger() {
        let g = VideoSlotGame.deepwater
        var w = window([.ace, .king, .queen, .jack, .ace], [.koi, .jade, .ruby, .lotus, .ingot], [.king, .ace, .jack, .queen, .jack])
        w[1][0] = .scatter; w[3][2] = .scatter
        func e(_ free: Bool) -> SpinResult { g.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: 1, freeSpin: free) }
        #expect(e(false).freeSpinsAwarded == 0 && e(true).freeSpinsAwarded == 2 && e(true).scatterPay == 0)
        w[0][0] = .scatter
        #expect(e(false).freeSpinsAwarded == 6 && e(true).freeSpinsAwarded == 6 && e(true).scatterPay == 25 && e(true).multiplier == 2)
        // elsewhere two scatters add nothing
        #expect(VideoSlotGame.all.filter { $0.id != "deepwater" }.allSatisfy { $0.retriggerAwards == [0] + $0.freeSpinAwards })
    }

    @Test func orchardHasNoFreeSpins() {
        let g = VideoSlotGame.orchard
        #expect(!g.hasFreeSpins && g.strips.allSatisfy { $0.filter { $0 == .scatter }.count == 2 && $0.allSatisfy { !$0.isRoyal } })
        var w = window([.ingot, .jade, .ruby, .lotus, .koi], [.koi, .ingot, .jade, .ruby, .lotus], [.lotus, .koi, .ingot, .jade, .ruby])
        for r in 0..<4 { w[r][r % 3] = .scatter }
        let r = g.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: 5)
        #expect(r.scatterCount == 4 && r.scatterPay == 10 * 5 * 10 && r.freeSpinsAwarded == 0)
    }
}
