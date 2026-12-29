import Foundation

/// The French call bets: one word covers a stretch of the wheel with a fixed set of chips on the layout.
public enum CallBet: Hashable, Sendable {
    case voisins, orphelins, tiers, zero
    case neighbours(Int)

    /// The chips the croupier sets on the layout: each bet and how many chips go on it.
    public var placements: [(bet: EuropeanRoulette.Bet, chips: Int)] {
        switch self {
        case .voisins:
            return [(.trio(2, 3), 2), (.split(4, 7), 1), (.split(12, 15), 1), (.split(18, 21), 1), (.split(19, 22), 1),
                    (.corner(25, 26, 28, 29), 2), (.split(32, 35), 1)]
        case .orphelins: return [(.straight(1), 1), (.split(6, 9), 1), (.split(14, 17), 1), (.split(17, 20), 1), (.split(31, 34), 1)]
        case .tiers: return [(.split(5, 8), 1), (.split(10, 11), 1), (.split(13, 16), 1), (.split(23, 24), 1), (.split(27, 30), 1), (.split(33, 36), 1)]
        case .zero: return [(.split(0, 3), 1), (.split(12, 15), 1), (.straight(26), 1), (.split(32, 35), 1)]
        case .neighbours: return pocketNumbers.map { (.straight($0), 1) }
        }
    }

    public var chips: Int { placements.reduce(0) { $0 + $1.chips } }

    /// The numbers covered, in wheel order.
    public var pocketNumbers: [Int] {
        func run(_ first: Int, _ count: Int) -> [Int] {
            let i = EuropeanRoulette.pocketIndex(of: first)
            return (0..<count).map { EuropeanRoulette.wheelOrder[(i + $0) % EuropeanRoulette.pocketCount] }
        }
        switch self {
        case .voisins: return run(22, 17)
        case .orphelins: return run(17, 3) + run(1, 5)
        case .tiers: return run(27, 12)
        case .zero: return run(12, 7)
        case .neighbours(let n):
            let i = EuropeanRoulette.pocketIndex(of: n)
            return (-2...2).map { EuropeanRoulette.wheelOrder[(i + $0 + EuropeanRoulette.pocketCount) % EuropeanRoulette.pocketCount] }
        }
    }

    public var title: String {
        switch self {
        case .voisins: "Voisins du zéro"
        case .orphelins: "Orphelins"
        case .tiers: "Tiers du cylindre"
        case .zero: "Jeu zéro"
        case .neighbours(let n): "\(n) and its neighbours"
        }
    }
}

/// The racetrack printed on the felt between the layout and the player: the wheel's numbers in their order
/// round a stadium, the sectors inside. Same units as `BettingLayout` (x along the table, y towards the player),
/// so it simply continues below the layout. The app prints it (CabinetArt), tools/blender_scene.py lays it down.
public enum Racetrack {
    public typealias Point = BettingLayout.Point
    public static let left = 950.0, right = 2650.0, top = 1625.0, bottom = 2095.0
    public static let band = 104.0
    static var radius: Double { (bottom - top) / 2 }
    static var cy: Double { (top + bottom) / 2 }
    static var x0: Double { left + radius }
    static var x1: Double { right - radius }
    static var midR: Double { radius - band / 2 }
    static var straight: Double { x1 - x0 }
    public static var perimeter: Double { 2 * straight + 2 * .pi * midR }
    static let count = Double(EuropeanRoulette.pocketCount)

    /// The point at distance `s` (clockwise from the middle of the left end) along the middle of the band, moved
    /// `out` units outwards, and the outward direction there.
    public static func point(_ s: Double, out: Double = 0) -> (p: Point, normal: Point) {
        let arc = .pi * midR
        var d = s.truncatingRemainder(dividingBy: perimeter); if d < 0 { d += perimeter }
        func at(_ cx: Double, _ a: Double) -> (Point, Point) {
            let n = Point(cos(a), sin(a))
            return (Point(cx, cy) + n * (midR + out), n)
        }
        if d < arc / 2 { return at(x0, .pi + d / midR) }
        d -= arc / 2
        if d < straight { return (Point(x0 + d, cy - midR - out), Point(0, -1)) }
        d -= straight
        if d < arc { return at(x1, -.pi / 2 + d / midR) }
        d -= arc
        if d < straight { return (Point(x1 - d, cy + midR + out), Point(0, 1)) }
        d -= straight
        return at(x0, .pi / 2 + d / midR)
    }

    /// Distance along the band of the middle of pocket `i` (wheel order): zero sits at the left end, by the wheel.
    public static func span(_ i: Double) -> Double { i / count * perimeter }

    /// Centre of a number's cell.
    public static func centre(of n: Int) -> Point { point(span(Double(EuropeanRoulette.pocketIndex(of: n)))).p }

    /// The two lines across the inside that part voisins | orphelins | tiers and cut the zero game off voisins, as pairs of points on the inner edge.
    public static var dividers: [(Point, Point)] {
        func edge(_ after: Int) -> Point { point(span(Double(EuropeanRoulette.pocketIndex(of: after)) + 0.5), out: -band / 2).p }
        return [(edge(25), edge(9)), (edge(6), edge(33)), (edge(15), edge(28))]
    }

    /// The call bet under a point on the felt.
    public static func call(at p: Point) -> CallBet? {
        let nx = min(max(p.x, x0), x1)
        let d = ((p.x - nx) * (p.x - nx) + (p.y - cy) * (p.y - cy)).squareRoot()
        guard d <= radius else { return nil }
        if d >= radius - band {
            // along the band: the nearest cell
            return .neighbours(EuropeanRoulette.wheelOrder.min { distance(centre(of: $0), p) < distance(centre(of: $1), p) }!)
        }
        func isRight(_ l: (Point, Point)) -> Bool { p.x > l.0.x + (l.1.x - l.0.x) * (p.y - l.0.y) / (l.1.y - l.0.y) }
        if isRight(dividers[1]) { return .tiers }
        if isRight(dividers[0]) { return .orphelins }
        return isRight(dividers[2]) ? .voisins : .zero
    }

    private static func distance(_ a: Point, _ b: Point) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
}
