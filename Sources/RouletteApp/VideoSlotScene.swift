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
import VideoSlotCore

private func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }

/// A five-reel video slot: the rules are a `VideoSlotGame`, the look a `ScreenTheme` and its rendered symbols.

@MainActor @Observable
final class VideoSlotModel: ScreenGame {
    enum Phase: Equatable { case idle, spinning, showing }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let game: VideoSlotGame
    let frame: ScreenFrame
    static let betSteps = [1, 2, 5, 10, 25, 50]

    var betIndex = 1 { didSet { overlayVersion += 1 } }
    private(set) var phase: Phase = .idle
    private(set) var freeSpinsLeft = 0
    private(set) var freeSpinsTotal = 0
    private(set) var freeSpinWinnings = 0
    private(set) var lastWin = 0
    private(set) var message = "Press spin"
    private(set) var overlayVersion = 0
    private(set) var notice: String? { didSet { overlayVersion += 1 } }
    private(set) var showingPays = false

    var betPerLine: Int { Self.betSteps[betIndex] }
    var totalBet: Int { betPerLine * game.lines }
    var inFreeSpins: Bool { freeSpinsLeft > 0 || (phase != .idle && freeSpinsTotal > 0) }
    var canLeave: Bool { phase == .idle && freeSpinsLeft == 0 && autoSpins == 0 }

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var rest: [Int]
    @ObservationIgnored private var target: [Int]
    @ObservationIgnored private var start: Double = -100
    @ObservationIgnored private var stopAt: [Double] = Array(repeating: 0, count: 5)
    @ObservationIgnored private var travel: [Float] = Array(repeating: 0, count: 5)
    @ObservationIgnored private var result: SpinResult?
    @ObservationIgnored private var shownWin = -1            // index into lineWins being shown, -1 = all
    @ObservationIgnored private var countUp: (from: Int, to: Int, start: Double)?
    @ObservationIgnored private var forced: [Int]?
    @ObservationIgnored private var showToken = 0
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet, id: String) {
        self.wallet = wallet
        game = VideoSlotGame.all.first { $0.id == id }!
        frame = ScreenFrame(id)
        var g = SystemRandomNumberGenerator()
        rest = game.spin(using: &g)
        target = rest
    }

    func forceForReview(_ stops: [Int]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil, stops.count == 5 else { return }
        forced = stops
    }

    var statusLine: String { notice ?? message }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if self.notice == s { self.notice = nil }
        }
    }

    func betUp() { guard phase == .idle, freeSpinsLeft == 0 else { return }; betIndex = min(betIndex + 1, Self.betSteps.count - 1) }
    func betDown() { guard phase == .idle, freeSpinsLeft == 0 else { return }; betIndex = max(betIndex - 1, 0) }
    func topUp() { wallet.balance += Wallet.starting; overlayVersion += 1 }

    /// Spins left to play by themselves (the A key).
    private(set) var autoSpins = 0
    func toggleAuto() {
        if autoSpins > 0 { stopAuto(); return }
        guard phase == .idle || phase == .showing, freeSpinsLeft == 0 else { return }
        autoSpins = 25
        spin()
    }
    func stopAuto() { autoSpins = 0; overlayVersion += 1 }

    func spin() {
        guard phase == .idle || phase == .showing else { return }
        showingPays = false
        let free = freeSpinsLeft > 0
        if !free {
            guard wallet.balance >= totalBet else { autoSpins = 0; flash(wallet.balance == 0 ? "Out of credits" : "Not enough credits for this bet"); return }
            autoSpins = max(0, autoSpins - 1)
            wallet.balance -= totalBet
            wallet.record(machineID, staked: totalBet, returned: 0)
            freeSpinsTotal = 0
            freeSpinWinnings = 0
        } else {
            freeSpinsLeft -= 1
        }
        showToken += 1
        let stops = forced ?? game.spin(using: &rng)
        forced = nil
        let r = game.evaluate(stops: stops, betPerLine: betPerLine, freeSpin: free)
        result = r
        target = stops
        shownWin = -1
        countUp = nil
        lastWin = 0
        let t = now()
        start = t
        // reels stop left to right; two scatters showing stretch the rest out (the anticipation)
        var at = t + 0.85
        var scatters = 0
        for i in 0..<5 {
            stopAt[i] = at
            let n = game.strips[i].count
            let T = Float(at - t - 0.12)
            let base = Float(((rest[i] - stops[i]) % n + n) % n)
            var d = base
            while d < 19 * T { d += Float(n) }
            travel[i] = d
            if (0..<3).contains(where: { r.window[i][$0] == .scatter }) { scatters += 1 }
            at += scatters >= 2 && i < 4 ? 0.95 : 0.24
        }
        phase = .spinning
        message = free ? "Free spin \(freeSpinsTotal - freeSpinsLeft) of \(freeSpinsTotal)" : autoSpins > 0 ? "\(autoSpins) more by itself. A stops" : "Good luck"
        overlayVersion += 1
        // sound: the reels' whirr and a soft thud as each one lands
        var ev: [(t: Float, strength: Float, kind: Int)] = []
        var s = 0.05
        while s < stopAt[4] - t { ev.append((Float(s), 0.07, 7)); s += 0.06 }
        for i in 0..<5 { ev.append((Float(stopAt[i] - t), 0.6, 6)) }
        audio?.schedule(ev, startingIn: 0)
        let token = showToken
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(self.stopAt[4] - self.now() + 0.3))
            guard token == self.showToken else { return }
            self.landed(free: free)
        }
    }

    private func landed(free: Bool) {
        guard let r = result else { return }
        rest = target
        start = -100
        let won = r.total * r.multiplier
        lastWin = won
        if free { freeSpinWinnings += won }
        if r.freeSpinsAwarded > 0 {
            freeSpinsLeft += r.freeSpinsAwarded
            freeSpinsTotal += r.freeSpinsAwarded
        }
        if won > 0 {
            wallet.balance += won
            wallet.add(machineID, returned: won)
            countUp = (0, won, now())
            phase = .showing
            let names = r.lineWins.prefix(2).map { "\($0.count) × \(game.name($0.symbol))" }.joined(separator: ", ")
            message = names.isEmpty ? "\(r.scatterCount) × \(game.name(.scatter))" : names + (r.lineWins.count > 2 ? " and \(r.lineWins.count - 2) more" : "")
            audio?.schedule((0..<min(30, 4 + won / max(1, totalBet) * 3)).map { (Float($0) * 0.05, 0.5, 8) }, startingIn: 0.05)
        } else {
            phase = .idle
            message = freeSpinsLeft > 0 ? "\(freeSpinsLeft) free spins left" : "No win. Press spin"
        }
        if r.freeSpinsAwarded > 0 {
            message = "\(r.freeSpinsAwarded) free spins" + (game.freeSpinMultiplier > 1 ? ", every win \(["", "", "doubled", "tripled"][min(3, game.freeSpinMultiplier)])" : "")
        }
        overlayVersion += 1
        // cycle through the line wins, then carry on (free spins play themselves)
        let token = showToken
        Task { @MainActor in
            let lines = r.lineWins.count
            if won > 0 {
                try? await Task.sleep(for: .seconds(1.4))
                for k in 0..<lines where lines > 1 {
                    guard token == self.showToken else { return }
                    self.shownWin = k; self.overlayVersion += 1
                    try? await Task.sleep(for: .seconds(1.0))
                }
                guard token == self.showToken else { return }
                self.shownWin = -1; self.overlayVersion += 1
                if self.phase == .showing { self.phase = .idle }
            }
            if self.freeSpinsLeft > 0 {
                try? await Task.sleep(for: .seconds(r.freeSpinsAwarded > 0 ? 1.8 : 0.6))
                guard token == self.showToken else { return }
                self.spin()
            } else if free || r.freeSpinsAwarded > 0, self.freeSpinsTotal > 0, self.phase == .idle {
                self.message = "Free spins paid \(self.freeSpinWinnings.formatted())"
                self.overlayVersion += 1
            }
            if self.autoSpins > 0, self.freeSpinsLeft == 0 {
                try? await Task.sleep(for: .seconds(0.7))
                guard token == self.showToken, self.autoSpins > 0 else { return }
                self.spin()
            }
        }
        // the win meter counts up
        Task { @MainActor in
            for _ in 0..<24 {
                try? await Task.sleep(for: .seconds(0.05))
                guard token == self.showToken else { return }
                self.overlayVersion += 1
            }
            self.countUp = nil
        }
    }

    // MARK: shader state

    static let reelPx = CGRect(x: 90, y: 34, width: 1420, height: 708)
    static let reelRect = SIMD4<Float>(Float(reelPx.minX) / 1600, Float(reelPx.minY) / 900, Float(reelPx.width) / 1600, Float(reelPx.height) / 900)

    func reels(at t: Double) -> ScreenReels? {
        var pos = [Float](repeating: 0, count: 5), speed = [Float](repeating: 0, count: 5)
        for i in 0..<5 {
            let n = Float(game.strips[i].count)
            guard start > -50 else { pos[i] = Float(rest[i]); continue }
            let dt = Float(t - start), T = Float(stopAt[i] - start), D = travel[i]
            let p0 = Float(rest[i])
            var p: Float
            if dt < 0.12 { p = p0 + 0.22 * sin(dt / 0.12 * .pi) }
            else if dt < T {
                let v = D / (T - 0.12)
                p = p0 - v * (dt - 0.12); speed[i] = v
            } else {
                let e = dt - T
                p = p0 - D - 0.20 * sin(e * 2 * .pi / 0.26) * exp(-e / 0.07)
            }
            pos[i] = (p.truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n)
        }
        var mask: UInt32 = 0
        if phase == .showing || shownWin >= 0, let r = result, start < -50 {
            let wins = shownWin >= 0 && shownWin < r.lineWins.count ? [r.lineWins[shownWin]] : r.lineWins
            for w in wins { for p in w.positions { mask |= 1 << UInt32(p.reel * 3 + p.row) } }
            if r.scatterPay > 0 && shownWin < 0 {
                for p in r.scatterPositions { mask |= 1 << UInt32(p.reel * 3 + p.row) }
            }
        }
        return ScreenReels(rect: Self.reelRect, position: pos, speed: speed, length: game.strips.map { Float($0.count) },
                           winMask: mask)
    }

    func strip() -> (image: CGImage, rows: Int)? { ScreenTheme.strip(game) }

    func click(uv: SIMD2<Float>) { showingPays ? togglePays() : spin() }

    /// Help, bet down, bet up, bet max, spin.
    func pressKey(_ i: Int) { [togglePays, betDown, betUp, betMax, spin][min(i, 4)]() }
    func betMax() {
        guard phase == .idle, freeSpinsLeft == 0 else { return }
        betIndex = Self.betSteps.count - 1
        while betIndex > 0 && totalBet > wallet.balance { betIndex -= 1 }
        spin()
    }
    func togglePays() { guard phase == .idle, freeSpinsLeft == 0 else { return }; showingPays.toggle(); overlayVersion += 1 }

    // MARK: overlay

    func overlay() -> CGImage {
        let c = SlotArt.canvas(ScreenArt.W, ScreenArt.H), th = ScreenTheme.of(game.id), reel = Self.reelPx
        ScreenArt.fill(c, ScreenArt.full, th.ground)
        if showingPays { pays(c, th) } else {
            c.saveGState(); c.setBlendMode(.clear); c.fill(reel); c.restoreGState()      // the shader draws the reels here
            c.setFillColor(th.ground)
            for k in 1..<5 { c.fill(CGRect(x: reel.minX + CGFloat(k) * reel.width / 5 - 3, y: reel.minY, width: 6, height: reel.height)) }
            c.setStrokeColor(th.rule); c.setLineWidth(3); c.stroke(reel.insetBy(dx: -4, dy: -4))
            if let r = result, start < -50, phase == .showing || shownWin >= 0 {
                for k in r.expandedReels {          // a wild that has spread over its whole reel
                    let x = reel.minX + CGFloat(k) * reel.width / 5
                    c.setFillColor(th.reel.0); c.fill(CGRect(x: x + 3, y: reel.minY, width: reel.width / 5 - 6, height: reel.height))
                    ScreenArt.symbol(c, game.id, .wild, CGPoint(x: x + reel.width / 10, y: reel.midY), reel.width / 5 * 0.98, shadow: 12)
                }
                wins(c, r, reel)
            }
        }
        let shown = countUp.map { Int(Double($0.to) * min(1, (now() - $0.start) / 1.1)) } ?? (inFreeSpins ? freeSpinWinnings : lastWin)
        ScreenArt.meters(c, credit: wallet.balance, bet: totalBet, betNote: "\(game.lines) lines × \(betPerLine)", win: shown, message: statusLine)
        return SlotArt.image(c)
    }

    /// The winning lines: one thin line through the cells and a frame round each.
    private func wins(_ c: CGContext, _ r: SpinResult, _ reel: CGRect) {
        let list = shownWin >= 0 && shownWin < r.lineWins.count ? [r.lineWins[shownWin]] : r.lineWins
        let cw = reel.width / 5, ch = reel.height / 3
        c.setLineJoin(.round); c.setLineCap(.round)
        for w in list {
            let line = game.paylines[w.line], path = CGMutablePath()
            path.addLines(between: line.enumerated().map { CGPoint(x: reel.minX + (CGFloat($0) + 0.5) * cw, y: reel.minY + (CGFloat($1) + 0.5) * ch) })
            for p in w.positions { path.addPath(SlotArt.roundRect(CGRect(x: reel.minX + CGFloat(p.reel) * cw, y: reel.minY + CGFloat(p.row) * ch, width: cw, height: ch).insetBy(dx: 9, dy: 7), 6)) }
            for (wd, cl) in [(CGFloat(9), col(0.03, 0.02, 0.02, 0.75)), (4, ScreenArt.ivory)] { c.addPath(path); c.setStrokeColor(cl); c.setLineWidth(wd); c.strokePath() }
        }
        guard shownWin >= 0, let w = list.first else { return }
        let text = "Line \(w.line + 1): \((w.pay * r.multiplier).formatted())", width = SlotArt.width(text, size: 32, font: ScreenArt.bold) + 48
        ScreenArt.fill(c, CGRect(x: 800 - width / 2, y: reel.maxY - 62, width: width, height: 52), col(0.02, 0.02, 0.02, 0.88), 4)
        SlotArt.text(c, text, CGPoint(x: 800, y: reel.maxY - 36), size: 32, font: ScreenArt.bold, fill: ScreenArt.ivory)
    }

    /// The help page: what every symbol pays for the line bet, and how the free spins work.
    private func pays(_ c: CGContext, _ th: ScreenTheme) {
        let order: [VSymbol] = [.wild] + VSymbol.high + [.ace, .king, .queen, .jack, .ten]
        let shown = order.filter { game.paytable[$0] != nil }
        ReelPrint.left(c, "Pays for five, four and three on a line", CGPoint(x: 70, y: 56), 32, ScreenArt.bold, ScreenArt.ivory)
        for (k, s) in shown.enumerated() {
            let x = 70 + CGFloat(k % 4) * 372, y = 172 + CGFloat(k / 4) * 158
            ScreenArt.symbol(c, game.id, s, CGPoint(x: x + 66, y: y), 128)
            for (j, v) in (game.paytable[s] ?? []).reversed().enumerated() where v > 0 {
                let ly = y + CGFloat(j - 1) * 40
                ReelPrint.left(c, "\(5 - j)", CGPoint(x: x + 148, y: ly), 25, ScreenArt.medium, ScreenArt.dim)
                ReelPrint.left(c, (v * betPerLine).formatted(), CGPoint(x: x + 182, y: ly), 30, ScreenArt.bold, ScreenArt.ivory)
            }
        }
        let y: CGFloat = 640
        ScreenArt.symbol(c, game.id, .scatter, CGPoint(x: 136, y: y + 42), 120)
        ScreenArt.symbol(c, game.id, .wild, CGPoint(x: 870, y: y + 42), 120)
        let sc = zip(3..., zip(game.scatterPays, game.freeSpinAwards)).map { n, p in p.1 > 0 ? "\(n) start \(p.1) free spins" : "\(n) pay \(p.0) times the bet" }
        for (k, l) in sc.enumerated() { ReelPrint.left(c, l, CGPoint(x: 220, y: y + 4 + CGFloat(k) * 38), 26, ScreenArt.medium, ScreenArt.ivory) }
        for (k, l) in Self.wrap("Stands for every symbol but the \(game.name(.scatter).lowercased()). " + game.feature, 560).prefix(3).enumerated() {
            ReelPrint.left(c, l, CGPoint(x: 954, y: y + 4 + CGFloat(k) * 38), 26, ScreenArt.medium, ScreenArt.ivory)
        }
    }

    private static func wrap(_ s: String, _ width: CGFloat) -> [String] {
        var out = [""]
        for w in s.split(separator: " ") {
            let t = out.last!.isEmpty ? String(w) : out.last! + " " + w
            if SlotArt.width(t, size: 26, font: ScreenArt.medium) > width { out.append(String(w)) } else { out[out.count - 1] = t }
        }
        return out
    }
}
