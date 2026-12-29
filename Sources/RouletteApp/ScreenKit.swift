import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import BlackjackCore
import VideoSlotCore

/// A cabinet with a video screen. The cabinet is in the plate; the screen is a live quad on its face
/// (texMode 12): the reels are scrolled in the shader from a symbol strip, and everything else (meters,
/// winning lines, cards) is a CoreGraphics overlay redrawn when something changes.
/// Machine-local frame as for reel machines: u across, v up from the screen centre, w towards the player.
struct ScreenFrame: Sendable {
    let id: String
    let center: SIMD3<Float>
    let halfSize: SIMD2<Float>
    func world(_ u: Float, _ v: Float, _ w: Float) -> SIMD3<Float> { center + SIMD3(-w, v, u) }

    init(_ id: String) {
        self.id = id
        center = Machines.window(id)
        let h = Machines.cabinet(id).halfSize
        halfSize = SIMD2(h[0], h[1])
    }

    /// Screen quad: uv (0,0) at the top left as seen by the player.
    func mesh() -> MeshData {
        var m = MeshData()
        let n = SIMD3<Float>(-1, 0, 0)
        for (u, v, uv) in [(-halfSize.x, halfSize.y, SIMD2<Float>(0, 0)), (halfSize.x, halfSize.y, SIMD2<Float>(1, 0)),
                           (-halfSize.x, -halfSize.y, SIMD2<Float>(0, 1)), (halfSize.x, -halfSize.y, SIMD2<Float>(1, 1))] {
            m.add(world(u, v, 0.001) - center, n, uv)
        }
        m.i += [0, 2, 1, 1, 2, 3]
        return m
    }

    /// Where a ray (eye + direction) meets the screen, in uv; nil if off the screen.
    func uv(eye: SIMD3<Float>, dir: SIMD3<Float>) -> SIMD2<Float>? {
        guard abs(dir.x) > 1e-5 else { return nil }
        let t = (center.x - 0.001 - eye.x) / dir.x
        guard t > 0 else { return nil }
        let h = eye + dir * t
        let q = SIMD2((h.z - center.z + halfSize.x) / (2 * halfSize.x), (halfSize.y - h.y + center.y) / (2 * halfSize.y))
        return (q.x >= 0 && q.x <= 1 && q.y >= 0 && q.y <= 1) ? q : nil
    }
}

/// Reel state the shader needs to draw the video reels.
struct ScreenReels {
    var rect: SIMD4<Float>          // reel area in screen uv: x0, y0, width, height
    var position: [Float]           // top-row stop of each reel (continuous)
    var speed: [Float]              // stops per second
    var length: [Float]             // stops on each strip
    var winMask: UInt32             // bit reel*3+row: cells in the win being shown
}

@MainActor protocol ScreenGame: CabinetGame {
    var frame: ScreenFrame { get }
    /// Bumped whenever the overlay must be redrawn.
    var overlayVersion: Int { get }
    /// The shared credits, shown on the screen's meters: a change made at another game redraws them too.
    var wallet: Wallet { get }
    func overlay() -> CGImage
    func reels(at t: Double) -> ScreenReels?
    /// The symbols the shader scrolls, for machines with reels.
    func strip() -> (image: CGImage, rows: Int)?
    func click(uv: SIMD2<Float>)
}
extension ScreenGame {
    var camera: String { frame.id }
    var machineID: String { frame.id }
    func strip() -> (image: CGImage, rows: Int)? { nil }
}

private func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }

/// What the machines' screens have in common: 1600 × 900, one sans face in sentence case, flat grounds.
@MainActor enum ScreenArt {
    static let W = 1600, H = 900
    static let full = CGRect(x: 0, y: 0, width: 1600, height: 900)
    static let medium = "AvenirNext-Medium", bold = "AvenirNext-DemiBold"
    static let ivory = col(0.95, 0.92, 0.84), dim = col(0.95, 0.92, 0.84, 0.62)
    /// The smallest type on a screen, larger where the screen itself is small.
    static let small: CGFloat = UI.touch ? 29 : 21
    static let band = CGRect(x: 0, y: 776, width: 1600, height: 124)

    static func fill(_ c: CGContext, _ r: CGRect, _ color: CGColor, _ radius: CGFloat = 0) {
        c.setFillColor(color); c.addPath(SlotArt.roundRect(r, radius)); c.fillPath()
    }

    /// The strip along the foot of every screen: credits, bet, win, and the machine's message.
    static func meters(_ c: CGContext, credit: Int, bet: Int, betNote: String, win: Int, message: String) {
        fill(c, band, col(0.012, 0.012, 0.013, 0.94))
        func meter(_ label: String, _ value: String, _ x: CGFloat) {
            ReelPrint.left(c, label, CGPoint(x: x, y: band.minY + 32), small, medium, dim)
            ReelPrint.left(c, value, CGPoint(x: x, y: band.minY + 80), 46, bold, ivory)
        }
        meter("Credits", credit.formatted(), 48)
        meter("Bet, \(betNote)", bet.formatted(), 340)
        ReelPrint.right(c, "Win", CGPoint(x: 1552, y: band.minY + 32), small, medium, dim)
        ReelPrint.right(c, win.formatted(), CGPoint(x: 1552, y: band.minY + 80), 46, bold, ivory)
        SlotArt.text(c, message, CGPoint(x: 960, y: band.midY), size: min(28, 28 * 660 / max(660, SlotArt.width(message, size: 28, font: medium))), font: medium, fill: ivory)
    }

    // MARK: symbols and cards

