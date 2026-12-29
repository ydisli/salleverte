import Foundation

/// Geometry of the betting layout, in the pixel units of the layout texture (`tools/gen_layout.swift`):
/// x runs along the table away from the wheel, y runs from the far side (y = 0) towards the player.
/// Turns a point on the felt into the bet a chip there would make, and back into where the chip sits.
public enum BettingLayout {
    public typealias Bet = EuropeanRoulette.Bet
    public typealias Point = SIMD2<Double>

    public struct Rect: Hashable, Sendable {
        public var x, y, w, h: Double
        public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
        public var center: Point { Point(x + w / 2, y + h / 2) }
    }

    public struct Spot: Hashable, Sendable {
        public let bet: Bet
        /// Where the chips of this bet stack (layout units).
        public let anchor: Point
    }

    // must match tools/gen_layout.swift
    public static let width = 3600.0, height = 1500.0
    static let margin = 60.0, zeroW = 260.0, colW = 260.0, cellH = 300.0, outsideH = 200.0
    public static let cellW = (width - 2 * margin - zeroW - colW) / 12
    static let gridX0 = margin + zeroW, gridX1 = gridX0 + 12 * cellW
    static let gridY0 = margin, gridY1 = margin + 3 * cellH
    /// Fraction of a cell, measured from a line, that counts as "on the line" (split / corner / street).
    static let edge = 0.22
    /// Band below the number grid that counts as the street line.
    static let streetBand = 55.0

    public static var zeroRect: Rect { Rect(x: margin, y: gridY0, w: zeroW, h: 3 * cellH) }

    /// Column (0...11) and row (0 = far side, 2 = player side) of a number 1...36.
    public static func cell(of n: Int) -> (col: Int, row: Int) {
        let col = (n - 1) / 3
        return (col, 3 - (n - col * 3))
    }

    static func number(col: Int, row: Int) -> Int { col * 3 + 3 - row }

    public static func cellRect(_ n: Int) -> Rect {
        if n == 0 { return zeroRect }
        let (c, r) = cell(of: n)
        return Rect(x: gridX0 + Double(c) * cellW, y: gridY0 + Double(r) * cellH, w: cellW, h: cellH)
    }

    /// The bet a chip dropped at `p` would make, or nil off the layout.
    public static func spot(at p: Point) -> Spot? {
        let x = p.x, y = p.y
        // 2 to 1 columns
        if x >= gridX1, x < gridX1 + colW, y >= gridY0, y < gridY1 {
            let row = Int((y - gridY0) / cellH)
            return Spot(bet: .column(3 - row), anchor: Point(gridX1 + colW / 2, gridY0 + (Double(row) + 0.5) * cellH))
        }
        // dozens and even-money boxes
        if x >= gridX0, x < gridX1, y >= gridY1 + streetBand, y < gridY1 + 2 * outsideH {
            if y < gridY1 + outsideH {
                let d = min(2, Int((x - gridX0) / (4 * cellW)))
                return Spot(bet: .dozen(d + 1), anchor: Point(gridX0 + (Double(d) * 4 + 2) * cellW, gridY1 + outsideH / 2))
            }
            let i = min(5, Int((x - gridX0) / (2 * cellW)))
            let bets: [Bet] = [.low, .even, .red, .black, .odd, .high]
            return Spot(bet: bets[i], anchor: Point(gridX0 + (Double(i) * 2 + 1) * cellW, gridY1 + 1.5 * outsideH))
        }
        let edgePx = edge * cellW
        // zero (its line with the grid belongs to the grid)
        if x >= margin, x < gridX0 - edgePx, y >= gridY0, y < gridY1 {
            return Spot(bet: .straight(0), anchor: Point(margin + zeroW * 0.56, gridY0 + 1.5 * cellH))
        }
        // number grid, its lines, and the street line below it
        guard x >= gridX0 - edgePx, x < gridX1, y >= gridY0, y < gridY1 + streetBand else { return nil }
        let fx = (x - gridX0) / cellW, fy = (y - gridY0) / cellH
        let col = max(0, min(11, Int(floor(fx)))), row = max(0, min(2, Int(floor(fy))))
        let dx = fx - Double(col), dy = fy - Double(row)
        var h = 0, v = 0
        if fx < 0 || dx < edge { h = -1 } else if dx > 1 - edge { h = col < 11 ? 1 : 0 }
        if y >= gridY1 { v = 1 } else if dy < edge { v = row > 0 ? -1 : 0 } else if dy > 1 - edge { v = 1 }
        let n = number(col: col, row: row)
        let lineX = gridX0 + Double(col + (h > 0 ? 1 : 0)) * cellW       // the vertical line we're on, if any
        let midX = gridX0 + (Double(col) + 0.5) * cellW
        let midY = gridY0 + (Double(row) + 0.5) * cellH

        if row == 2 && v == 1 {                                           // street line
            if h == 0 { return Spot(bet: .street(row: col + 1), anchor: Point(midX, gridY1)) }
            if h == -1 && col == 0 { return Spot(bet: .firstFour, anchor: Point(gridX0, gridY1)) }
            let first = h > 0 ? col + 1 : col
            return Spot(bet: .sixLine(firstRow: first), anchor: Point(lineX, gridY1))
        }
        let lineY = gridY0 + Double(row + (v > 0 ? 1 : 0)) * cellH
        if h == 0 && v == 0 { return Spot(bet: .straight(n), anchor: Point(midX, midY)) }
        if v == 0 {                                                       // vertical line: split across columns
            if col == 0 && h == -1 { return Spot(bet: .split(0, n), anchor: Point(gridX0, midY)) }
            let m = n + 3 * h
            return Spot(bet: .split(min(n, m), max(n, m)), anchor: Point(lineX, midY))
        }
        let m = number(col: col, row: row + v)
        if h == 0 { return Spot(bet: .split(min(n, m), max(n, m)), anchor: Point(midX, lineY)) }
        if col == 0 && h == -1 {                                          // 0 with two numbers
            let a = min(n, m), b = max(n, m)
            return Spot(bet: .trio(a, b), anchor: Point(gridX0, lineY))
        }
        let four = [n, m, n + 3 * h, m + 3 * h].sorted()
        return Spot(bet: .corner(four[0], four[1], four[2], four[3]), anchor: Point(lineX, lineY))
    }

