import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SlotCore
import BlackjackCore

private func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }

/// Everything printed on the mechanical machines: the reel strips and the glass (or paper card) with the
/// pays. Flat spot colours with a dark key line, as these things were screen-printed; shade is a second ink
/// and engraved lines.
@MainActor enum ReelPrint {
    static let ink = col(0.055, 0.045, 0.045), red = col(0.70, 0.035, 0.045), blue = col(0.05, 0.13, 0.42)
    static let gold = col(0.86, 0.60, 0.16), paper = col(0.955, 0.935, 0.875), aged = col(0.86, 0.785, 0.625)

    // MARK: symbols

    /// Draws a symbol by name, centred, about `h` tall and at most `w` wide.
    static func symbol(_ c: CGContext, _ name: String, _ p: CGPoint, _ h: CGFloat, _ w: CGFloat) {
        switch name {
        case "seven", "redSeven": seven(c, p, h, red, paper)
        case "blueSeven": seven(c, p, h, blue, paper)
        case "whiteSeven": seven(c, p, h, col(0.99, 0.985, 0.96), red)
        case "goldSeven": seven(c, p, h, gold, paper)
        case "bar1": bars(c, p, h, w, 1, ink, paper)
        case "bar2": bars(c, p, h, w, 2, ink, paper)
        case "bar3": bars(c, p, h, w, 3, ink, paper)
        case "redBar": bars(c, p, h, w, 1, red, paper)
        case "whiteBar": bars(c, p, h, w, 1, col(0.99, 0.985, 0.96), ink)
        case "goldBar": bars(c, p, h, w, 1, gold, ink)
        case "wild": medal(c, p, h, w)
        case "cherry": cherry(c, p, h)
        case "bell": bell(c, p, h)
        case "plum": fruit(c, p, h, col(0.33, 0.09, 0.30), col(0.13, 0.02, 0.13))
        case "orange": fruit(c, p, h, col(0.86, 0.41, 0.06), col(0.58, 0.19, 0.02))
        case "crown": crown(c, p, h)
        case "horseshoe": horseshoe(c, p, h)
        case "star": star(c, p, h)
        case "heart": suit(c, "♥", p, h, red)
        case "diamond": suit(c, "♦", p, h, red)
        case "spade": suit(c, "♠", p, h, ink)
        default: break
        }
    }

    private static func key(_ c: CGContext, _ path: CGPath, _ fill: CGColor, _ line: CGFloat, _ stroke: CGColor = ink) {
        c.setLineJoin(.round)
        c.addPath(path); c.setStrokeColor(stroke); c.setLineWidth(line * 2); c.strokePath()
        c.addPath(path); c.setFillColor(fill); c.fillPath()
    }

    static func seven(_ c: CGContext, _ p: CGPoint, _ h: CGFloat, _ fill: CGColor, _ inline: CGColor) {
        let f = "Superclarendon-Black"
        SlotArt.text(c, "7", p, size: h * 1.22, font: f, fill: ink, stroke: ink, strokeW: h * 0.060)
        SlotArt.text(c, "7", p, size: h * 1.22, font: f, fill: inline, stroke: inline, strokeW: h * 0.030)
        SlotArt.text(c, "7", p, size: h * 1.22, font: f, fill: fill)
    }

    static func bars(_ c: CGContext, _ p: CGPoint, _ h: CGFloat, _ w: CGFloat, _ n: Int, _ plate: CGColor, _ type: CGColor) {
        let bh = n == 1 ? h * 0.44 : n == 2 ? h * 0.36 : h * 0.30, gap = h * 0.045, bw = min(w * 0.84, h * 1.55)
        let total = CGFloat(n) * bh + CGFloat(n - 1) * gap
        for k in 0..<n {
            let r = CGRect(x: p.x - bw / 2, y: p.y - total / 2 + CGFloat(k) * (bh + gap), width: bw, height: bh)
            key(c, SlotArt.roundRect(r, bh * 0.12), plate, h * 0.018)
            c.addPath(SlotArt.roundRect(r.insetBy(dx: bh * 0.09, dy: bh * 0.09), bh * 0.07)); c.setStrokeColor(type); c.setLineWidth(h * 0.012); c.strokePath()
            SlotArt.text(c, "BAR", CGPoint(x: r.midX, y: r.midY), size: bh * 0.80, font: "Rockwell-Bold", fill: type, tracking: bh * 0.10)
        }
    }