    private static var pictures: [String: CGImage] = [:]
    /// Assets/symbols/<theme>/<name>.png, modelled and rendered by tools/symbols.
    static func picture(_ theme: String, _ name: String) -> CGImage? {
        let k = "\(theme)/\(name)"
        if let i = pictures[k] { return i }
        guard let src = CGImageSourceCreateWithURL(Assets.url("symbols/\(k).png") as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        pictures[k] = i
        return i
    }

    static func image(_ c: CGContext, _ i: CGImage, _ r: CGRect, shadow: CGFloat = 0) {
        c.saveGState()
        if shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: -shadow * 0.55), blur: shadow, color: col(0, 0, 0, 0.55)) }
        c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1)
        c.draw(i, in: CGRect(origin: .zero, size: r.size))
        c.restoreGState()
    }

    static func assetName(_ s: VSymbol) -> String {
        if let k = VSymbol.high.firstIndex(of: s) { return "high\(k + 1)" }
        return ["wild", "scatter", "ace", "king", "queen", "jack", "ten"][[.wild, .scatter, .ace, .king, .queen, .jack, .ten].firstIndex(of: s)!]
    }

    static func symbol(_ c: CGContext, _ theme: String, _ s: VSymbol, _ p: CGPoint, _ size: CGFloat, shadow: CGFloat = 0) {
        if let i = picture(theme, assetName(s)) { image(c, i, CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), shadow: shadow) }
        else { SlotArt.text(c, assetName(s), p, size: size * 0.2, font: bold, fill: ivory) }
    }

    private static var faces: [Card: CGImage] = [:]
    private static var backImage: CGImage?
    /// A playing card, drawn once and kept.
    static func card(_ c: CGContext, _ card: Card?, _ r: CGRect) {
        func render(_ draw: (CGContext) -> Void) -> CGImage { let k = SlotArt.canvas(Cards.tileW, Cards.tileH); draw(k); return k.makeImage()! }
        let i: CGImage
        if let card { i = faces[card] ?? render { Cards.drawFace($0, card, origin: .zero) }; faces[card] = i }
        else { i = backImage ?? render { Cards.drawBack($0, origin: .zero) }; backImage = i }
        image(c, i, r, shadow: r.height * 0.04)
    }
}

/// The colours of one video slot, each taken from a material: lacquer, papyrus, slate, silk.
struct ScreenTheme {
    let ground: CGColor
    /// Centre and edge of the paper (or stone, or cloth) the symbols stand on.
    let reel: (CGColor, CGColor)
    /// The line between reels and the win marks.
    let rule: CGColor

    static func of(_ id: String) -> ScreenTheme {
        switch id {
        case "emperor": ScreenTheme(ground: col(0.20, 0.010, 0.012), reel: (col(0.105, 0.105, 0.115), col(0.035, 0.035, 0.04)), rule: col(0.80, 0.80, 0.82))
        case "pharaoh": ScreenTheme(ground: col(0.10, 0.065, 0.03), reel: (col(0.80, 0.68, 0.47), col(0.62, 0.49, 0.30)), rule: col(0.36, 0.23, 0.09))
        case "klondike": ScreenTheme(ground: col(0.055, 0.035, 0.02), reel: (col(0.30, 0.205, 0.13), col(0.17, 0.11, 0.065)), rule: col(0.70, 0.52, 0.28))
        case "jewels": ScreenTheme(ground: col(0.015, 0.016, 0.05), reel: (col(0.075, 0.09, 0.25), col(0.03, 0.036, 0.12)), rule: col(0.76, 0.72, 0.60))
        case "deepwater": ScreenTheme(ground: col(0.004, 0.035, 0.05), reel: (col(0.03, 0.30, 0.36), col(0.008, 0.13, 0.18)), rule: col(0.72, 0.68, 0.50))
        case "orchard": ScreenTheme(ground: col(0.04, 0.10, 0.045), reel: (col(0.87, 0.83, 0.73), col(0.74, 0.69, 0.57)), rule: col(0.24, 0.34, 0.17))
        default: ScreenTheme(ground: col(0.015, 0.016, 0.02), reel: (col(0.155, 0.165, 0.19), col(0.065, 0.07, 0.085)), rule: col(0.62, 0.64, 0.68))
        }
    }

    /// The symbol strips of the five reels side by side, one cell per stop, for the shader.
    @MainActor static func strip(_ g: VideoSlotGame) -> (image: CGImage, rows: Int) {
        let cw = 284, ch = 236, rows = g.strips.map(\.count).max()!, th = of(g.id)
        let c = SlotArt.canvas(cw * 5, ch * rows)
        for r in 0..<5 {
            let x0 = CGFloat(r * cw), band = CGRect(x: x0, y: 0, width: CGFloat(cw), height: CGFloat(ch * rows))
            c.saveGState(); c.clip(to: band)
            SlotArt.linear(c, CGPoint(x: x0, y: 0), CGPoint(x: x0 + CGFloat(cw), y: 0), [th.reel.1, th.reel.0, th.reel.0, th.reel.1], [0, 0.32, 0.68, 1])
            for (k, s) in g.strips[r].enumerated() {
                // every symbol inside its own cell: a stop at the end of a strip must not bleed into the next reel's
                ScreenArt.symbol(c, g.id, s, CGPoint(x: x0 + CGFloat(cw) / 2, y: (CGFloat(k) + 0.5) * CGFloat(ch)), s.isRoyal ? 190 : 216, shadow: 9)
            }
            c.restoreGState()
        }
        return (SlotArt.image(c), rows)
    }
}
