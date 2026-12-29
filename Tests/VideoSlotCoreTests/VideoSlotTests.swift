import Testing
@testable import VideoSlotCore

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

@Suite struct VideoSlotTests {
    /// A window from three rows written left to right (top, middle, bottom). The top and bottom
    /// fillers differ on every reel so they rarely make wins of their own.
    func window(top: [VSymbol] = [.ace, .king, .queen, .jack, .ten],
                middle: [VSymbol],
                bottom: [VSymbol] = [.koi, .lotus, .ruby, .jade, .ingot]) -> [[VSymbol]] {
        (0..<5).map { [top[$0], middle[$0], bottom[$0]] }
    }

    func evaluate(_ w: [[VSymbol]], bet: Int = 1) -> SpinResult { VideoSlot.evaluate(window: w, stops: [0, 0, 0, 0, 0], betPerLine: bet) }

    func middleLine(_ middle: [VSymbol], bet: Int = 1) -> LineWin? {
        evaluate(window(middle: middle), bet: bet).lineWins.first { $0.line == 0 }
    }

    @Test func stripsAndLines() {
        #expect(VideoSlot.strips.count == 5)
        for (r, s) in VideoSlot.strips.enumerated() {
            #expect(s.count >= 30 && s.count <= 40)
            #expect(s.filter { $0 == .scatter }.count == 1)
            #expect(s.filter { $0 == .wild }.count == [1, 2, 3, 2, 1][r])
            #expect(Set(s) == Set(VSymbol.allCases), "every symbol on reel \(r + 1)")
            for i in s.indices { #expect(s[i] != s[(i + 1) % s.count], "stacked \(s[i]) on reel \(r + 1)") }
        }
        #expect(VideoSlot.paylines.count == 20)
        #expect(Set(VideoSlot.paylines).count == 20)
        #expect(VideoSlot.paylines.allSatisfy { $0.count == 5 && $0.allSatisfy { (0...2).contains($0) } })
        #expect(VideoSlot.paylines[0] == [1, 1, 1, 1, 1] && VideoSlot.paylines[1] == [0, 0, 0, 0, 0] && VideoSlot.paylines[2] == [2, 2, 2, 2, 2])
        for s in VSymbol.allCases where s != .scatter {
            let p = VideoSlot.paytable[s]!
            #expect(p.count == 3 && p[0] < p[1] && p[1] < p[2])
            #expect(p[2] <= VideoSlot.paytable[.wild]![2])
        }
        #expect(VideoSlot.paytable[.scatter] == nil)
    }

    @Test func windowFollowsTheStops() {
        let stops = [0, 33, 34, 5, 32]
        let r = VideoSlot.evaluate(stops: stops, betPerLine: 1)
        #expect(r.window.count == 5 && r.window.allSatisfy { $0.count == 3 })
        for reel in 0..<5 {
            let s = VideoSlot.strips[reel]
            for row in 0..<3 { #expect(r.window[reel][row] == s[(stops[reel] + row) % s.count]) }
        }
        #expect(r.stops == stops)
    }

    @Test func plainAndWildLines() {
        #expect(middleLine([.koi, .koi, .koi, .ace, .ten]) == LineWin(line: 0, symbol: .koi, count: 3, pay: 20,
                                                                     positions: [(0, 1), (1, 1), (2, 1)]))
        #expect(middleLine([.koi, .wild, .koi, .wild, .ace])?.count == 4)
        #expect(middleLine([.koi, .wild, .koi, .wild, .ace])?.pay == 60)
        #expect(middleLine([.ten, .wild, .wild, .wild, .ten], bet: 5)?.pay == 500)       // five tens via wilds
        #expect(middleLine([.koi, .koi, .ruby, .koi, .koi]) == nil)                     // must be consecutive from reel 1
        #expect(middleLine([.ace, .koi, .koi, .koi, .koi]) == nil)
    }

    @Test func leadingWildsPayTheBetterWin() {
        // wild 3 (100) beats ten 4 (20)
        let a = middleLine([.wild, .wild, .wild, .ten, .ace])
        #expect(a?.symbol == .wild && a?.count == 3 && a?.pay == 100)
        // ingot 4 (200) beats wild 3 (100)
        let b = middleLine([.wild, .wild, .wild, .ingot, .ace])
        #expect(b?.symbol == .ingot && b?.count == 4 && b?.pay == 200)
        // ingot 5 (750) beats wild 4 (500); koi 5 (200) does not
        let c = middleLine([.wild, .wild, .wild, .wild, .ingot])
        #expect(c?.symbol == .ingot && c?.count == 5 && c?.pay == 750)
        let d = middleLine([.wild, .wild, .wild, .wild, .koi])
        #expect(d?.symbol == .wild && d?.count == 4 && d?.pay == 500)
        // a lone leading wild just helps the symbol
        let e = middleLine([.wild, .jade, .jade, .ace, .ace])
        #expect(e?.symbol == .jade && e?.count == 3 && e?.pay == 40)
    }

