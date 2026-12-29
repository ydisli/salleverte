import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import Observation
import QuartzCore
import KenoCore

private func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }

/// Video keno on the last cabinet of the slot bank: an 80-number board on the screen, 20 balls drawn
/// one by one, the pay table for the marked spot count beside it.
@MainActor @Observable
final class KenoModel: ScreenGame {
    enum Phase: Equatable { case marking, drawing, done }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    let frame = ScreenFrame("keno")
    static let betSteps = [1, 2, 5, 10, 25, 50, 100]
    static let ballInterval = 0.14

    private(set) var phase: Phase = .marking
    private(set) var marked: Set<Int> = []
    private(set) var drawn: [Int] = []
    private(set) var lastWin = 0
    private(set) var lastHits = 0
    private(set) var overlayVersion = 0
    private(set) var notice: String?
    var betIndex = 0 { didSet { overlayVersion += 1 } }

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var drawAt: Double = -100
    @ObservationIgnored private var forced: [Int]?
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }

    init(wallet: Wallet) { self.wallet = wallet }

    var bet: Int { Self.betSteps[betIndex] }
    var canLeave: Bool { phase != .drawing }
    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .marking: return marked.isEmpty ? "Mark up to ten numbers" : "\(marked.count) marked. Press play"
        case .drawing: return "Drawing…"
        case .done: return lastWin > 0 ? "\(lastHits) of \(marked.count) caught" : "\(lastHits) of \(marked.count) caught, no win"
        }
    }

    func flash(_ s: String) {
        notice = s
        overlayVersion += 1
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if self.notice == s { self.notice = nil; self.overlayVersion += 1 }
        }
    }

    func forceForReview(marked m: Set<Int>, draw: [Int]?) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        marked = m
        forced = draw
        overlayVersion += 1
    }

    /// Balls out so far.
    func revealed(at t: Double) -> Int {
        guard phase != .marking else { return 0 }
        return max(0, min(Keno.drawn, Int((t - drawAt) / Self.ballInterval)))
    }

    private func startMarking() {
        guard phase == .done else { return }
        phase = .marking
        drawn = []
        lastWin = 0
    }

    func toggle(_ n: Int) {
        guard phase != .drawing, (1...Keno.numbers).contains(n) else { return }
        startMarking()
        if marked.contains(n) { marked.remove(n) }
        else if marked.count >= Keno.maxSpots { flash("Ten spots at most"); return }
        else { marked.insert(n) }
        audio?.schedule([(t: 0, strength: 0.22, kind: 8)], startingIn: 0)
        overlayVersion += 1
    }

    func erase() { guard phase != .drawing else { return }; startMarking(); marked = []; overlayVersion += 1 }

    func quickPick() {
        guard phase != .drawing else { return }
        startMarking()
        let n = marked.isEmpty ? 8 : marked.count
        marked = Set(Array(1...Keno.numbers).shuffled(using: &rng).prefix(n))
        audio?.schedule((0..<n).map { (Float($0) * 0.03, 0.2, 8) }, startingIn: 0)
        overlayVersion += 1
    }

    func betUp() { guard phase != .drawing else { return }; betIndex = min(betIndex + 1, Self.betSteps.count - 1) }
    func betDown() { guard phase != .drawing else { return }; betIndex = max(betIndex - 1, 0) }
    func topUp() { wallet.balance += Wallet.starting; overlayVersion += 1 }

    func play() {
        guard phase != .drawing else { return }
        guard !marked.isEmpty else { flash("Mark at least one number"); return }
        guard wallet.balance >= bet else { flash(wallet.balance == 0 ? "Out of credits" : "Not enough credits for this bet"); return }
        wallet.balance -= bet
        drawn = forced ?? Keno.draw(using: &rng)
        forced = nil
        lastWin = 0
        lastHits = 0
        phase = .drawing
        drawAt = now()
        let dt = Self.ballInterval
        audio?.schedule(drawn.enumerated().map { k, n in (Float(Double(k + 1) * dt), marked.contains(n) ? 0.6 : 0.3, marked.contains(n) ? 8 : 5) }, startingIn: 0)
        let span = Double(Keno.drawn) * dt
        Task { @MainActor in
            let end = self.drawAt + span + 0.3
            while self.now() < end {
                try? await Task.sleep(for: .seconds(0.03))
                self.overlayVersion += 1
            }
            let r = Keno.settle(marked: self.marked, drawn: self.drawn, bet: self.bet)
            self.lastHits = r.hits
            self.lastWin = r.won
            self.wallet.balance += r.won
            self.wallet.record("keno", staked: self.bet, returned: r.won)
            self.phase = .done
            self.overlayVersion += 1
            if r.won > 0 { self.audio?.schedule((0..<min(24, 3 + r.won / max(1, self.bet))).map { (Float($0) * 0.05, 0.5, 8) }, startingIn: 0) }
        }
    }

    func reels(at t: Double) -> ScreenReels? { nil }

    // MARK: screen layout (px, 1600 x 900, y down)

    static let board = CGRect(x: 52, y: 92, width: 1040, height: 640)
    static func cell(_ n: Int) -> CGRect {
        let k = n - 1, r = k / 10, c = k % 10
        let w = board.width / 10, h = (board.height - 16) / 8
        return CGRect(x: board.minX + CGFloat(c) * w, y: board.minY + CGFloat(r) * h + (r >= 4 ? 16 : 0), width: w, height: h)
    }
    func click(uv: SIMD2<Float>) {
        let p = CGPoint(x: CGFloat(uv.x) * 1600, y: CGFloat(uv.y) * 900)
        if Self.board.contains(p) {
            for n in 1...Keno.numbers where Self.cell(n).contains(p) { toggle(n); return }
        }
        if ScreenArt.band.contains(p) { play() }
    }

    /// Quick pick, erase, bet up, play.
    func pressKey(_ i: Int) { [quickPick, erase, betCycle, play][min(i, 3)]() }
    private func betCycle() { guard phase != .drawing else { return }; betIndex = (betIndex + 1) % Self.betSteps.count }

    func overlay() -> CGImage {
        let c = SlotArt.canvas(ScreenArt.W, ScreenArt.H), t = now(), out = revealed(at: t)
        let seen = Set(drawn.prefix(out)), last = out > 0 ? drawn[out - 1] : nil
        ScreenArt.fill(c, ScreenArt.full, col(0.018, 0.075, 0.070))
        ReelPrint.left(c, "Mark up to ten", CGPoint(x: Self.board.minX, y: 48), 28, ScreenArt.medium, ScreenArt.dim)
        for n in 1...Keno.numbers {
            let r = Self.cell(n).insetBy(dx: 4, dy: 4), isMarked = marked.contains(n), isDrawn = seen.contains(n)
            ScreenArt.fill(c, r, isMarked ? col(0.90, 0.72, 0.36) : col(0.045, 0.145, 0.135), 4)
            if isDrawn {
                // the ball: ivory, red once it lands on a marked number
                let d = min(r.width, r.height) * 0.90, b = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
                c.setFillColor(isMarked ? ReelPrint.red : col(0.90, 0.87, 0.79)); c.fillEllipse(in: b)
                if n == last { c.setStrokeColor(ScreenArt.ivory); c.setLineWidth(4); c.strokeEllipse(in: b.insetBy(dx: -4, dy: -4)) }
            }
            SlotArt.text(c, "\(n)", CGPoint(x: r.midX, y: r.midY), size: 34, font: ScreenArt.bold,
                         fill: isDrawn && isMarked ? ScreenArt.ivory : isDrawn || isMarked ? col(0.06, 0.05, 0.04) : col(0.80, 0.86, 0.80))
        }
        // what the marked count pays, the row reached lit
        let panel = CGRect(x: 1130, y: 92, width: 418, height: 640), hits = marked.intersection(seen).count
        ScreenArt.fill(c, panel, col(0.008, 0.040, 0.038), 4)
        // nothing marked yet: the ten-number table, set dim, so the column is never empty
        let shown = marked.isEmpty ? 10 : marked.count
        ReelPrint.left(c, marked.isEmpty ? "Caught of ten" : "Caught", CGPoint(x: panel.minX + 26, y: panel.minY + 40), 25, ScreenArt.medium, ScreenArt.dim)
        ReelPrint.right(c, "Pays", CGPoint(x: panel.maxX - 26, y: panel.minY + 40), 25, ScreenArt.medium, ScreenArt.dim)
        let rows = (Keno.payTable[shown] ?? [:]).sorted { $0.key > $1.key }
        for (k, row) in rows.enumerated() {
            let y = panel.minY + 104 + CGFloat(k) * 60, lit = phase != .marking && !marked.isEmpty && row.key == hits
            if lit { ScreenArt.fill(c, CGRect(x: panel.minX, y: y - 28, width: panel.width, height: 56), ScreenArt.ivory) }
            let ink = lit ? col(0.06, 0.05, 0.05) : marked.isEmpty ? col(0.80, 0.86, 0.80) : ScreenArt.ivory
            ReelPrint.left(c, "\(row.key)", CGPoint(x: panel.minX + 26, y: y), 35, ScreenArt.bold, ink)
            ReelPrint.right(c, (row.value * bet).formatted(), CGPoint(x: panel.maxX - 26, y: y), 35, ScreenArt.bold, ink)
        }
        ScreenArt.meters(c, credit: wallet.balance, bet: bet, betNote: "one game", win: lastWin, message: statusLine)
        return SlotArt.image(c)
    }

    var hud: ScreenHUD {
        ScreenHUD(title: "Keno", detail: "Eighty numbers, twenty drawn. Ten caught of ten pays \(10_000.formatted()) times the bet",
                  broke: phase != .drawing && wallet.balance < bet, topUp: { self.topUp() })
        // quick pick, erase, bet and play are the cabinet's own keys
    }
}
