import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import Observation
import QuartzCore
import BlackjackCore
import VideoPokerCore

private func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }

/// A video poker machine: one pay table per cabinet, and Triple Play, which plays the dealt hand three times.
@MainActor @Observable
final class VideoPokerModel: ScreenGame {
    enum Phase: Equatable { case idle, dealt, done }
    static let games: [String: VideoPokerGame] = ["jacks": .jacksOrBetter, "bonus": .bonusPoker, "ddbonus": .doubleDoubleBonus,
                                                  "deuces": .deucesWild, "joker": .jokerPoker, "triple": .jacksOrBetter]

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let frame: ScreenFrame
    let game: VideoPokerGame
    let triple: Bool
    static let denominations = [1, 5, 25, 100]

    private(set) var phase: Phase = .idle
    private(set) var coins = 5
    var denominationIndex = 1 { didSet { overlayVersion += 1 } }
    private(set) var lastWin = 0
    private(set) var overlayVersion = 0
    private(set) var notice: String? { didSet { overlayVersion += 1 } }
    private(set) var hint: [Bool]?
    /// The hands on the screen, the one with the hold keys first; empty before the first deal.
    private(set) var hands: [[VPCard]] = []
    private(set) var held = Array(repeating: false, count: 5)
    /// The pay line of each hand once drawn (`game.lines.count` = nothing).
    private(set) var lines: [Int] = []

