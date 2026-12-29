import Foundation

/// A five-reel, three-row video slot. Pure logic: no rendering. `VideoSlotGames.swift` holds the machines.
///
/// Rules every machine shares:
/// - Each reel is a printed strip and each stop is equally likely; the three visible rows are the stop
///   and the two below it (wrapping round the strip).
/// - Every line is always played: the total bet is `bet per line × lines`. A line pays 3, 4 or 5
///   consecutive matching symbols from reel 1 (`paytable`, multiples of the bet per line). The wild
///   substitutes for everything except the scatter. A line that starts with wilds pays the better of
///   the wild win and the symbol win it completes. Only the highest win per line is paid.
/// - Scatters pay anywhere in the window: `scatterPays` × the total bet for 3 / 4 / 5, and award
///   `freeSpinAwards` free spins. Free spins play the same reels at the same bet, everything they win
///   is multiplied by `freeSpinMultiplier`, and they can retrigger (`retriggerAwards`).
///
/// What a machine may add: wins counted from both ends (`paysBothWays`), wilds that multiply the
/// wins they help (`wildMultiplier`), and wilds that fill their reel in free spins (`expandingWilds`).
/// A spin depends only on the stops and on whether it is a free spin, so there is no other state to
/// carry and every return is computed exactly from the strips (`exactReturn`).
public struct VideoSlotGame: Sendable, Identifiable {
    public static let reels = 5, rows = 3

    public let id: String
    public let title: String
    /// The reel strips, top to bottom as they pass the window.
    public let strips: [[VSymbol]]
    /// The lines, each the row (0 top, 1 middle, 2 bottom) on reels 1…5.
    public let paylines: [[Int]]
    /// Pays for 3, 4, 5 of a kind, multiples of the bet per line. 0 = that count doesn't pay. Symbols
    /// not on this machine are absent, and so is a wild that has no win of its own.
    public let paytable: [VSymbol: [Int]]
    /// Scatter pays, multiples of the total bet, for 3, 4, 5 anywhere.
    public let scatterPays: [Int]
    /// Free spins awarded for 3, 4, 5 scatters in a paid spin (all 0: the machine has no free spins).
    public let freeSpinAwards: [Int]
    /// Free spins added for 2, 3, 4, 5 scatters during a free spin.
    public let retriggerAwards: [Int]
    /// Every win in a free spin is multiplied by this.
    public let freeSpinMultiplier: Int
    /// Lines also pay from reel 5 leftwards. Five of a kind is one win, not two.
    public let paysBothWays: Bool
    /// A symbol win that uses at least one wild is multiplied by this (once, however many wilds).
    public let wildMultiplier: Int
    /// In free spins, a wild anywhere on a reel fills all three rows of it before the lines are paid.
    /// Scatters it covers still count.
    public let expandingWilds: Bool
    /// The symbols as this machine calls them.
    public let names: [VSymbol: String]
    /// One plain sentence: what makes this machine different.
    public let feature: String

    public var lines: Int { paylines.count }
    public var hasFreeSpins: Bool { freeSpinAwards.contains { $0 > 0 } }

    // Pays indexed by raw value × 3 (scatter all zero), and strips with the first two stops repeated
    // at the end, for the hot loops.
    private let payRows: [Int]
    private let wrapped: [[VSymbol]]

    init(id: String, title: String, strips: [[VSymbol]], paylines: [[Int]], paytable: [VSymbol: [Int]],
         scatterPays: [Int], freeSpinAwards: [Int], retriggerAwards: [Int]? = nil, freeSpinMultiplier: Int,
         paysBothWays: Bool = false, wildMultiplier: Int = 1, expandingWilds: Bool = false,
         names: [VSymbol: String], feature: String) {
        precondition(strips.count == Self.reels && strips.allSatisfy { $0.count >= Self.rows })
        precondition(scatterPays.count == 3 && freeSpinAwards.count == 3 && (retriggerAwards?.count ?? 4) == 4)
        self.id = id; self.title = title; self.strips = strips; self.paylines = paylines; self.paytable = paytable
        self.scatterPays = scatterPays; self.freeSpinAwards = freeSpinAwards
        self.retriggerAwards = retriggerAwards ?? [0] + freeSpinAwards
        self.freeSpinMultiplier = freeSpinMultiplier
        self.paysBothWays = paysBothWays; self.wildMultiplier = wildMultiplier; self.expandingWilds = expandingWilds
        self.names = names; self.feature = feature
        payRows = VSymbol.allCases.flatMap { paytable[$0] ?? [0, 0, 0] }
        wrapped = strips.map { $0 + $0.prefix(Self.rows - 1) }
    }

