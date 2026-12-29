import Foundation

/// "Jade Palace": a five-reel, three-row video slot with 20 fixed paylines. Pure logic: no rendering.
///
/// - Every reel is a strip of 33–35 stops; each stop is equally likely and the three visible rows
///   are the stop and the two below it (wrapping round the strip).
/// - 20 fixed lines, `bet per line × 20` staked per spin. A line pays left to right from reel 1 for
///   3, 4 or 5 consecutive matching symbols (`paytable`, multiples of the bet per line). The golden
///   pearl (wild) substitutes for every symbol except the gong. A line that starts with wilds pays
///   the better of the wild win and the symbol win it completes; only the highest win per line is paid.
/// - The bronze gong (scatter) pays anywhere in the window: 3 / 4 / 5 gongs pay 2× / 10× / 50× the
///   total bet and award 8 / 12 / 15 free spins. Free spins play the same reels at the same bet, all
///   their wins tripled, and can retrigger.
/// - Return to player, exact from the strips: 82.12 % in the base game, 95.08 % including free
///   spins (`exactReturn`). Hit frequency about 37 %, free spins about 1 in 164 spins.
public enum VSymbol: Int, CaseIterable, Sendable, CustomStringConvertible {
    /// Golden pearl: substitutes for everything except the scatter. Appears on every reel, but
    /// only once on reels 1 and 5 (two or three times on reels 2–4).
    case wild
    /// Bronze gong: pays anywhere, 3+ trigger free spins.
    case scatter
    case ingot, jade, ruby, lotus, koi
    case ace, king, queen, jack, ten

    /// The five picture symbols, dearest first: "high 1" … "high 5" of every machine. Each game gives
    /// them its own names and artwork (`VideoSlotGame.names`).
    public static let high: [VSymbol] = [.ingot, .jade, .ruby, .lotus, .koi]

    public var isHigh: Bool { (VSymbol.ingot.rawValue...VSymbol.koi.rawValue).contains(rawValue) }
    public var isRoyal: Bool { rawValue >= VSymbol.ace.rawValue }

    public var description: String {
        switch self {
        case .wild: return "Golden pearl"
        case .scatter: return "Bronze gong"
        case .ingot: return "Gold ingot"
        case .jade: return "Jade seal"
        case .ruby: return "Ruby"
        case .lotus: return "Lotus"
        case .koi: return "Koi"
        case .ace: return "A"
        case .king: return "K"
        case .queen: return "Q"
        case .jack: return "J"
        case .ten: return "10"
        }
    }
}

/// One paying line.
public struct LineWin: Sendable, Equatable {
    /// Index into the game's `paylines`.
    public let line: Int
    /// The symbol paid (`.wild` for a pure wild win).
    public let symbol: VSymbol
    /// 3, 4 or 5.
    public let count: Int
    /// Credits, for the bet per line given to `evaluate`. Already includes `multiplier`.
    public let pay: Int
    /// The cells that make the win, starting from the side it is counted from (row 0 = top).
    public let positions: [(reel: Int, row: Int)]
    /// What wilds in this win multiplied it by (1 except on machines whose wilds multiply).
    public let multiplier: Int
    /// Counted from reel 5 leftwards (only on machines that pay both ways).
    public let fromRight: Bool

    public init(line: Int, symbol: VSymbol, count: Int, pay: Int, positions: [(reel: Int, row: Int)],
                multiplier: Int = 1, fromRight: Bool = false) {
        self.line = line; self.symbol = symbol; self.count = count; self.pay = pay; self.positions = positions
        self.multiplier = multiplier; self.fromRight = fromRight
    }

    public static func == (a: LineWin, b: LineWin) -> Bool {
        a.line == b.line && a.symbol == b.symbol && a.count == b.count && a.pay == b.pay
            && a.multiplier == b.multiplier && a.fromRight == b.fromRight
            && a.positions.count == b.positions.count
            && zip(a.positions, b.positions).allSatisfy { $0.reel == $1.reel && $0.row == $1.row }
    }
}