    /// Where the bet's chips sit (for re-placing remembered bets).
    public static func anchor(for bet: Bet) -> Point? {
        // probe the layout for a spot making this bet (cheap: the layout is small)
        if let p = probeCache[bet] { return p }
        return nil
    }

    private static let probeCache: [Bet: Point] = {
        var map: [Bet: Point] = [:]
        var y = 5.0
        while y < height {
            var x = 5.0
            while x < width {
                if let s = spot(at: Point(x, y)), map[s.bet] == nil { map[s.bet] = s.anchor }
                x += 10
            }
            y += 10
        }
        return map
    }()
}

/// The chips on the table for one round. Stakes are virtual credits.
public struct BetBoard: Sendable {
    public typealias Bet = EuropeanRoulette.Bet
    public private(set) var stakes: [Bet: Int] = [:]
    /// Every chip placed, in order (for undo and for re-betting).
    public private(set) var placements: [(bet: Bet, amount: Int)] = []
    public static let maxPerSpot = 10_000

    public init() {}

    public var total: Int { stakes.values.reduce(0, +) }
    public var isEmpty: Bool { stakes.isEmpty }

    /// Adds a chip; returns false if it would exceed the spot limit.
    @discardableResult
    public mutating func place(_ bet: Bet, amount: Int) -> Bool {
        guard amount > 0, stakes[bet, default: 0] + amount <= Self.maxPerSpot else { return false }
        stakes[bet, default: 0] += amount
        placements.append((bet, amount))
        return true
    }

    /// Removes the last chip; returns its amount.
    @discardableResult
    public mutating func undo() -> (bet: Bet, amount: Int)? {
        guard let last = placements.popLast() else { return nil }
        stakes[last.bet]! -= last.amount
        if stakes[last.bet] == 0 { stakes[last.bet] = nil }
        return last
    }

    /// Removes the last chip placed on `bet`; returns its amount.
    @discardableResult
    public mutating func removeLast(on bet: Bet) -> Int? {
        guard let i = placements.lastIndex(where: { $0.bet == bet }) else { return nil }
        let a = placements.remove(at: i).amount
        stakes[bet]! -= a
        if stakes[bet] == 0 { stakes[bet] = nil }
        return a
    }

    public mutating func clear() { stakes = [:]; placements = [] }

    /// What each bet returns for `result` (stake included; losing bets are absent).
    public func settle(result: Int, laPartage: Bool = false) -> [Bet: Int] {
        var out: [Bet: Int] = [:]
        for (bet, stake) in stakes {
            let r = EuropeanRoulette.payout(stake: stake, bet: bet, result: result, laPartage: laPartage)
            if r > 0 { out[bet] = r }
        }
        return out
    }
}