    /// Gilt Edge's own symbol: a gilt lozenge that doubles.
    static func medal(_ c: CGContext, _ p: CGPoint, _ h: CGFloat, _ w: CGFloat) {
        let a = min(w * 0.46, h * 0.86), b = h * 0.54, d = CGMutablePath()
        d.addLines(between: [CGPoint(x: p.x - a, y: p.y), CGPoint(x: p.x, y: p.y - b), CGPoint(x: p.x + a, y: p.y), CGPoint(x: p.x, y: p.y + b)]); d.closeSubpath()
        key(c, d, gold, h * 0.025)
        var t = CGAffineTransform(translationX: p.x, y: p.y).scaledBy(x: 0.86, y: 0.86).translatedBy(x: -p.x, y: -p.y)
        c.addPath(d.copy(using: &t)!); c.setStrokeColor(ink); c.setLineWidth(h * 0.014); c.strokePath()
        SlotArt.text(c, "Gilt", CGPoint(x: p.x, y: p.y - h * 0.12), size: h * 0.25, font: "Rockwell-Bold", fill: ink)
        SlotArt.text(c, "Edge", CGPoint(x: p.x, y: p.y + h * 0.13), size: h * 0.25, font: "Rockwell-Bold", fill: ink)
    }

    /// A round fruit as a lithographer drew it: a darker crescent on the far side, engraved lines following the curve.
    private static func globe(_ c: CGContext, _ q: CGPoint, _ r: CGFloat, _ body: CGColor, _ shade: CGColor, _ line: CGFloat) {
        let disc = CGPath(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r), transform: nil)
        key(c, disc, body, line, shade)
        c.saveGState(); c.addPath(disc); c.clip()
        let crescent = CGMutablePath(); crescent.addRect(CGRect(x: q.x - 2 * r, y: q.y - 2 * r, width: 4 * r, height: 4 * r))
        crescent.addEllipse(in: CGRect(x: q.x - r * 1.28, y: q.y - r * 1.26, width: 2.1 * r, height: 2.1 * r))
        c.addPath(crescent); c.setFillColor(shade); c.fillPath(using: .evenOdd)
        c.setStrokeColor(shade); c.setLineCap(.round)
        for k in 0..<5 {
            c.setLineWidth(r * (0.060 - 0.008 * CGFloat(k)))
            c.addArc(center: CGPoint(x: q.x - r * 0.23, y: q.y - r * 0.21), radius: r * (0.94 - 0.13 * CGFloat(k)), startAngle: -0.35 + 0.16 * CGFloat(k), endAngle: 1.95 - 0.16 * CGFloat(k), clockwise: false)
            c.strokePath()
        }
        c.setStrokeColor(paper); c.setLineWidth(r * 0.075)
        c.addArc(center: q, radius: r * 0.70, startAngle: 3.45, endAngle: 4.25, clockwise: false); c.strokePath()
        c.restoreGState()
    }
    private static let leafDark = col(0.07, 0.21, 0.08), leafGreen = col(0.17, 0.36, 0.13)

    static func cherry(_ c: CGContext, _ p: CGPoint, _ h: CGFloat) {
        let r = h * 0.215, a = CGPoint(x: p.x - h * 0.25, y: p.y + h * 0.22), b = CGPoint(x: p.x + h * 0.23, y: p.y + h * 0.27)
        let top = CGPoint(x: p.x + h * 0.06, y: p.y - h * 0.42)
        for (wd, cl) in [(h * 0.060, leafDark), (h * 0.026, leafGreen)] {
            c.setStrokeColor(cl); c.setLineWidth(wd); c.setLineCap(.round)
            c.move(to: a); c.addQuadCurve(to: top, control: CGPoint(x: a.x + h * 0.02, y: p.y - h * 0.24))
            c.move(to: b); c.addQuadCurve(to: top, control: CGPoint(x: b.x + h * 0.03, y: p.y - h * 0.14)); c.strokePath()
        }
        let leaf = CGMutablePath(); leaf.move(to: top)
        leaf.addQuadCurve(to: CGPoint(x: top.x + h * 0.42, y: top.y + h * 0.06), control: CGPoint(x: top.x + h * 0.18, y: top.y - h * 0.20))
        leaf.addQuadCurve(to: top, control: CGPoint(x: top.x + h * 0.20, y: top.y + h * 0.18))
        key(c, leaf, leafGreen, h * 0.014, leafDark)
        c.setStrokeColor(leafDark); c.setLineWidth(h * 0.012); c.move(to: top); c.addQuadCurve(to: CGPoint(x: top.x + h * 0.36, y: top.y + h * 0.04), control: CGPoint(x: top.x + h * 0.18, y: top.y - h * 0.03)); c.strokePath()
        for q in [a, b] {
            globe(c, q, r, red, col(0.36, 0.01, 0.03), h * 0.014)
        }
    }

    static func bell(_ c: CGContext, _ p: CGPoint, _ s: CGFloat) {
        let b = CGMutablePath()
        c.setFillColor(ink); c.fillEllipse(in: CGRect(x: p.x - s * 0.11, y: p.y + s * 0.26, width: s * 0.22, height: s * 0.20))
        b.move(to: CGPoint(x: p.x, y: p.y - s * 0.44))
        b.addCurve(to: CGPoint(x: p.x + s * 0.28, y: p.y + s * 0.14), control1: CGPoint(x: p.x + s * 0.29, y: p.y - s * 0.42), control2: CGPoint(x: p.x + s * 0.22, y: p.y - s * 0.08))
        b.addQuadCurve(to: CGPoint(x: p.x + s * 0.44, y: p.y + s * 0.32), control: CGPoint(x: p.x + s * 0.35, y: p.y + s * 0.28))
        b.addLine(to: CGPoint(x: p.x - s * 0.44, y: p.y + s * 0.32))
        b.addQuadCurve(to: CGPoint(x: p.x - s * 0.28, y: p.y + s * 0.14), control: CGPoint(x: p.x - s * 0.35, y: p.y + s * 0.28))
        b.addCurve(to: CGPoint(x: p.x, y: p.y - s * 0.44), control1: CGPoint(x: p.x - s * 0.22, y: p.y - s * 0.08), control2: CGPoint(x: p.x - s * 0.29, y: p.y - s * 0.42))
        key(c, b, gold, s * 0.022)
        c.saveGState(); c.addPath(b); c.clip()
        c.setStrokeColor(col(0.52, 0.30, 0.05))
        for k in 0..<5 {
            let x = p.x + s * (0.25 - 0.045 * CGFloat(k))
            c.setLineWidth(s * (0.020 - 0.003 * CGFloat(k))); c.move(to: CGPoint(x: x - s * 0.05, y: p.y - s * (0.30 - 0.05 * CGFloat(k)))); c.addQuadCurve(to: CGPoint(x: x + s * 0.03, y: p.y + s * 0.15), control: CGPoint(x: x - s * 0.01, y: p.y - s * 0.08)); c.strokePath()
        }
        c.setStrokeColor(paper); c.setLineWidth(s * 0.028); c.move(to: CGPoint(x: p.x - s * 0.10, y: p.y - s * 0.34)); c.addQuadCurve(to: CGPoint(x: p.x - s * 0.19, y: p.y + s * 0.04), control: CGPoint(x: p.x - s * 0.18, y: p.y - s * 0.20)); c.strokePath()
        c.setStrokeColor(ink); c.setLineWidth(s * 0.022); c.move(to: CGPoint(x: p.x - s * 0.5, y: p.y + s * 0.17)); c.addLine(to: CGPoint(x: p.x + s * 0.5, y: p.y + s * 0.17)); c.strokePath()
        c.restoreGState()
    }

    static func fruit(_ c: CGContext, _ p: CGPoint, _ h: CGFloat, _ body: CGColor, _ shade: CGColor) {
        let r = h * 0.38, q = CGPoint(x: p.x, y: p.y + h * 0.07)
        globe(c, q, r, body, shade, h * 0.014)
        let t = CGPoint(x: q.x, y: q.y - r * 0.88)
        for s in [CGFloat(-1), 1] {
            let leaf = CGMutablePath(); leaf.move(to: t)
            leaf.addQuadCurve(to: CGPoint(x: t.x + s * h * 0.34, y: t.y - h * 0.07), control: CGPoint(x: t.x + s * h * 0.12, y: t.y - h * 0.20))
            leaf.addQuadCurve(to: t, control: CGPoint(x: t.x + s * h * 0.20, y: t.y + h * 0.08))
            key(c, leaf, leafGreen, h * 0.013, leafDark)
        }
    }

    static func crown(_ c: CGContext, _ p: CGPoint, _ h: CGFloat) {
        let w = h * 1.05, base = p.y + h * 0.34, k = CGMutablePath()
        k.addLines(between: [CGPoint(x: p.x - w * 0.40, y: base), CGPoint(x: p.x - w * 0.48, y: p.y - h * 0.18), CGPoint(x: p.x - w * 0.22, y: p.y + h * 0.05),
                             CGPoint(x: p.x, y: p.y - h * 0.32), CGPoint(x: p.x + w * 0.22, y: p.y + h * 0.05), CGPoint(x: p.x + w * 0.48, y: p.y - h * 0.18), CGPoint(x: p.x + w * 0.40, y: base)])
        k.closeSubpath()
        key(c, k, gold, h * 0.022)
        c.setFillColor(ink); c.fill(CGRect(x: p.x - w * 0.405, y: base - h * 0.17, width: w * 0.81, height: h * 0.022))
        for (dx, y) in [(-0.48, p.y - h * 0.20), (0, p.y - h * 0.35), (0.48, p.y - h * 0.20)] as [(CGFloat, CGFloat)] {
            key(c, CGPath(ellipseIn: CGRect(x: p.x + w * dx - h * 0.055, y: y - h * 0.055, width: h * 0.11, height: h * 0.11), transform: nil), red, h * 0.018)
        }
        for i in -1...1 { c.setFillColor(i == 0 ? red : blue); c.fillEllipse(in: CGRect(x: p.x + CGFloat(i) * w * 0.22 - h * 0.035, y: base - h * 0.11, width: h * 0.07, height: h * 0.07)) }
    }

    static func horseshoe(_ c: CGContext, _ p: CGPoint, _ h: CGFloat) {
        let arc = CGMutablePath()
        arc.move(to: CGPoint(x: p.x - h * 0.22, y: p.y + h * 0.40))
        arc.addCurve(to: CGPoint(x: p.x, y: p.y - h * 0.36), control1: CGPoint(x: p.x - h * 0.44, y: p.y + h * 0.02), control2: CGPoint(x: p.x - h * 0.30, y: p.y - h * 0.36))
        arc.addCurve(to: CGPoint(x: p.x + h * 0.22, y: p.y + h * 0.40), control1: CGPoint(x: p.x + h * 0.30, y: p.y - h * 0.36), control2: CGPoint(x: p.x + h * 0.44, y: p.y + h * 0.02))
        c.setLineCap(.butt)
        c.addPath(arc); c.setStrokeColor(ink); c.setLineWidth(h * 0.215); c.strokePath()
        c.addPath(arc); c.setStrokeColor(col(0.30, 0.33, 0.38)); c.setLineWidth(h * 0.160); c.strokePath()
        c.saveGState(); c.setLineDash(phase: h * 0.05, lengths: [h * 0.05, h * 0.105])
        c.addPath(arc); c.setStrokeColor(aged); c.setLineWidth(h * 0.035); c.strokePath(); c.restoreGState()
    }

    static func star(_ c: CGContext, _ p: CGPoint, _ h: CGFloat) {
        let s = CGMutablePath()
        for k in 0..<10 {
            let r = k % 2 == 0 ? h * 0.46 : h * 0.19, a = CGFloat(k) * .pi / 5 - .pi / 2, q = CGPoint(x: p.x + r * cos(a), y: p.y + h * 0.03 + r * sin(a))
            k == 0 ? s.move(to: q) : s.addLine(to: q)
        }
        s.closeSubpath(); key(c, s, gold, h * 0.022)
    }

    static func suit(_ c: CGContext, _ s: String, _ p: CGPoint, _ h: CGFloat, _ fill: CGColor) {
        SlotArt.text(c, s, p, size: h * 1.05, font: "Helvetica", fill: fill, stroke: ink, strokeW: fill === ink ? 0 : h * 0.014)
    }

    // MARK: strips

    /// The symbols on each reel, and how tall a symbol is printed compared with one stop.
    static func layout(_ id: String) -> (reels: [[String]], scale: CGFloat, ground: CGColor) {
        let g = ReelGame.all.first { $0.id == id }!
        let blanks = id != "vintage" && g.symbols.contains("blank")   // the 1950s strip is full of fruit, one symbol to a stop
        return (g.strips.map { $0.map { g.symbols[$0] } }, blanks ? 1.62 : 0.90, id == "liberty" ? aged : paper)
    }

    /// All the reels side by side, stop 0 at the top; the drum's own proportions, so nothing is stretched.
    static func strip(_ id: String) -> CGImage {
        let m = ReelMachine(id: id, stops: ReelRules.make(id).stops)
        let W = 420, pitch = Int((2 * .pi * m.radius / Float(m.stops) / m.width * Float(W)).rounded())
        let H = pitch * m.stops, c = SlotArt.canvas(W * m.reels, H)
        for r in 0..<m.reels {
            let x0 = CGFloat(r * W), band = CGRect(x: x0, y: 0, width: CGFloat(W), height: CGFloat(H))
            c.saveGState(); c.clip(to: band)
            if id == "drumpoker" {
                c.setFillColor(col(0.10, 0.17, 0.12)); c.fill(band)
                for (k, card) in DrumPoker.drums[r].enumerated() {
                    let h = CGFloat(pitch) * 0.92, w = h * CGFloat(Cards.tileW) / CGFloat(Cards.tileH)
                    let o = CGPoint(x: x0 + (CGFloat(W) - w) / 2, y: (CGFloat(k) + 0.5) * CGFloat(pitch) - h / 2)
                    c.saveGState(); c.translateBy(x: o.x, y: o.y); c.scaleBy(x: w / CGFloat(Cards.tileW), y: h / CGFloat(Cards.tileH))
                    Cards.drawFace(c, card.card, origin: .zero); c.restoreGState()
                }
            } else {
                let l = layout(id)
                c.setFillColor(l.ground); c.fill(band)
                // the two rules printed along the edges of a real strip
                c.setFillColor(id == "vintage" ? red : ink)
                for x in [x0 + 13, x0 + CGFloat(W) - 17] { c.fill(CGRect(x: x, y: 0, width: 4, height: CGFloat(H))) }
                for (k, s) in l.reels[r].enumerated() where s != "blank" {
                    for wrap in [-1, 0, 1] {
                        symbol(c, s, CGPoint(x: x0 + CGFloat(W) / 2, y: (CGFloat(k) + 0.5) * CGFloat(pitch) + CGFloat(wrap * H)), CGFloat(pitch) * l.scale, CGFloat(W) - 50)
                    }
                }
            }
            c.restoreGState()
        }
        return SlotArt.image(c)
    }

    // MARK: the pays

    /// The glass over the reels, or the paper award card on the old machines.
    static func pays(_ id: String) -> CGImage {
        switch id {
        case "drumpoker":
            return card(size: CGSize(width: 1200, height: 438), rows: DrumPoker.paytable.map { ([], $0.name, [$0.perCoin]) }, columns: 2, note: "Pays per coin, one to five coins. Hold any drums, then pull again.")
        case "liberty":
            let g = ReelGame.liberty
            return card(size: CGSize(width: 1000, height: 756), rows: g.paytable.map { ($0.label, $0.name, $0.coins) }, columns: 1, note: "Payment in nickels")
        default: return glass(ReelGame.all.first { $0.id == id }!)
        }
    }

    private static func card(size: CGSize, rows: [(symbols: [String], name: String, pays: [Int])], columns: Int, note: String) -> CGImage {
        let c = SlotArt.canvas(Int(size.width), Int(size.height)), full = CGRect(origin: .zero, size: size)
        c.setFillColor(col(0.89, 0.82, 0.67)); c.fill(full)
        c.setStrokeColor(ink); c.setLineWidth(5); c.stroke(full.insetBy(dx: 22, dy: 22)); c.setLineWidth(1.5); c.stroke(full.insetBy(dx: 33, dy: 33))
        let per = (rows.count + columns - 1) / columns, top: CGFloat = 56, rh = (size.height - 2 * top - 40) / CGFloat(per), cw = (size.width - 100) / CGFloat(columns)
        for (k, r) in rows.enumerated() {
            let x = 50 + CGFloat(k / per) * cw, y = top + (CGFloat(k % per) + 0.5) * rh
            var tx = x + 24
            for s in r.symbols where !s.isEmpty { symbol(c, s, CGPoint(x: tx + rh * 0.42, y: y), rh * 0.78, rh * 0.9); tx += rh * 0.92 }
            if r.symbols.isEmpty { left(c, r.name, CGPoint(x: tx, y: y), rh * 0.52, "Copperplate-Bold", ink) }
            right(c, r.pays.map(\.description).joined(separator: "   "), CGPoint(x: x + cw - 24, y: y), rh * 0.62, "Copperplate-Bold", red)
        }
        SlotArt.text(c, note, CGPoint(x: size.width / 2, y: size.height - 62), size: 26, font: "Copperplate", fill: ink)
        return SlotArt.image(c)
    }

    /// Back-lit glass: a dark ground in the machine's colour, the winning lines in three columns.
    private static func glass(_ g: ReelGame) -> CGImage {
        let size = CGSize(width: 1500, height: 591), c = SlotArt.canvas(1500, 591)
        let ground: CGColor = ["classic": col(0.23, 0.012, 0.018), "vintage": col(0.02, 0.06, 0.17), "doublegold": col(0.030, 0.027, 0.025), "sevens": col(0.018, 0.035, 0.12)][g.id]!
        c.setFillColor(ground); c.fill(CGRect(origin: .zero, size: size))
        let columns = g.paytable.count > 10 ? 3 : 2, per = (g.paytable.count + columns - 1) / columns
        let head: CGFloat = 46, rh = (size.height - 40 - head) / CGFloat(per), cw = (size.width - 60) / CGFloat(columns)
        let sh = min(rh * 0.86, cw * (columns == 3 ? 0.135 : 0.128)), sw = sh * 1.12, light = col(0.97, 0.90, 0.72)
        // one column of figures per coin, close to the symbols they belong to, headed with the number of coins
        let coins = g.paytable[0].coins.count, first = 12 + 3 * (sw + 5) + 26
        func figures(_ col: Int, _ size: CGFloat) -> [CGFloat] {
            (0..<coins).map { i in g.paytable.enumerated().filter { $0.offset / per == col }.map { SlotArt.width($0.element.coins[i].formatted(), size: size, font: "Rockwell-Bold") }.max() ?? 0 }
        }
        let gap: CGFloat = columns == 3 ? 20 : 40, big: CGFloat = columns == 3 ? 33 : 44
        let scales = (0..<columns).map { min(columns == 3 ? 1.3 : 1, (cw - first - 24) / (figures($0, big).reduce(0, +) + gap * CGFloat(coins - 1))) }
        func edge(_ col: Int, _ i: Int) -> CGFloat { let scale = scales[col]; return 30 + CGFloat(col) * cw + first + figures(col, big * scale)[0...i].reduce(0, +) + gap * scale * CGFloat(i) }
        for k in 0..<columns {
            if k > 0 { c.setFillColor(col(1, 1, 1, 0.22)); c.fill(CGRect(x: 30 + CGFloat(k) * cw - 1, y: 26, width: 2, height: size.height - 52)) }
            if coins > 1 {
                left(c, "Coins", CGPoint(x: 30 + CGFloat(k) * cw + 12, y: 20 + head / 2), 27, "Rockwell", light)
                for i in 0..<coins { right(c, "\(i + 1)", CGPoint(x: edge(k, i), y: 20 + head / 2), 27, "Rockwell", light) }
            }
        }
        for (k, r) in g.paytable.enumerated() {
            let x = 30 + CGFloat(k / per) * cw, y = 20 + head + (CGFloat(k % per) + 0.5) * rh
            c.setFillColor(col(1, 1, 1, 0.10)); c.fill(CGRect(x: x + 10, y: y + rh / 2 - 1, width: cw - 20, height: 1.5))
            // little windows, as the reels show them
            for (j, s) in r.label.enumerated() {
                let box = CGRect(x: x + 12 + CGFloat(j) * (sw + 5), y: y - sh / 2, width: sw, height: sh)
                c.addPath(SlotArt.roundRect(box, 5)); c.setFillColor(s.isEmpty ? col(1, 1, 1, 0.06) : paper); c.fillPath()
                if s.hasPrefix("any:") {
                    let kind = String(s.dropFirst(4))
                    SlotArt.text(c, "Any", CGPoint(x: box.midX, y: box.midY - sh * 0.18), size: sh * 0.30, font: "Rockwell-Bold", fill: ink)
                    SlotArt.text(c, kind, CGPoint(x: box.midX, y: box.midY + sh * 0.18), size: sh * 0.30, font: "Rockwell-Bold", fill: kind == "red" ? red : kind == "gold" ? col(0.62, 0.40, 0.06) : ink)
                } else { symbol(c, s, CGPoint(x: box.midX, y: box.midY), sh * 0.80, sw) }
            }
            for (i, n) in r.coins.enumerated() { right(c, n.formatted(), CGPoint(x: edge(k / per, i), y: y), big * scales[k / per], "Rockwell-Bold", light) }
        }
        return SlotArt.image(c)
    }

    static func left(_ c: CGContext, _ s: String, _ p: CGPoint, _ size: CGFloat, _ font: String, _ fill: CGColor) {
        SlotArt.text(c, s, CGPoint(x: p.x + SlotArt.width(s, size: size, font: font) / 2, y: p.y), size: size, font: font, fill: fill)
    }
    static func right(_ c: CGContext, _ s: String, _ p: CGPoint, _ size: CGFloat, _ font: String, _ fill: CGColor) {
        SlotArt.text(c, s, CGPoint(x: p.x - SlotArt.width(s, size: size, font: font) / 2, y: p.y), size: size, font: font, fill: fill)
    }
}

extension DrumCard {
    var card: Card { Card(rank, Card.Suit.allCases[suit]) }
}

extension SlotArt {
    static func width(_ s: String, size: CGFloat, font: String) -> CGFloat {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f])), .useGlyphPathBounds).width
    }
}
