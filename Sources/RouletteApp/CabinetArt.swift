import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import BlackjackCore
import SlotCore
import RouletteCore
import VideoSlotCore

/// The art the Blender plates need (ROULETTE_EXPORT_ART=<dir>): strips, pay glasses, signs and screens, from
/// the same code that draws the live machines, so the ones in the background match the one being played.
@MainActor enum CabinetArt {
    static func exportAll(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        func put(_ img: CGImage, _ name: String) { SlotArt.save(img, (dir as NSString).appendingPathComponent(name)); print("ART \(name)") }
        put(BigSixModel.faceImage(), "bigsix_face.png")
        put(racetrack(), "racetrack.png")
        let casino = CasinoModel()
        for m in Machines.all {
            if Machines.cabinet(m.id).kind == "reels" {
                put(ReelPrint.strip(m.id), "strip_\(m.id).png"); put(ReelPrint.pays(m.id), "pay_\(m.id).png")
            } else {
                put(sign(m.id), "sign_\(m.id).png"); put(screen(casino.screenGame(m.id)!), "screen_\(m.id).png")
            }
        }
    }

    /// The racetrack for the roulette felt, drawn from the geometry the pointer uses (RouletteCore), one pixel a unit.
    /// The picture covers the band of felt from the layout's lower edge down: x 0...3600, y 1500...2200.
    static func racetrack() -> CGImage {
        let c = SlotArt.canvas(3600, 700)
        c.translateBy(x: 0, y: -1500)
        let line = SlotArt.col(0.93, 0.88, 0.74, 0.95)
        func outline(_ out: Double) -> CGPath {
            let p = CGMutablePath()
            for k in 0...720 {
                let q = Racetrack.point(Double(k) / 720 * Racetrack.perimeter, out: out).p, v = CGPoint(x: q.x, y: q.y)
                k == 0 ? p.move(to: v) : p.addLine(to: v)
            }
            p.closeSubpath()
            return p
        }
        func dot(_ s: Double, _ out: Double) -> CGPoint { let q = Racetrack.point(s, out: out).p; return CGPoint(x: q.x, y: q.y) }
        for (i, num) in EuropeanRoulette.wheelOrder.enumerated() {
            let p = CGMutablePath(), a = Racetrack.span(Double(i) - 0.5), b = Racetrack.span(Double(i) + 0.5), h = Racetrack.band / 2
            for k in 0...12 { let q = dot(a + (b - a) * Double(k) / 12, h); k == 0 ? p.move(to: q) : p.addLine(to: q) }
            for k in stride(from: 12, through: 0, by: -1) { p.addLine(to: dot(a + (b - a) * Double(k) / 12, -h)) }
            p.closeSubpath()
            c.addPath(p)
            c.setFillColor(num == 0 ? SlotArt.col(0.025, 0.20, 0.095) : EuropeanRoulette.redNumbers.contains(num) ? SlotArt.col(0.62, 0.06, 0.05) : SlotArt.col(0.05, 0.05, 0.05))
            c.fillPath()
            c.addPath(p); c.setStrokeColor(line); c.setLineWidth(5); c.strokePath()
            let m = Racetrack.centre(of: num)
            SlotArt.text(c, "\(num)", CGPoint(x: m.x, y: m.y), size: 58, font: "Didot-Bold", fill: line)
        }
        c.setStrokeColor(line); c.setLineWidth(8)
        for o in [Racetrack.band / 2, -Racetrack.band / 2] { c.addPath(outline(o)); c.strokePath() }
        for d in Racetrack.dividers { c.move(to: CGPoint(x: d.0.x, y: d.0.y)); c.addLine(to: CGPoint(x: d.1.x, y: d.1.y)) }
        c.strokePath()
        let y = (Racetrack.top + Racetrack.bottom) / 2
        let cut = Racetrack.dividers.map { ($0.0.x + $0.1.x) / 2 }
        for (s, x) in [("Zéro", (Racetrack.left + Racetrack.band + cut[2]) / 2 + 6), ("Voisins", (cut[2] + cut[0]) / 2), ("Orphelins", (cut[0] + cut[1]) / 2), ("Tiers", (cut[1] + Racetrack.right - Racetrack.band) / 2 + 20)] {
            SlotArt.text(c, s, CGPoint(x: x, y: y), size: s == "Zéro" ? 46 : 54, font: "Didot-Bold", fill: line)
        }
        return SlotArt.image(c)
    }

