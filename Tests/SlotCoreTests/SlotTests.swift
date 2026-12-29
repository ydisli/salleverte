import Testing
@testable import SlotCore

@Suite struct SlotTests {
    @Test func stripsArePhysicalReels() {
        for s in ReelSlot.strips {
            #expect(s.count == 22)
            #expect(s.filter { $0 == .blank }.count == 11)
            #expect(s.filter { $0 == .seven }.count == 1)
        }
    }

    @Test func paytable() {
        #expect(ReelSlot.pay([.seven, .seven, .seven])?.multiplier == 300)
        #expect(ReelSlot.pay([.bar3, .bar1, .bar2])?.multiplier == 15)
        #expect(ReelSlot.pay([.bar1, .bar1, .bar1])?.multiplier == 25)
        #expect(ReelSlot.pay([.cherry, .cherry, .bell])?.multiplier == 8)
        #expect(ReelSlot.pay([.cherry, .bell, .cherry])?.multiplier == 3)
        #expect(ReelSlot.pay([.bell, .cherry, .cherry]) == nil)
        #expect(ReelSlot.pay([.blank, .blank, .blank]) == nil)
        #expect(ReelSlot.pay([.seven, .seven, .bar1]) == nil)
    }

    @Test func returnToPlayerIsExactAndFair() {
        // Fixed by the strips and paytable; printed in the README. Guards against accidental edits.
        #expect(abs(ReelSlot.returnToPlayer - 0.9440) < 0.0005, "RTP \(ReelSlot.returnToPlayer)")
        #expect(ReelSlot.hitFrequency > 0.15 && ReelSlot.hitFrequency < 0.17)
    }

    @Test func everyStopIsReachable() {
        var g = SystemRandomNumberGenerator()
        var seen = Array(repeating: Set<Int>(), count: 3)
        for _ in 0..<5000 { for (r, s) in ReelSlot.spin(using: &g).enumerated() { seen[r].insert(s) } }
        #expect(seen.allSatisfy { $0.count == 22 })
    }
}
