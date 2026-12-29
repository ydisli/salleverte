import Testing
@testable import SlotCore

@Suite struct VintageSlotTests {
    @Test func stripsArePhysicalReels() {
        #expect(VintageSlot.strips.count == 3)
        for s in VintageSlot.strips {
            #expect(s.count == VintageSlot.stopsPerReel)
            #expect(s.filter { $0 == .crown }.count == 1)
            #expect(s.filter { $0 == .redSeven }.count == 1)
            #expect(s.filter { $0 == .blank }.count == 3)
            for i in s.indices { #expect(s[i] != s[(i + 1) % s.count], "two \(s[i]) in a row") }
        }
    }

    @Test func paytable() {
        #expect(VintageSlot.pay([.crown, .crown, .crown], coins: 1)?.multiplier == 200)
        #expect(VintageSlot.pay([.crown, .crown, .crown], coins: 2)?.multiplier == 1000)
        #expect(VintageSlot.pay([.redSeven, .redSeven, .redSeven], coins: 1)?.multiplier == 100)
        #expect(VintageSlot.pay([.redSeven, .redSeven, .redSeven], coins: 2)?.multiplier == 200)
        #expect(VintageSlot.pay([.blueSeven, .blueSeven, .blueSeven], coins: 1)?.multiplier == 80)
        #expect(VintageSlot.pay([.blueSeven, .redSeven, .blueSeven], coins: 1)?.multiplier == 40)
        #expect(VintageSlot.pay([.blueSeven, .redSeven, .crown], coins: 1) == nil)
        #expect(VintageSlot.pay([.bell, .bell, .bell], coins: 2)?.multiplier == 40)
        #expect(VintageSlot.pay([.plum, .plum, .plum], coins: 1)?.multiplier == 16)
        #expect(VintageSlot.pay([.orange, .orange, .orange], coins: 1)?.multiplier == 10)
        #expect(VintageSlot.pay([.cherry, .cherry, .cherry], coins: 1)?.multiplier == 10)
        #expect(VintageSlot.pay([.cherry, .cherry, .bell], coins: 2)?.multiplier == 10)
        #expect(VintageSlot.pay([.cherry, .bell, .cherry], coins: 1)?.multiplier == 2)
        #expect(VintageSlot.pay([.bell, .cherry, .cherry], coins: 1) == nil)
        #expect(VintageSlot.pay([.blank, .blank, .blank], coins: 1) == nil)
        #expect(VintageSlot.pay([.crown, .crown, .blank], coins: 2) == nil)
    }

    @Test func glassMatchesThePays() {
        // Every printed row is paid exactly by some line, for both coin columns.
        let examples: [[VintageSymbol]] = [
            [.crown, .crown, .crown], [.redSeven, .redSeven, .redSeven], [.blueSeven, .blueSeven, .blueSeven],
            [.redSeven, .blueSeven, .redSeven], [.bell, .bell, .bell], [.plum, .plum, .plum],
            [.orange, .orange, .orange], [.cherry, .cherry, .cherry], [.cherry, .cherry, .blank], [.cherry, .blank, .plum],
        ]
        #expect(VintageSlot.paytable.count == examples.count)
        for (row, line) in zip(VintageSlot.paytable, examples) {
            #expect(row.perCoin.count == VintageSlot.maxCoins)
            for c in 1...VintageSlot.maxCoins { #expect(VintageSlot.pay(line, coins: c)?.multiplier == row.perCoin[c - 1], "\(row.name)") }
        }
    }

    @Test func returnToPlayerIsExactAndFair() {
        let one = VintageSlot.returnToPlayer(coins: 1), two = VintageSlot.returnToPlayer(coins: 2)
        #expect(abs(one - 0.9240) < 0.0005, "RTP 1 coin \(one)")
        #expect(abs(two - 0.9615) < 0.0005, "RTP 2 coins \(two)")
        #expect(one >= 0.92 && one <= 0.96 && two > one && two < 1)
        #expect(abs(two - one - 300.0 / 8000) < 1e-9)   // the jackpot bonus is the only difference
        #expect(abs(VintageSlot.hitFrequency() - 0.21475) < 1e-9)
    }

    @Test func everyStopIsReachable() {
        var g = SystemRandomNumberGenerator()
        var seen = Array(repeating: Set<Int>(), count: 3)
        for _ in 0..<5000 { for (r, s) in VintageSlot.spin(using: &g).enumerated() { seen[r].insert(s) } }
        #expect(seen.allSatisfy { $0.count == 20 })
        #expect(VintageSlot.line(stops: [7, 12, 14]) == [.crown, .crown, .crown])
    }
}