public struct SpinResult: Sendable {
    /// Stop index per reel: the top row shows `strips[r][stops[r]]`, the rows below stops+1, stops+2 (wrapping).
    public let stops: [Int]
    /// [reel][row], 5 × 3, row 0 at the top. Always the symbols as the strips land, before any
    /// wild expands (`expandedReels`).
    public let window: [[VSymbol]]
    public let lineWins: [LineWin]
    public let scatterCount: Int
    /// Credits: total bet × the game's `scatterPays` for 3 / 4 / 5 scatters (2 / 10 / 50 on `VideoSlot`).
    public let scatterPay: Int
    /// Free spins won by this spin: 8 / 12 / 15 for 3 / 4 / 5 gongs on `VideoSlot`, also during free
    /// spins (a retrigger).
    public let freeSpinsAwarded: Int
    /// What `total` is multiplied by when the spin is paid: the game's free-spin multiplier for a
    /// spin evaluated as a free spin, otherwise 1.
    public let multiplier: Int
    /// Reels whose wild has spread over all three rows for this spin (empty on most spins).
    public let expandedReels: [Int]

    /// Line wins + scatter pay, before any free-spin multiplier.
    public var total: Int { lineWins.reduce(0) { $0 + $1.pay } + scatterPay }
    /// Credits actually paid: `total` × `multiplier`.
    public var paid: Int { total * multiplier }
    /// Every cell showing a scatter, for highlighting.
    public var scatterPositions: [(reel: Int, row: Int)] {
        window.indices.flatMap { r in window[r].indices.filter { window[r][$0] == .scatter }.map { (reel: r, row: $0) } }
    }

    public init(stops: [Int], window: [[VSymbol]], lineWins: [LineWin], scatterCount: Int, scatterPay: Int, freeSpinsAwarded: Int,
                multiplier: Int = 1, expandedReels: [Int] = []) {
        self.stops = stops; self.window = window; self.lineWins = lineWins
        self.scatterCount = scatterCount; self.scatterPay = scatterPay; self.freeSpinsAwarded = freeSpinsAwarded
        self.multiplier = multiplier; self.expandedReels = expandedReels
    }
}

/// The original machine under its own name. The strips, lines and pays live here; the rules are the
/// ones every five-reel game shares, run by `VideoSlotGame.midnight`.
public enum VideoSlot {
    public static let reels = 5, rows = 3, lines = 20
    public static let freeSpinMultiplier = 3

    /// Gong pays, multiples of the total bet, for 3, 4, 5 gongs anywhere.
    public static let scatterPays = [2, 10, 50]
    /// Free spins awarded for 3, 4, 5 gongs anywhere.
    public static let freeSpinAwards = [8, 12, 15]

    /// The reel strips, top to bottom as they pass the window. Per reel: one gong; wilds 1 / 2 / 3 / 2 / 1;
    /// 2 ingots, 2 jades, 3 rubies, 3 lotuses, 3 kois and 3–4 of each royal.
    public static let strips: [[VSymbol]] = [
        [.ace, .king, .queen, .ruby, .lotus, .koi, .jack, .ten, .ingot, .jade, .ace, .king, .queen, .wild, .scatter, .ruby,
         .lotus, .koi, .jack, .ten, .ace, .king, .queen, .ingot, .jade, .ruby, .lotus, .koi, .jack, .ten, .ace, .king, .queen],
        [.jack, .jade, .ten, .ruby, .lotus, .ace, .koi, .king, .jack, .queen, .wild, .ten, .ruby, .ace, .king, .lotus, .ingot,
         .koi, .jack, .jade, .queen, .ace, .king, .ten, .ruby, .jack, .scatter, .lotus, .wild, .koi, .ace, .king, .ingot, .queen],
        [.scatter, .lotus, .queen, .koi, .ingot, .jack, .ace, .ten, .wild, .ruby, .jade, .queen, .king, .lotus, .ace, .ten, .koi,
         .jack, .queen, .wild, .ruby, .king, .ingot, .ace, .ten, .lotus, .jade, .koi, .queen, .jack, .ace, .wild, .ten, .ruby, .king],
        [.jack, .king, .jade, .koi, .ten, .ruby, .ace, .queen, .jack, .king, .scatter, .lotus, .ingot, .ace, .wild, .koi, .ten,
         .jack, .ruby, .queen, .king, .jade, .lotus, .ace, .jack, .koi, .king, .ten, .ruby, .ingot, .queen, .ace, .wild, .lotus],
        [.ten, .wild, .ingot, .ruby, .king, .koi, .jack, .ace, .queen, .lotus, .jade, .king, .ten, .ruby, .koi, .ace, .queen,
         .jack, .ingot, .scatter, .lotus, .king, .ten, .ace, .queen, .ruby, .koi, .jack, .jade, .king, .lotus, .ace, .queen],
    ]