    @ObservationIgnored private var single: VideoPokerRound?
    @ObservationIgnored private var multi: MultiHandRound?
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    /// When each card of each hand turns over.
    @ObservationIgnored private var revealAt: [[Double]] = Array(repeating: Array(repeating: -1, count: 5), count: 3)
    @ObservationIgnored private var stacked: [Card]?
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet, id: String) {
        self.wallet = wallet
        frame = ScreenFrame(id)
        game = Self.games[id]!
        triple = id == "triple"
    }

    var denomination: Int { Self.denominations[denominationIndex] }
    var bet: Int { coins * denomination * (triple ? MultiHandRound.handCount : 1) }
    var canLeave: Bool { phase != .dealt }

    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .idle: return "Press deal"
        case .dealt: return "Hold the cards you want, then draw"
        case .done:
            let won = lines.filter { $0 < game.lines.count }
            guard let best = won.min() else { return "No win. Press deal" }
            return triple && won.count > 1 ? "\(won.count) hands win, best \(game.lines[best])" : game.lines[best]
        }
    }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if self.notice == s { self.notice = nil }
        }
    }

    func stackForReview(_ cards: [Card]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        stacked = cards
    }

    /// The five hold keys, then the big one.
    func pressKey(_ i: Int) { i < 5 ? toggleHold(i) : dealOrDraw() }
    func betOne() { guard phase != .dealt else { return }; coins = coins % VideoPoker.maxCoins + 1; overlayVersion += 1 }
    func coinUp() { selectDenomination((denominationIndex + 1) % Self.denominations.count) }
    func selectDenomination(_ i: Int) { guard phase != .dealt, Self.denominations.indices.contains(i) else { return }; denominationIndex = i }
    func topUp() { wallet.balance += Wallet.starting; overlayVersion += 1 }
    func dealOrDraw() { phase == .dealt ? draw() : deal() }
    func maxBet() { guard phase != .dealt else { return }; coins = VideoPoker.maxCoins; deal() }

    func deal() {
        guard phase != .dealt else { return }
        guard wallet.balance >= bet else { flash(wallet.balance == 0 ? "Out of credits" : "Not enough credits for this bet"); return }
        wallet.balance -= bet
        if triple {
            let r: MultiHandRound
            if let s = stacked {
                let rest = VideoPokerGame.jacksOrBetter.deck.compactMap(\.card).filter { !s.contains($0) }
                r = MultiHandRound(coins: coins, dealt: Array(s.prefix(5)), decks: [Array(s.dropFirst(5)) + rest, rest.reversed(), rest])
            } else { r = MultiHandRound(coins: coins, using: &rng) }
            multi = r
            hands = r.hands.map { $0.map(VPCard.card) }
        } else {
            let r = stacked.map { VideoPokerRound(coins: coins, game: game, stacked: $0) } ?? VideoPokerRound(coins: coins, game: game, using: &rng)
            single = r
            hands = [r.cards]
        }
        stacked = nil
        lastWin = 0; hint = nil; lines = []
        held = Array(repeating: false, count: 5)
        phase = .dealt
        let t = now()
        revealAt = (0..<3).map { h in (0..<5).map { h == 0 ? t + 0.08 + Double($0) * 0.09 : .infinity } }
        audio?.schedule((0..<5).map { (Float(0.08 + Double($0) * 0.09), 0.3, 5) }, startingIn: 0)
        animateOverlay(0.6)
    }

    func toggleHold(_ i: Int) {
        guard phase == .dealt, held.indices.contains(i) else { return }
        held[i].toggle()
        // on Triple Play the held cards appear in the other hands at once, as on the real machine
        for h in 1..<3 { revealAt[h][i] = held[i] ? 0 : .infinity }
        audio?.schedule([(t: 0, strength: 0.25, kind: 8)], startingIn: 0)
        overlayVersion += 1
    }

    func showHint() {
        // the cards are held, not only pointed at: a player who asks for the best hold and draws gets it
        guard phase == .dealt, let best = triple ? multi?.bestHold : single?.bestHold else { return }
        hint = best
        held = Array(best.prefix(5))
        for i in held.indices { for h in 1..<3 { revealAt[h][i] = held[i] ? 0 : .infinity } }
        audio?.schedule([(t: 0, strength: 0.25, kind: 8)], startingIn: 0)
        overlayVersion += 1
    }

    func draw() {
        guard phase == .dealt else { return }
        let payout: Int
        if triple, var r = multi {
            r.held = held; r.draw(); multi = r
            hands = r.hands.map { $0.map(VPCard.card) }; lines = r.lines; payout = r.totalPayout
        } else if var r = single {
            r.held = held; r.draw(); single = r
            hands = [r.cards]; lines = [r.line]; payout = r.gamePayout
        } else { return }
        hint = nil
        let t = now()
        var k = 0
        for h in hands.indices { for i in 0..<5 where !held[i] { revealAt[h][i] = t + 0.10 + Double(k) * 0.08; k += 1 } }
        audio?.schedule((0..<k).map { (Float(0.10 + Double($0) * 0.08), 0.3, 5) }, startingIn: 0)
        let stake = bet, won = payout * denomination, wait = 0.1 + Double(k) * 0.08 + 0.25
        phase = .done
        animateOverlay(wait + 0.2)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            self.lastWin = won
            self.wallet.balance += won
            self.wallet.record(self.machineID, staked: stake, returned: won)
            self.overlayVersion += 1
            if won > 0 { self.audio?.schedule((0..<min(24, 3 + won / max(1, self.denomination))).map { (Float($0) * 0.05, 0.5, 8) }, startingIn: 0) }
        }
    }

    private func animateOverlay(_ seconds: Double) {
        Task { @MainActor in
            for _ in 0..<Int(seconds / 0.04) {
                try? await Task.sleep(for: .seconds(0.04))
                self.overlayVersion += 1
            }
        }
    }

    func reels(at t: Double) -> ScreenReels? { nil }

    // MARK: the screen (px)

    /// Card i of hand h; hand 0 is the one the player holds from.
    func cardRect(_ h: Int, _ i: Int) -> CGRect {
        let k = CGFloat(i)
        if !triple { return CGRect(x: 163 + k * 262, y: 432, width: 226, height: 316) }
        return CGRect(x: 548 + k * 152, y: [508, 268, 40][h], width: 142, height: 200)
    }

    private var table: CGRect { triple ? CGRect(x: 40, y: 36, width: 470, height: 680) : CGRect(x: 40, y: 32, width: 1520, height: 346) }
    private var columnWidth: CGFloat { triple ? 130 : 178 }

    func click(uv: SIMD2<Float>) {
        let p = CGPoint(x: CGFloat(uv.x) * 1600, y: CGFloat(uv.y) * 900)
        for i in 0..<5 where cardRect(0, i).insetBy(dx: -6, dy: -36).contains(p) { toggleHold(i); return }
        if ScreenArt.band.contains(p) { if (320...640).contains(p.x) { coinUp() } else { dealOrDraw() }; return }
        // touching a column of the pay table plays that many coins
        guard phase != .dealt, table.contains(p) else { return }
        if triple || game.lines.count > 10 { betOne() } else if p.x > table.maxX - 5 * columnWidth { coins = Int((p.x - table.maxX) / columnWidth) + 5; overlayVersion += 1 }
    }

    /// Each machine's own ground and the colour of the column being played.
    private var colours: (ground: CGColor, table: CGColor, lit: CGColor) {
        switch frame.id {
        case "bonus": (col(0.025, 0.055, 0.17), col(0.012, 0.028, 0.09), col(0.50, 0.24, 0.03))
        case "ddbonus": (col(0.17, 0.020, 0.030), col(0.085, 0.008, 0.013), col(0.50, 0.34, 0.08))
        case "deuces": (col(0.015, 0.115, 0.060), col(0.007, 0.055, 0.028), col(0.45, 0.035, 0.035))
        case "joker": (col(0.075, 0.078, 0.085), col(0.030, 0.031, 0.035), col(0.05, 0.17, 0.40))
        case "triple": (col(0.105, 0.060, 0.030), col(0.045, 0.024, 0.011), col(0.50, 0.25, 0.04))
        default: (col(0.030, 0.050, 0.115), col(0.013, 0.022, 0.055), col(0.45, 0.030, 0.035))
        }
    }

    func overlay() -> CGImage {
        let c = SlotArt.canvas(ScreenArt.W, ScreenArt.H), k = colours, t = now()
        ScreenArt.fill(c, ScreenArt.full, k.ground)
        let settled = phase == .done && t > (revealAt.flatMap { $0 }.filter { $0 < .infinity }.max() ?? 0)
        let winning = settled ? Set(lines.filter { $0 < game.lines.count }) : []

        // the pay table
        ScreenArt.fill(c, table, k.table, 4)
        let columns = triple ? [coins] : Array(1...VideoPoker.maxCoins)
        if game.lines.count > 10 {
            // a long table in two halves, for the coins being played, so that it can be read from the stool
            let rows = (game.lines.count + 1) / 2, rh = (table.height - 16) / CGFloat(rows), w = table.width / 2 - 22, size = min(33, rh * 0.74)
            for (l, name) in game.lines.enumerated() {
                let x = table.minX + (l < rows ? 0 : table.width / 2 + 22), y = table.minY + 8 + (CGFloat(l % rows) + 0.5) * rh, win = winning.contains(l)
                if win { ScreenArt.fill(c, CGRect(x: x, y: y - rh / 2, width: w, height: rh), ScreenArt.ivory) }
                let ink = win ? col(0.06, 0.05, 0.05) : col(0.96, 0.83, 0.50)
                ReelPrint.left(c, name, CGPoint(x: x + 22, y: y), size, win ? ScreenArt.bold : ScreenArt.medium, ink)
                ReelPrint.right(c, game.pays(line: l, coins: coins).formatted(), CGPoint(x: x + w - 22, y: y), size, ScreenArt.bold, ink)
            }
        } else {
            let colW = columnWidth, nameW = table.width - CGFloat(columns.count) * colW, rh = (table.height - 16) / CGFloat(game.lines.count), size = min(31, rh * 0.70)
            if !triple { ScreenArt.fill(c, CGRect(x: table.minX + nameW + CGFloat(coins - 1) * colW, y: table.minY, width: colW, height: table.height), k.lit, 0) }
            for (l, name) in game.lines.enumerated() {
                let y = table.minY + 8 + (CGFloat(l) + 0.5) * rh, win = winning.contains(l)
                if win { ScreenArt.fill(c, CGRect(x: table.minX, y: y - rh / 2, width: table.width, height: rh), ScreenArt.ivory) }
                let ink = win ? col(0.06, 0.05, 0.05) : col(0.96, 0.83, 0.50)
                ReelPrint.left(c, name, CGPoint(x: table.minX + 22, y: y), size, win ? ScreenArt.bold : ScreenArt.medium, ink)
                for (j, n) in columns.enumerated() {
                    ReelPrint.right(c, game.pays(line: l, coins: n).formatted(), CGPoint(x: table.minX + nameW + CGFloat(j + 1) * colW - 24, y: y), size, ScreenArt.bold, ink)
                }
            }
        }

        // the hands
        for h in 0..<(triple ? 3 : 1) {
            for i in 0..<5 {
                let r = cardRect(h, i), open = hands.indices.contains(h) && t >= revealAt[h][i]
                if open, case .card(let card) = hands[h][i] { ScreenArt.card(c, card, r) }
                else if open { Self.joker(c, r) }
                else { ScreenArt.card(c, nil, r) }
                guard h == 0, phase == .dealt || (phase == .done && held[i]) else { continue }
                if held[i] { SlotArt.text(c, "Held", CGPoint(x: r.midX, y: r.minY - 20), size: 27, font: ScreenArt.bold, fill: ScreenArt.ivory) }
                else if hint?[i] == true { SlotArt.text(c, "Hold", CGPoint(x: r.midX, y: r.minY - 20), size: 25, font: ScreenArt.medium, fill: ScreenArt.dim) }
            }
            if triple, settled, lines[h] < game.lines.count {
                let r = cardRect(h, 4)
                ReelPrint.left(c, game.lines[lines[h]], CGPoint(x: r.maxX + 26, y: r.midY - 20), 27, ScreenArt.medium, ScreenArt.ivory)
                ReelPrint.left(c, (game.pays(line: lines[h], coins: coins) * denomination).formatted(), CGPoint(x: r.maxX + 26, y: r.midY + 20), 34, ScreenArt.bold, ScreenArt.ivory)
            }
        }
        ScreenArt.meters(c, credit: wallet.balance, bet: bet, betNote: triple ? "3 hands × \(coins) × \(denomination)" : "\(coins) × \(denomination)", win: lastWin, message: statusLine)
        return SlotArt.image(c)
    }

    /// The joker: a jester's cap in two printed colours.
    static func joker(_ c: CGContext, _ r: CGRect) {
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: r.height * 0.02), blur: r.height * 0.04, color: col(0, 0, 0, 0.55))
        ScreenArt.fill(c, r.insetBy(dx: 1, dy: 1), col(0.96, 0.95, 0.92), r.width * 0.06); c.restoreGState()
        let w = r.width, p = CGPoint(x: r.midX, y: r.midY + w * 0.12)
        for (dx, top, fill) in [(-0.34, -0.30, ReelPrint.red), (0.34, -0.30, ReelPrint.blue), (0.0, -0.48, ReelPrint.gold)] as [(CGFloat, CGFloat, CGColor)] {
            let tip = CGPoint(x: p.x + dx * w, y: p.y + top * w), horn = CGMutablePath()
            horn.move(to: CGPoint(x: p.x - 0.22 * w, y: p.y + 0.12 * w))
            horn.addQuadCurve(to: tip, control: CGPoint(x: p.x + (dx - 0.16) * w * 0.9, y: p.y - 0.22 * w))
            horn.addQuadCurve(to: CGPoint(x: p.x + 0.22 * w, y: p.y + 0.12 * w), control: CGPoint(x: p.x + (dx + 0.16) * w * 0.9, y: p.y - 0.22 * w))
            horn.closeSubpath()
            c.setLineJoin(.round); c.addPath(horn); c.setStrokeColor(ReelPrint.ink); c.setLineWidth(w * 0.02); c.strokePath()
            c.addPath(horn); c.setFillColor(fill); c.fillPath()
            let b = CGRect(x: tip.x - w * 0.045, y: tip.y - w * 0.045, width: w * 0.09, height: w * 0.09)
            c.setFillColor(ReelPrint.gold); c.fillEllipse(in: b); c.setStrokeColor(ReelPrint.ink); c.setLineWidth(w * 0.012); c.strokeEllipse(in: b)
        }
        ScreenArt.fill(c, CGRect(x: p.x - 0.25 * w, y: p.y + 0.10 * w, width: 0.50 * w, height: 0.09 * w), ReelPrint.ink, w * 0.03)
        SlotArt.text(c, "Joker", CGPoint(x: r.midX, y: p.y + 0.34 * w), size: w * 0.17, font: "Rockwell-Bold", fill: ReelPrint.ink)
    }
}
