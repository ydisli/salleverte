import Testing
@testable import RouletteCore

@Suite struct RacetrackTests {
    static let sectors: [CallBet] = [.voisins, .orphelins, .tiers, .zero]

    @Test func chipsCoverExactlyTheirStretchOfTheWheel() {
        for c in Self.sectors + (0...36).map({ .neighbours($0) }) {
            let covered = c.placements.reduce(into: Set<Int>()) { $0.formUnion($1.bet.numbers) }
            #expect(covered == Set(c.pocketNumbers), "\(c)")
            for p in c.placements { #expect(BettingLayout.anchor(for: p.bet) != nil, "\(p.bet) has no place on the layout") }
        }
        #expect(CallBet.voisins.chips == 9 && CallBet.orphelins.chips == 5 && CallBet.tiers.chips == 6 && CallBet.zero.chips == 4)
        #expect(CallBet.neighbours(0).chips == 5)
    }

    @Test func theThreeSectorsShareTheWheel() {
        let all = CallBet.voisins.pocketNumbers + CallBet.orphelins.pocketNumbers + CallBet.tiers.pocketNumbers
        #expect(all.count == 37 && Set(all) == Set(0...36))
    }

    @Test func everyCellAnswersToItsOwnNumber() {
        for n in 0...36 { #expect(Racetrack.call(at: Racetrack.centre(of: n)) == .neighbours(n)) }
        let y = (Racetrack.top + Racetrack.bottom) / 2
        #expect(Racetrack.call(at: .init(Racetrack.left + 160, y)) == .zero)
        #expect(Racetrack.call(at: .init(1400, y)) == .voisins)
        #expect(Racetrack.call(at: .init(2400, y)) == .tiers)
        #expect(Racetrack.call(at: .init(1800, Racetrack.top - 30)) == nil)
    }
}
