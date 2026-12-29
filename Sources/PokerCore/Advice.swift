import BlackjackCore

/// The best decision at the house poker tables. Caribbean Stud, Let It Ride, Mississippi Stud and the last street
/// of Ultimate Texas Hold'em are counted out over every card the player cannot see; the two early streets of
/// Ultimate Texas Hold'em follow the published strategy, which gives up almost nothing against the full count.
public enum PokerAdvice {
    static func unseen(_ known: [Card]) -> [Card] {
        Deck.fresh().filter { c in !known.contains { $0.rank == c.rank && $0.suit == c.suit } }
    }
    static func category(_ score: Int) -> Int { score >> 20 }
    static func first(_ score: Int) -> Int { (score >> 16) & 15 }

    // MARK: Caribbean Stud

    /// Expected result of calling, in antes, against the dealer's face-up card. Folding costs exactly one.
    public static func caribbeanCallEV(player: [Card], dealerUp: Card) -> Double {
        let mine = FastRank.score(player), rest = unseen(player + [dealerUp]), n = rest.count
        let win = Double(1 + 2 * CaribbeanRound.callPays(PokerHand(five: player)))
        var sum = 0.0, count = 0
        for a in 0..<n { for b in (a + 1)..<n { for c in (b + 1)..<n { for d in (c + 1)..<n {
            let s = FastRank.score([dealerUp, rest[a], rest[b], rest[c], rest[d]])
            count += 1
            if category(s) == 0, !(first(s) == 14 && (s >> 12) & 15 == 13) { sum += 1 }      // no ace-king: the ante alone
            else if mine > s { sum += win } else if mine < s { sum -= 3 }
        } } } }
        return sum / Double(count)
    }

    // MARK: Let It Ride

    /// Expected result of one bet left up, in units, with the cards seen so far (three or four of them).
    public static func rideEV(_ seen: [Card]) -> Double {
        let rest = unseen(seen)
        func value(_ h: [Card]) -> Double { Double(LetItRideRound.pays(PokerHand(five: h)) ?? -1) }
        var sum = 0.0, count = 0
        if seen.count == 4 { for a in rest { sum += value(seen + [a]); count += 1 } }
        else { for a in 0..<rest.count { for b in (a + 1)..<rest.count { sum += value(seen + [rest[a], rest[b]]); count += 1 } } }
        return sum / Double(count)
    }

    // MARK: Mississippi Stud

    /// The best street bet (1, 2 or 3 antes), or nil to fold, with `wagered` antes already on the table.
    public static func mississippi(seen: [Card], wagered: Int) -> Int? { streetValue(seen, wagered).bet }

    private static func streetValue(_ seen: [Card], _ w: Int) -> (ev: Double, bet: Int?) {
        var best: (ev: Double, bet: Int?) = (Double(-w), nil)
        // what the last card is worth for each pair of cards still to come, counted once
        let rest = unseen(seen)
        if seen.count == 4 {
            let e = rest.reduce(0.0) { $0 + value($1, seen) } / Double(rest.count)
            for b in 1...3 where Double(w + b) * e > best.ev { best = (Double(w + b) * e, b) }
            return best
        }
        for b in 1...3 {
            var sum = 0.0
            for c in rest { sum += streetValue(seen + [c], w + b).ev }
            sum /= Double(rest.count)
            if sum > best.ev { best = (sum, b) }
        }
        return best
    }
    private static func value(_ c: Card, _ seen: [Card]) -> Double {
        let s = FastRank.score(seen + [c]), k = first(s)
        return switch category(s) {
        case 8: k == 14 ? 500 : 100
        case 7: 40
        case 6: 10
        case 5: 6
        case 4: 4
        case 3: 3
        case 2: 2
        case 1: k >= 11 ? 1 : k >= 6 ? 0 : -1
        default: -1
        }
    }

    // MARK: Ultimate Texas Hold'em

    /// The play bet as a multiple of the ante, or nil to check (to fold, at the river).
    public static func ultimate(_ r: UTHRound) -> Int? {
        let v = r.player.map { $0.rank == 1 ? 14 : $0.rank }.sorted(by: >), suited = r.player[0].suit == r.player[1].suit
        switch r.street {
        case .preflop:
            if v[0] == v[1] { return v[0] >= 3 ? 4 : nil }
            let low = switch v[0] { case 14: 2; case 13: suited ? 2 : 5; case 12: suited ? 6 : 8; case 11: suited ? 8 : 10; default: 99 }
            return v[1] >= low ? 4 : nil
        case .flop:
            let flop = Array(r.board.prefix(3)), h = PokerHand(five: r.player + flop)
            if h.category >= .twoPair { return h.category == .threeOfAKind && Set(flop.map(\.rank)).count == 1 ? nil : 2 }
            let hidden = r.player.contains { p in flop.contains { $0.rank == p.rank } }
            if hidden || (v[0] == v[1] && v[0] > 2) { return 2 }
            for s in Card.Suit.allCases where (r.player + flop).filter({ $0.suit == s }).count == 4 {
                if r.player.contains(where: { $0.suit == s && ($0.rank == 1 || $0.rank >= 10) }) { return 2 }
            }
            return nil
        case .river: return ultimateRiverEV(r) > -2 ? 1 : nil
        case .showdown: return nil
        }
    }

    /// Expected result in antes of the one-ante play bet at the river. Folding costs the ante and the blind.
    static func ultimateRiverEV(_ r: UTHRound) -> Double {
        let mine = FastRank.score(r.player + r.board), rest = unseen(r.player + r.board)
        let blind = UTHRound.blindPays(PokerHand.best(r.player + r.board)).map { Double($0.num) / Double($0.den) } ?? 0
        var sum = 0.0, count = 0
        for a in 0..<rest.count { for b in (a + 1)..<rest.count {
            let s = FastRank.score([rest[a], rest[b]] + r.board), qualifies = category(s) >= 1
            count += 1
            if mine > s { sum += 1 + blind + (qualifies ? 1 : 0) } else if mine < s { sum -= 2 + (qualifies ? 1 : 0) }
        } }
        return sum / Double(count)
    }
}
