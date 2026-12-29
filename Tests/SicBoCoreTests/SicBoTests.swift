import Testing
@testable import SicBoCore

@Suite struct SicBoTests {
    func near(_ a: Double, _ b: Double, _ tol: Double = 0.00005) -> Bool { abs(a - b) < tol }

    @Test func layoutHasEveryBetOnce() {
        #expect(SicBoBet.all.count == 52)
        #expect(Set(SicBoBet.all).count == 52)
        #expect(SicBoBet.all.allSatisfy { $0.isValid })
        #expect(!SicBoBet.total(3).isValid && !SicBoBet.total(18).isValid)
        #expect(!SicBoBet.combination(3, 3).isValid && !SicBoBet.combination(4, 2).isValid && !SicBoBet.triple(7).isValid)
        #expect(SicBo.profit(.total(3), dice: [1, 1, 1]) == nil)
    }

    @Test func smallBigOddEven() {
        #expect(SicBo.profit(.small, dice: [1, 2, 3]) == 1)
        #expect(SicBo.profit(.small, dice: [4, 4, 2]) == 1)            // 10
        #expect(SicBo.profit(.small, dice: [4, 4, 3]) == nil)          // 11
        #expect(SicBo.profit(.big, dice: [4, 4, 3]) == 1)
        #expect(SicBo.profit(.big, dice: [6, 6, 5]) == 1)              // 17
        #expect(SicBo.profit(.odd, dice: [1, 2, 4]) == 1)
        #expect(SicBo.profit(.odd, dice: [1, 2, 3]) == nil)
        #expect(SicBo.profit(.even, dice: [1, 2, 3]) == 1)
        #expect(SicBo.returned(.big, stake: 25, dice: [6, 5, 4]) == 50)
        #expect(SicBo.returned(.small, stake: 25, dice: [6, 5, 4]) == 0)
    }

    @Test func triplesKillTheEvenMoneyBets() {
        for n in 1...6 {
            let d = [n, n, n]
            for b in [SicBoBet.small, .big, .odd, .even] { #expect(SicBo.profit(b, dice: d) == nil, "\(b) on \(d)") }
            #expect(SicBo.profit(.anyTriple, dice: d) == 30)
            #expect(SicBo.profit(.triple(n), dice: d) == 180)
            #expect(SicBo.profit(.triple(n % 6 + 1), dice: d) == nil)
            #expect(SicBo.profit(.double(n), dice: d) == 10)
            #expect(SicBo.profit(.single(n), dice: d) == 3)
            if (4...17).contains(3 * n) { #expect(SicBo.profit(.total(3 * n), dice: d) == SicBo.totalPays(3 * n)) }
        }
        #expect(SicBo.profit(.anyTriple, dice: [2, 2, 3]) == nil)
    }

    @Test func totals() {
        #expect(SicBo.profit(.total(4), dice: [1, 1, 2]) == 60)
        #expect(SicBo.profit(.total(17), dice: [6, 5, 6]) == 60)
        #expect(SicBo.profit(.total(5), dice: [1, 3, 1]) == 30)
        #expect(SicBo.profit(.total(6), dice: [2, 2, 2]) == 17)       // a triple counts for the total
        #expect(SicBo.profit(.total(7), dice: [1, 2, 4]) == 12)
        #expect(SicBo.profit(.total(13), dice: [6, 4, 3]) == 8)
        #expect(SicBo.profit(.total(9), dice: [3, 3, 3]) == 6)
        #expect(SicBo.profit(.total(11), dice: [6, 4, 1]) == 6)
        #expect(SicBo.profit(.total(10), dice: [6, 4, 1]) == nil)
        for t in 4...17 { #expect(SicBo.totalPays(t) == SicBo.totalPays(21 - t)) }
    }

    @Test func doublesCombinationsSingles() {
        #expect(SicBo.profit(.double(5), dice: [5, 2, 5]) == 10)
        #expect(SicBo.profit(.double(5), dice: [5, 2, 3]) == nil)
        #expect(SicBo.profit(.combination(2, 5), dice: [5, 2, 3]) == 5)
        #expect(SicBo.profit(.combination(2, 5), dice: [5, 5, 2]) == 5)   // paid once, not per pair
        #expect(SicBo.profit(.combination(2, 5), dice: [5, 5, 5]) == nil)
        #expect(SicBo.profit(.single(4), dice: [4, 1, 2]) == 1)
        #expect(SicBo.profit(.single(4), dice: [4, 1, 4]) == 2)
        #expect(SicBo.profit(.single(4), dice: [1, 2, 3]) == nil)
        #expect(SicBo.returned(.single(4), stake: 10, dice: [4, 4, 4]) == 40)
        #expect(SicBo.returned(.combination(1, 6), stake: 10, dice: [1, 6, 6]) == 60)
    }

    @Test func exactReturns() {
        #expect(near(SicBo.returnToPlayer(.small), 210.0 / 216))   // 97.22 %
        #expect(near(SicBo.returnToPlayer(.big), 210.0 / 216))
        #expect(near(SicBo.returnToPlayer(.odd), 210.0 / 216))
        #expect(near(SicBo.returnToPlayer(.even), 210.0 / 216))
        #expect(near(SicBo.returnToPlayer(.anyTriple), 0.8611))    // 6 × 31 / 216
        #expect(near(SicBo.returnToPlayer(.triple(3)), 181.0 / 216)) // 83.80 %
        #expect(near(SicBo.returnToPlayer(.double(2)), 0.8148))    // 16 × 11 / 216
        #expect(near(SicBo.returnToPlayer(.combination(1, 2)), 0.8333)) // 30 × 6 / 216
        #expect(near(SicBo.returnToPlayer(.single(6)), 199.0 / 216)) // 92.13 %
        #expect(near(SicBo.returnToPlayer(.total(4)), 3.0 * 61 / 216))
        #expect(near(SicBo.returnToPlayer(.total(10)), 27.0 * 7 / 216))
        for t in 4...17 {
            let r = SicBo.returnToPlayer(.total(t))
            #expect(r > 0.80 && r < 0.95, "total \(t): \(r)")
            #expect(near(r, SicBo.returnToPlayer(.total(21 - t))))
        }
        for b in SicBoBet.all { #expect(SicBo.returnToPlayer(b) < 1, "\(b)") }
    }

    @Test func rollIsThreeFairDice() {
        var g = SystemRandomNumberGenerator()
        var counts = [Int](repeating: 0, count: 7)
        for _ in 0..<6000 {
            let d = SicBo.roll(using: &g)
            #expect(d.count == 3)
            for v in d { counts[v] += 1 }
        }
        #expect(counts[0] == 0)
        #expect(counts[1...].allSatisfy { $0 > 2600 && $0 < 3400 })
    }

    @Test func descriptions() {
        #expect(SicBoBet.combination(2, 5).description == "Combination 2-5")
        #expect(SicBoBet.total(4).oddsText == "60:1")
        #expect(SicBoBet.triple(1).oddsText == "180:1")
    }
}
