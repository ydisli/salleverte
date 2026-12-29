import Testing
@testable import KenoCore

struct SplitMix: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Test func probabilitiesSumToOne() {
    for n in 1...Keno.maxSpots {
        let s = (0...n).reduce(0.0) { $0 + Keno.probability(spots: n, hits: $1) }
        #expect(abs(s - 1) < 1e-9)
    }
}

@Test func returnsAreSensible() {
    for n in 1...Keno.maxSpots {
        let r = Keno.returnToPlayer(spots: n)
        #expect(r > 0.74 && r < 0.95, "spots \(n) returns \(r)")
    }
    #expect(abs(Keno.returnToPlayer(spots: 1) - 0.75) < 1e-12)
}

@Test func drawIsTwentyDistinctNumbers() {
    var rng = SplitMix(s: 7)
    for _ in 0..<500 {
        let d = Keno.draw(using: &rng)
        #expect(d.count == 20)
        #expect(Set(d).count == 20)
        #expect(d.allSatisfy { (1...80).contains($0) })
    }
}

@Test func simulatedReturnMatchesExact() {
    var rng = SplitMix(s: 42)
    let marked: Set<Int> = [3, 17, 40, 66]   // 4 spots: no big jackpot, so the simulation converges
    var paid = 0
    let games = 200_000
    for _ in 0..<games { paid += Keno.settle(marked: marked, drawn: Keno.draw(using: &rng), bet: 1).won }
    let sim = Double(paid) / Double(games)
    #expect(abs(sim - Keno.returnToPlayer(spots: 4)) < 0.02)
}

@Test func settlement() {
    let r = Keno.settle(marked: [1, 2, 3, 4], drawn: Array(1...3) + Array(30...46), bet: 5)
    #expect(r.hits == 3)
    #expect(r.won == 40)
    #expect(Keno.pays(spots: 11, hits: 11) == 0)
    #expect(Keno.pays(spots: 0, hits: 0) == 0)
}