    @Test func wildOnlyLine() {
        let w = middleLine([.wild, .wild, .wild, .wild, .wild], bet: 2)
        #expect(w?.symbol == .wild && w?.count == 5 && w?.pay == 2000)
        #expect(w?.positions.map { $0.row } == [1, 1, 1, 1, 1])
    }

    @Test func scatterIsNotSubstituted() {
        #expect(middleLine([.scatter, .wild, .wild, .koi, .ace]) == nil)
        #expect(middleLine([.koi, .koi, .scatter, .koi, .koi]) == nil)
        #expect(middleLine([.koi, .wild, .scatter, .koi, .koi]) == nil)
        let w = middleLine([.wild, .wild, .wild, .scatter, .ace])                         // wilds pay as themselves
        #expect(w?.symbol == .wild && w?.count == 3)
        let r = evaluate(window(middle: [.scatter, .wild, .wild, .wild, .scatter]))
        #expect(r.scatterCount == 2 && r.scatterPay == 0 && r.freeSpinsAwarded == 0)     // wilds aren't gongs
    }

    @Test func scattersPayAnywhere() {
        var w = window(middle: [.ace, .king, .queen, .jack, .ten])
        w[0][0] = .scatter; w[2][2] = .scatter; w[4][1] = .scatter
        let three = evaluate(w, bet: 3)
        #expect(three.scatterCount == 3 && three.scatterPay == 2 * 3 * 20 && three.freeSpinsAwarded == 8)
        w[1][2] = .scatter
        let four = evaluate(w, bet: 1)
        #expect(four.scatterCount == 4 && four.scatterPay == 200 && four.freeSpinsAwarded == 12)
        w[3][0] = .scatter
        let five = evaluate(w, bet: 1)
        #expect(five.scatterCount == 5 && five.scatterPay == 1000 && five.freeSpinsAwarded == 15)
        #expect(five.total == five.scatterPay + five.lineWins.reduce(0) { $0 + $1.pay })
    }

    @Test func onlyTheBestWinPerLineAndPositionsFollowTheLine() {
        // V line (3): rows 0,1,2,1,0
        var w = window(middle: [.ace, .lotus, .queen, .lotus, .ten])
        w[0][0] = .lotus; w[2][2] = .wild; w[4][0] = .lotus
        let r = evaluate(w)
        let v = r.lineWins.filter { $0.line == 3 }
        #expect(v.count == 1)
        #expect(v.first == LineWin(line: 3, symbol: .lotus, count: 5, pay: 250,
                                   positions: [(0, 0), (1, 1), (2, 2), (3, 1), (4, 0)]))
        #expect(Set(r.lineWins.map { $0.line }).count == r.lineWins.count)
    }

    @Test func fastPathMatchesEvaluate() {
        var a = SplitMix64(seed: 99), b = SplitMix64(seed: 99)
        var cells = [VSymbol](repeating: .ten, count: 15)
        for _ in 0..<50_000 {
            let r = VideoSlot.evaluate(stops: VideoSlot.spin(using: &a), betPerLine: 1)
            let q = VideoSlot.quickSpin(&cells, using: &b)
            #expect(q.won == r.total && q.freeSpins == r.freeSpinsAwarded)
            if q.won != r.total { break }
        }
    }

    @Test func exactReturnIsInBand() {
        let e = VideoSlot.exactReturn()
        #expect(abs(e.base - 0.8212) < 0.0005, "base \(e.base)")
        #expect(abs(e.total - 0.9508) < 0.0005, "total \(e.total)")
        #expect(e.total >= 0.94 && e.total <= 0.96)
        #expect(1 / e.freeSpinFrequency > 120 && 1 / e.freeSpinFrequency < 200)
    }

    @Test func simulationMatchesTheMaths() {
        let s = VideoSlot.simulateReturn(spins: 2_000_000, seed: 2024)
        let e = VideoSlot.exactReturn()
        #expect(s.rtp >= 0.94 && s.rtp <= 0.96, "rtp \(s.rtp)")
        #expect(abs(s.rtp - e.total) < 0.01)
        #expect(s.hitFrequency >= 0.25 && s.hitFrequency <= 0.40, "hit \(s.hitFrequency)")
        #expect(1 / s.freeSpinFrequency >= 120 && 1 / s.freeSpinFrequency <= 200, "free spins 1 in \(1 / s.freeSpinFrequency)")
        #expect(abs(s.freeSpinFrequency - e.freeSpinFrequency) < 0.0005)
        // reproducible
        #expect(VideoSlot.simulateReturn(spins: 10_000, seed: 7) == VideoSlot.simulateReturn(spins: 10_000, seed: 7))
    }
}