    /// This machine's name for a symbol.
    public func name(_ s: VSymbol) -> String { names[s] ?? s.description }

    /// The authoritative outcome: one uniformly random stop per reel, decided before the reels move.
    public func spin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        strips.map { Int.random(in: 0..<$0.count, using: &rng) }
    }

    /// What the window shows for the given stops, [reel][row].
    public func window(stops: [Int]) -> [[VSymbol]] {
        precondition(stops.count == Self.reels)
        return (0..<Self.reels).map { r in (0..<Self.rows).map { wrapped[r][stops[r] + $0] } }
    }

    // MARK: settling

    typealias Win = (symbol: VSymbol, count: Int, multiple: Int, multiplier: Int)

    /// The best win counted from position 0, given the symbol at position 0…4. `multiple` is of the
    /// line bet and includes the wild multiplier.
    @inline(__always)
    private func bestRun(_ at: (Int) -> VSymbol) -> Win? {
        var w = 0
        while w < Self.reels && at(w) == .wild { w += 1 }
        let wildPay = w >= 3 ? payRows[VSymbol.wild.rawValue * 3 + w - 3] : 0
        var best: Win? = wildPay > 0 ? (.wild, w, wildPay, 1) : nil
        if w < Self.reels, at(w) != .scatter {
            let x = at(w)
            var n = w + 1
            var helped = w > 0
            while n < Self.reels {
                let s = at(n)
                if s == .wild { helped = true } else if s != x { break }
                n += 1
            }
            if n >= 3 {
                let m = helped ? wildMultiplier : 1
                let p = payRows[x.rawValue * 3 + n - 3] * m
                if p > 0 && p >= wildPay { best = (x, n, p, m) }   // ties go to the longer symbol win
            }
        }
        return best
    }

    /// What one line pays: from the left, and on a both-ways machine also from the right. When either
    /// is five of a kind the line is one win, the better of the two.
    @inline(__always)
    private func lineWin(_ at: (Int) -> VSymbol) -> (left: Win?, right: Win?) {
        let l = bestRun(at)
        guard paysBothWays, let r = bestRun({ at(Self.reels - 1 - $0) }) else { return (l, nil) }
        guard let left = l else { return (nil, r) }
        if left.count == Self.reels || r.count == Self.reels {
            return left.multiple >= r.multiple ? (left, nil) : (nil, r)
        }
        return (left, r)
    }

    @inline(__always)
    private func scatterResult(_ count: Int, freeSpin: Bool) -> (multiple: Int, freeSpins: Int) {
        let n = min(count, 5)
        let pay = n >= 3 ? scatterPays[n - 3] : 0
        if freeSpin { return (pay, n >= 2 ? retriggerAwards[n - 2] : 0) }
        return (pay, n >= 3 ? freeSpinAwards[n - 3] : 0)
    }

    /// Settle a spin: every line, the scatters, free spins awarded. Credits are for `betPerLine` on
    /// each line. Pass `freeSpin: true` for a free spin: its wilds may expand (`expandedReels`), its
    /// retriggers follow `retriggerAwards`, and `SpinResult.multiplier` carries the free-spin multiplier
    /// (`total` stays unmultiplied, `paid` is what the player gets).
    public func evaluate(stops: [Int], betPerLine: Int, freeSpin: Bool = false) -> SpinResult {
        evaluate(window: window(stops: stops), stops: stops, betPerLine: betPerLine, freeSpin: freeSpin)
    }

    /// Settle any 5 × 3 window (used by `evaluate(stops:)`, and by tests for windows the strips can't show).
    func evaluate(window w: [[VSymbol]], stops: [Int], betPerLine: Int, freeSpin: Bool = false) -> SpinResult {
        precondition(w.count == Self.reels && w.allSatisfy { $0.count == Self.rows })
        let expanded = freeSpin && expandingWilds ? w.indices.filter { w[$0].contains(.wild) } : []
        var played = w
        for r in expanded { played[r] = [.wild, .wild, .wild] }

        var wins: [LineWin] = []
        for (i, line) in paylines.enumerated() {
            let (l, r) = lineWin { played[$0][line[$0]] }
            if let l {
                wins.append(LineWin(line: i, symbol: l.symbol, count: l.count, pay: l.multiple * betPerLine,
                                    positions: (0..<l.count).map { (reel: $0, row: line[$0]) }, multiplier: l.multiplier))
            }
            if let r {
                wins.append(LineWin(line: i, symbol: r.symbol, count: r.count, pay: r.multiple * betPerLine,
                                    positions: (0..<r.count).map { (reel: Self.reels - 1 - $0, row: line[Self.reels - 1 - $0]) },
                                    multiplier: r.multiplier, fromRight: true))
            }
        }
        let scatters = w.reduce(0) { $0 + $1.filter { $0 == .scatter }.count }
        let s = scatterResult(scatters, freeSpin: freeSpin)
        return SpinResult(stops: stops, window: w, lineWins: wins, scatterCount: scatters,
                          scatterPay: s.multiple * betPerLine * lines, freeSpinsAwarded: s.freeSpins,
                          multiplier: freeSpin ? freeSpinMultiplier : 1, expandedReels: expanded)
    }

    // MARK: returns

    /// One spin without building the result: (won, in units of the bet per line and before the
    /// free-spin multiplier; free spins awarded).
    @inline(__always)
    func quickSpin<G: RandomNumberGenerator>(_ cells: inout [VSymbol], freeSpin: Bool = false, using rng: inout G) -> (won: Int, freeSpins: Int) {
        var scatters = 0
        for r in 0..<Self.reels {
            let strip = wrapped[r]
            let stop = Int.random(in: 0..<(strip.count - (Self.rows - 1)), using: &rng)
            var wild = false
            for row in 0..<Self.rows {
                let s = strip[stop + row]
                cells[r * Self.rows + row] = s
                if s == .scatter { scatters += 1 } else if s == .wild { wild = true }
            }
            if wild && freeSpin && expandingWilds { for row in 0..<Self.rows { cells[r * Self.rows + row] = .wild } }
        }
        var won = 0
        for line in paylines {
            let (l, r) = lineWin { cells[$0 * Self.rows + line[$0]] }
            won += (l?.multiple ?? 0) + (r?.multiple ?? 0)
        }
        let s = scatterResult(scatters, freeSpin: freeSpin)
        return (won + s.multiple * lines, s.freeSpins)
    }

    /// Long-run return including free spins (with retriggers), estimated by simulation with a fixed seed.
    /// Not computed at app start. `rtp` is per credit bet; `hitFrequency` the share of paid spins that
    /// pay anything; `freeSpinFrequency` the share of paid spins that trigger free spins.
    public func simulateReturn(spins: Int, seed: UInt64) -> (rtp: Double, hitFrequency: Double, freeSpinFrequency: Double) {
        var rng = SeededGenerator(seed: seed)
        var cells = [VSymbol](repeating: .ten, count: Self.reels * Self.rows)
        var won = 0, hits = 0, triggers = 0
        for _ in 0..<spins {
            let base = quickSpin(&cells, using: &rng)
            won += base.won
            if base.won > 0 { hits += 1 }
            guard base.freeSpins > 0 else { continue }
            triggers += 1
            var left = base.freeSpins
            while left > 0 {
                left -= 1
                let f = quickSpin(&cells, freeSpin: true, using: &rng)
                won += f.won * freeSpinMultiplier
                left += f.freeSpins
            }
        }
        let n = Double(max(spins, 1))
        return (Double(won) / (n * Double(lines)), Double(hits) / n, Double(triggers) / n)
    }

    /// Exact long-run return per credit bet, from the strips. A line sees one cell per reel and the
    /// reels are independent, so what a line returns is a weighted sum over symbol combinations: by
    /// symbol counts per reel, or, when wilds expand, by counting for each row the stops that show
    /// each symbol there once the wild has spread. Scatters per reel are independent too.
    ///
    /// With B the return of a paid spin, F that of a free spin (multiplied), A the expected free spins
    /// a paid spin awards and R those a free spin adds, total = B + A × F / (1 − R). `freeSpinFrequency`
    /// is the exact chance that a paid spin triggers free spins.
    public func exactReturn() -> (base: Double, total: Double, freeSpinFrequency: Double) {
        let base = lineReturn(freeSpin: false)
        let free = expandingWilds ? lineReturn(freeSpin: true) : base

        // distribution of scatters in the window
        var dist = [1.0]
        for s in strips {
            var perReel = [Double](repeating: 0, count: Self.rows + 1)
            for stop in s.indices {
                let k = (0..<Self.rows).filter { s[(stop + $0) % s.count] == .scatter }.count
                perReel[k] += 1 / Double(s.count)
            }
            var next = [Double](repeating: 0, count: dist.count + Self.rows)
            for (i, p) in dist.enumerated() { for (k, q) in perReel.enumerated() { next[i + k] += p * q } }
            dist = next
        }
        var scatter = 0.0, awards = 0.0, retriggers = 0.0, trigger = 0.0
        for (k, p) in dist.enumerated() {
            let s = scatterResult(k, freeSpin: false)
            scatter += p * Double(s.multiple)
            awards += p * Double(s.freeSpins)
            if s.freeSpins > 0 { trigger += p }
            retriggers += p * Double(scatterResult(k, freeSpin: true).freeSpins)
        }
        let paid = base + scatter, freeSpin = (free + scatter) * Double(freeSpinMultiplier)
        return (paid, paid + awards * freeSpin / (1 - retriggers), trigger)
    }

    /// Expected line pays of one spin per credit of the total bet (the average over the lines of what
    /// each returns per line bet), before the free-spin multiplier.
    private func lineReturn(freeSpin: Bool) -> Double {
        let n = VSymbol.allCases.count
        let expand = freeSpin && expandingWilds
        /// Stops of reel r showing symbol k on the given row.
        func counts(_ r: Int, _ row: Int) -> [Int] {
            var c = [Int](repeating: 0, count: n)
            for stop in strips[r].indices {
                let cells = wrapped[r][stop..<(stop + Self.rows)]
                c[expand && cells.contains(.wild) ? VSymbol.wild.rawValue : cells[stop + row].rawValue] += 1
            }
            return c
        }
        let combos = strips.reduce(1.0) { $0 * Double($1.count) }
        func returned(_ weights: [[Int]]) -> Double {
            var sum = 0.0
            var sym = [VSymbol](repeating: .ten, count: Self.reels)
            func walk(_ r: Int, _ weight: Int) {
                if r == Self.reels {
                    let (left, right) = lineWin { sym[$0] }
                    sum += Double(weight * ((left?.multiple ?? 0) + (right?.multiple ?? 0)))
                    return
                }
                for k in 0..<n where weights[r][k] > 0 {
                    sym[r] = VSymbol(rawValue: k)!
                    walk(r + 1, weight * weights[r][k])
                }
            }
            walk(0, 1)
            return sum / combos
        }
        // Unless wilds expand every row of a reel shows each symbol equally often, so all lines return the same.
        guard expand else { return returned((0..<Self.reels).map { counts($0, 0) }) }
        return paylines.reduce(0) { sum, line in sum + returned((0..<Self.reels).map { counts($0, line[$0]) }) } / Double(lines)
    }
}