    /// The 20 lines, each the row (0 top, 1 middle, 2 bottom) on reels 1…5. Line 0 is the middle row,
    /// 1 the top, 2 the bottom, then V shapes, steps and zig-zags.
    public static let paylines: [[Int]] = [
        [1, 1, 1, 1, 1], [0, 0, 0, 0, 0], [2, 2, 2, 2, 2], [0, 1, 2, 1, 0], [2, 1, 0, 1, 2],
        [0, 0, 1, 2, 2], [2, 2, 1, 0, 0], [1, 0, 0, 0, 1], [1, 2, 2, 2, 1], [0, 1, 1, 1, 0],
        [2, 1, 1, 1, 2], [1, 0, 1, 2, 1], [1, 2, 1, 0, 1], [0, 1, 0, 1, 0], [2, 1, 2, 1, 2],
        [1, 1, 0, 1, 1], [1, 1, 2, 1, 1], [0, 0, 1, 0, 0], [2, 2, 1, 2, 2], [0, 2, 0, 2, 0],
    ]

    /// Per-line pays for 3, 4, 5 of a kind, multiples of the bet per line. Five pearls is the top prize.
    /// (The gong is not here: it pays `scatterPays` × total bet.)
    public static let paytable: [VSymbol: [Int]] = [
        .wild: [100, 500, 1000],
        .ingot: [50, 200, 750], .jade: [40, 150, 500], .ruby: [30, 100, 300], .lotus: [25, 80, 250], .koi: [20, 60, 200],
        .ace: [10, 40, 150], .king: [10, 30, 125], .queen: [10, 25, 100], .jack: [5, 25, 100], .ten: [5, 20, 100],
    ]

    /// The authoritative outcome: one uniformly random stop per reel, decided before the reels move.
    public static func spin<G: RandomNumberGenerator>(using rng: inout G) -> [Int] {
        VideoSlotGame.midnight.spin(using: &rng)
    }

    /// What the window shows for the given stops, [reel][row].
    public static func window(stops: [Int]) -> [[VSymbol]] { VideoSlotGame.midnight.window(stops: stops) }

    /// Settle a spin: every line, the gongs, free spins awarded. Credits are for `betPerLine` on each of the 20 lines.
    public static func evaluate(stops: [Int], betPerLine: Int) -> SpinResult {
        VideoSlotGame.midnight.evaluate(stops: stops, betPerLine: betPerLine)
    }

    /// Settle any 5 × 3 window (for tests of windows the strips can't show).
    static func evaluate(window w: [[VSymbol]], stops: [Int], betPerLine: Int) -> SpinResult {
        VideoSlotGame.midnight.evaluate(window: w, stops: stops, betPerLine: betPerLine)
    }

    /// One spin without building the result: (won, in units of the bet per line; free spins awarded).
    static func quickSpin<G: RandomNumberGenerator>(_ cells: inout [VSymbol], using rng: inout G) -> (won: Int, freeSpins: Int) {
        VideoSlotGame.midnight.quickSpin(&cells, using: &rng)
    }

    /// Long-run return including free spins (with retriggers), estimated by simulation with a fixed seed.
    /// Not computed at app start. `rtp` is per credit bet; `hitFrequency` the share of base-game spins
    /// that pay anything; `freeSpinFrequency` the share of base-game spins that trigger free spins.
    public static func simulateReturn(spins: Int, seed: UInt64) -> (rtp: Double, hitFrequency: Double, freeSpinFrequency: Double) {
        VideoSlotGame.midnight.simulateReturn(spins: spins, seed: seed)
    }

    /// Exact long-run return per credit bet, from the strips (see `VideoSlotGame.exactReturn`).
    public static func exactReturn() -> (base: Double, total: Double, freeSpinFrequency: Double) {
        VideoSlotGame.midnight.exactReturn()
    }
}

/// SplitMix64, for reproducible simulations.
struct SeededGenerator: RandomNumberGenerator, Sendable {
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
