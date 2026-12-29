import BlackjackCore
@testable import VideoPokerCore

/// The exact return of a game with perfect play at five coins, over every deal and all 32 holds.
///
/// For every subset S of up to five cards let W(S) be the pays summed over the final hands that
/// contain S. Holding H from the dealt hand D and drawing from the rest then sums, by inclusion and
/// exclusion over the thrown-away cards, Σ (−1)^|M − H| W(M) over H ⊆ M ⊆ D. That makes one pass over
/// the hands to fill W and one to pick the best hold of each.
func exactReturn(_ game: VideoPokerGame, coins: Int = 5, perCoin: [Int]? = nil) -> Double {
    let deck = game.deck, n = deck.count, wild = game.wildRank
    let ranks = deck.map(\.rankIndex), suits = deck.map(\.suitIndex)
    var pay = (0...game.lines.count).map { game.pays(line: $0, coins: coins) }
    if let p = perCoin { for i in 1..<p.count { pay[i] = p[i] * coins } }

    // choose[c][k] = C(c, k): the index of a sorted subset is Σ C(card, position + 1)
    var choose = [[Int]](repeating: [Int](repeating: 0, count: 6), count: n + 1)
    for c in 0...n { choose[c][0] = 1; for k in 1...5 where c > 0 { choose[c][k] = choose[c - 1][k - 1] + choose[c - 1][k] } }
    var start = [0]   // subsets of size k begin at start[k] in one flat array
    for k in 0...5 { start.append(start[k] + choose[n][k]) }
    let flat = choose.flatMap { $0 }
    var W = [Int](repeating: 0, count: start[6])

    func everyHand(_ body: (_ hand: UnsafePointer<Int>, _ index: UnsafeMutablePointer<Int>) -> Void) {
        let hand = UnsafeMutablePointer<Int>.allocate(capacity: 5), index = UnsafeMutablePointer<Int>.allocate(capacity: 32)
        defer { hand.deallocate(); index.deallocate() }
        flat.withUnsafeBufferPointer { ch in
            start.withUnsafeBufferPointer { st in
                for a in 0..<(n - 4) { for b in (a + 1)..<(n - 3) { for c in (b + 1)..<(n - 2) { for d in (c + 1)..<(n - 1) { for e in (d + 1)..<n {
                    hand[0] = a; hand[1] = b; hand[2] = c; hand[3] = d; hand[4] = e
                    index[0] = 0
                    for m in 1..<32 {
                        // the subset without its highest card, plus that card in the last position
                        let top = 4 - (UInt32(m).leadingZeroBitCount - 27), k = m.nonzeroBitCount
                        let below = m & ~(1 << top)
                        index[m] = index[below] - st[k - 1] + ch[hand[top] * 6 + k] + st[k]
                    }
                    body(hand, index)
                } } } } }
            }
        }
    }

    W.withUnsafeMutableBufferPointer { w in
        everyHand { h, index in
            var counts: UInt64 = 0, mask: UInt16 = 0, suit = -1, flush = true
            for i in 0..<5 {
                let r = ranks[h[i]], s = suits[h[i]]
                counts &+= 1 << UInt64(4 * r); mask |= 1 << UInt16(r)
                if r == wild { continue }
                if suit < 0 { suit = s } else if suit != s { flush = false }
            }
            let p = pay[game.line(counts: counts, mask: mask, flush: flush)]
            if p > 0 { for m in 0..<32 { w[index[m]] += p } }
        }
    }
    let draws = (0..<32).map { 1 / Double(choose[n - 5][5 - $0.nonzeroBitCount]) }
    var total = 0.0
    W.withUnsafeBufferPointer { w in
        let v = UnsafeMutablePointer<Int>.allocate(capacity: 32)
        defer { v.deallocate() }
        everyHand { _, index in
            for m in 0..<32 { v[m] = w[index[m]] }
            for i in 0..<5 { for m in 0..<32 where m & (1 << i) == 0 { v[m] -= v[m | (1 << i)] } }
            var best = 0.0
            for m in 0..<32 { best = max(best, Double(v[m]) * draws[m]) }
            total += best
        }
    }
    return total / Double(choose[n][5]) / Double(coins)
}
