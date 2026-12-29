import Testing
@testable import BigSixCore

@Suite struct BigSixTests {
    let n = BigSix.segments.count

    func positions(_ s: BigSixSymbol) -> [Int] { BigSix.segments.indices.filter { BigSix.segments[$0] == s } }

    /// Clockwise distances from each occurrence to the next (wrapping round the wheel).
    func gaps(_ s: BigSixSymbol) -> [Int] {
        let p = positions(s)
        return p.indices.map { i in (p[(i + 1) % p.count] - p[i] + n - 1) % n + 1 }
    }

    @Test func countsPerSymbol() {
        #expect(n == 54)
        let expected: [BigSixSymbol: Int] = [.one: 23, .two: 15, .five: 8, .ten: 4, .twenty: 2, .joker: 1, .logo: 1]
        for s in BigSixSymbol.allCases { #expect(BigSix.count(s) == expected[s], "\(s)") }
        #expect(BigSixSymbol.allCases.map { $0.pays } == [1, 2, 5, 10, 20, 45, 45])
    }

    @Test func layoutLooksLikeARealWheel() {
        let joker = positions(.joker)[0], logo = positions(.logo)[0]
        #expect((logo - joker + n) % n == n / 2)                      // opposite each other
        #expect(gaps(.twenty).allSatisfy { $0 == n / 2 })             // 20s opposite too
        for i in 0..<n {
            let a = BigSix.segments[i], b = BigSix.segments[(i + 1) % n]
            #expect(a == .one || a != b, "identical \(a) at \(i) and \(i + 1)")
        }
        // spread evenly: every gap within 0.6–1.4× the average for its symbol
        for s in [BigSixSymbol.two, .five, .ten] {
            let avg = Double(n) / Double(BigSix.count(s))
            #expect(gaps(s).allSatisfy { Double($0) <= avg * 1.4 && Double($0) >= avg * 0.6 }, "\(s): \(gaps(s))")
        }
        #expect(gaps(.one).max()! <= 3)
    }

    @Test func payouts() {
        let ten = positions(.ten)[0]
        #expect(BigSix.returned(.ten, stake: 5, segment: ten) == 55)
        #expect(BigSix.returned(.one, stake: 5, segment: ten) == 0)
        #expect(BigSix.returned(.joker, stake: 2, segment: positions(.joker)[0]) == 92)
        #expect(BigSix.returned(.logo, stake: 2, segment: positions(.joker)[0]) == 0)
        #expect(BigSix.returned(.one, stake: 7, segment: positions(.one)[3]) == 14)
    }

    @Test func exactReturns() {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-12 }
        #expect(near(BigSix.returnToPlayer(.one), 46.0 / 54))        // 85.19 %
        #expect(near(BigSix.returnToPlayer(.two), 45.0 / 54))        // 83.33 %
        #expect(near(BigSix.returnToPlayer(.five), 48.0 / 54))       // 88.89 %
        #expect(near(BigSix.returnToPlayer(.ten), 44.0 / 54))        // 81.48 %
        #expect(near(BigSix.returnToPlayer(.twenty), 42.0 / 54))     // 77.78 %
        #expect(near(BigSix.returnToPlayer(.joker), 46.0 / 54))      // 85.19 %
        #expect(near(BigSix.returnToPlayer(.logo), 46.0 / 54))
        // the same numbers by brute force over the segments
        for s in BigSixSymbol.allCases {
            let back = (0..<n).reduce(0) { $0 + BigSix.returned(s, stake: 1, segment: $1) }
            #expect(near(Double(back) / 54, BigSix.returnToPlayer(s)))
        }
    }

    @Test func everySegmentIsReachable() {
        var g = SystemRandomNumberGenerator()
        var seen = Set<Int>()
        for _ in 0..<5000 { seen.insert(BigSix.spin(using: &g)) }
        #expect(seen == Set(0..<54))
    }
}