    /// A playing card drawn for a sign: heavy figures that still read from the aisle.
    private static func signCard(_ c: CGContext, _ card: Card, _ r: CGRect) {
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -7), blur: 14, color: SlotArt.col(0, 0, 0, 0.5))
        ScreenArt.fill(c, r, SlotArt.col(0.93, 0.91, 0.85), 13); c.restoreGState()
        let red = card.suit == .hearts || card.suit == .diamonds, ink = red ? ReelPrint.red : ReelPrint.ink
        let name = [1: "A", 11: "J", 12: "Q", 13: "K"][card.rank] ?? "\(card.rank)", suit = ["♠", "♥", "♦", "♣"][card.suit.rawValue]
        SlotArt.text(c, name, CGPoint(x: r.minX + 30, y: r.minY + 38), size: 56, font: "Rockwell-Bold", fill: ink)
        SlotArt.text(c, suit, CGPoint(x: r.minX + 30, y: r.minY + 88), size: 46, font: "Menlo-Regular", fill: ink)
        SlotArt.text(c, suit, CGPoint(x: r.midX + 12, y: r.midY + 34), size: 150, font: "Menlo-Regular", fill: ink)
    }

    /// A machine's screen as it stands between games.
    private static func screen(_ g: any ScreenGame) -> CGImage {
        let c = SlotArt.canvas(ScreenArt.W, ScreenArt.H)
        if let s = g.strip(), let r = g.reels(at: 0) {
            let area = CGRect(x: CGFloat(r.rect.x) * 1600, y: CGFloat(r.rect.y) * 900, width: CGFloat(r.rect.z) * 1600, height: CGFloat(r.rect.w) * 900)
            let cw = s.image.width / 5, ch = s.image.height / s.rows
            for reel in 0..<5 { for row in 0..<3 {
                let stop = (Int(r.position[reel]) + row) % Int(r.length[reel])
                if let cell = s.image.cropping(to: CGRect(x: reel * cw, y: stop * ch, width: cw, height: ch)) {
                    ScreenArt.image(c, cell, CGRect(x: area.minX + CGFloat(reel) * area.width / 5, y: area.minY + CGFloat(row) * area.height / 3, width: area.width / 5, height: area.height / 3))
                }
            } }
        }
        ScreenArt.image(c, g.overlay(), ScreenArt.full)
        return SlotArt.image(c)
    }

    /// The back-lit glass behind a machine's raised name: its ground, with its best symbols or cards at the ends.
    static func sign(_ id: String) -> CGImage {
        let W: CGFloat = 1700, H: CGFloat = 599, c = SlotArt.canvas(1700, 599)
        let slot = VideoSlotGame.all.contains { $0.id == id }
        func ground(_ mid: CGColor, _ edge: CGColor) { SlotArt.linear(c, CGPoint(x: 0, y: 0), CGPoint(x: W, y: 0), [edge, mid, mid, edge], [0, 0.35, 0.65, 1]) }
        if slot {
            // gilt letters need a deep ground, so the machines with pale reels take their second colour for the sign
            let t = ScreenTheme.of(id).reel, sign = ["pharaoh": (SlotArt.col(0.045, 0.10, 0.30), SlotArt.col(0.015, 0.04, 0.15)), "orchard": (SlotArt.col(0.055, 0.21, 0.085), SlotArt.col(0.02, 0.10, 0.04))][id] ?? t
            ground(sign.0, sign.1)
            ScreenArt.symbol(c, id, VSymbol.high[0], CGPoint(x: 190, y: H / 2), 350, shadow: 16)
            ScreenArt.symbol(c, id, .wild, CGPoint(x: W - 190, y: H / 2), 350, shadow: 16)
            return SlotArt.image(c)
        }
        let colours: [String: (CGColor, CGColor)] = [
            "jacks": (SlotArt.col(0.07, 0.11, 0.25), SlotArt.col(0.03, 0.05, 0.12)), "bonus": (SlotArt.col(0.42, 0.20, 0.03), SlotArt.col(0.22, 0.09, 0.01)),
            "ddbonus": (SlotArt.col(0.38, 0.03, 0.045), SlotArt.col(0.19, 0.01, 0.02)), "deuces": (SlotArt.col(0.03, 0.25, 0.13), SlotArt.col(0.01, 0.12, 0.06)),
            "joker": (SlotArt.col(0.16, 0.17, 0.19), SlotArt.col(0.07, 0.075, 0.085)), "triple": (SlotArt.col(0.25, 0.14, 0.07), SlotArt.col(0.12, 0.06, 0.03)),
            "keno": (SlotArt.col(0.03, 0.17, 0.155), SlotArt.col(0.012, 0.08, 0.072))]
        let k = colours[id]!; ground(k.0, k.1)
        if id == "keno" {
            for (n, x, y) in [(8, 170, 210), (80, 330, 370), (17, 1370, 370), (52, 1530, 210), (33, 150, 440), (64, 1550, 440)] as [(Int, CGFloat, CGFloat)] {
                let b = CGRect(x: x - 74, y: y - 74, width: 148, height: 148)
                c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -9), blur: 16, color: SlotArt.col(0, 0, 0, 0.5))
                c.setFillColor(n % 2 == 0 ? SlotArt.col(0.93, 0.90, 0.82) : ReelPrint.red); c.fillEllipse(in: b); c.restoreGState()
                SlotArt.text(c, "\(n)", CGPoint(x: x, y: y), size: 68, font: ScreenArt.bold, fill: n % 2 == 0 ? ReelPrint.ink : ScreenArt.ivory)
            }
            return SlotArt.image(c)
        }
        // a fan of cards at each end: the hand the machine is named for
        let fans: [String: ([Card?], [Card?])] = [
            "jacks": ([Card(11, .spades), Card(11, .hearts)], [Card(11, .clubs), Card(11, .diamonds)]),
            "bonus": ([Card(1, .spades), Card(1, .hearts)], [Card(1, .clubs), Card(1, .diamonds)]),
            "ddbonus": ([Card(1, .spades), Card(1, .hearts)], [Card(1, .diamonds), Card(4, .clubs)]),
            "deuces": ([Card(2, .spades), Card(2, .hearts)], [Card(2, .clubs), Card(2, .diamonds)]),
            "joker": ([nil, Card(13, .spades)], [Card(13, .hearts), nil]),
            "triple": ([Card(12, .spades), Card(12, .hearts), Card(12, .clubs)], [Card(13, .spades), Card(13, .hearts), Card(13, .clubs)])]
        let f = fans[id]!
        for (cards, x) in [(f.0, CGFloat(212)), (f.1, W - 212)] {
            for (i, card) in cards.enumerated() {
                let a = (CGFloat(i) - CGFloat(cards.count - 1) / 2) * 0.24
                c.saveGState(); c.translateBy(x: x, y: H / 2 + 250); c.rotate(by: a)
                let r = CGRect(x: -100, y: -250 - 140, width: 200, height: 280)
                if let card { signCard(c, card, r) } else { VideoPokerModel.joker(c, r) }
                c.restoreGState()
            }
        }
        return SlotArt.image(c)
    }
}
