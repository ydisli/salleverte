// Generates the felt prints for the two other half-moon card tables (transparent background):
//   build_assets/bacc_felt.png   punto banco: Tie / Banker / Player bands, pair spots, the card boxes
//   build_assets/tcp_felt.png    Three Card Poker: Pair Plus / Ante / Play spots, pay tables
// Same frame as tools/gen_bj_felt.swift: x -1...1, z -0.40...0.60 at 2000 px per metre, row 0 = dealer
// edge, arcs round the dealer edge's middle. Spots must match BaccaratModel.spot / ThreeCardModel.spot.
// Usage: swift tools/gen_card_felts.swift <build_assets dir>
import AppKit
import CoreGraphics
import CoreText

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build_assets"
let PPM: CGFloat = 2000
let W = 4000, H = 2000
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ink = CGColor(red: 0.93, green: 0.86, blue: 0.68, alpha: 0.92)
let gold = CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.95)
let C = CGPoint(x: CGFloat(W) / 2, y: 0)
let tcpSeats: [CGFloat] = [-30, 0, 30].map { $0 * .pi / 180 }
let seats: [CGFloat] = [-56, -28, 0, 28, 56].map { $0 * .pi / 180 }

func px(_ m: CGFloat) -> CGFloat { m * PPM }
func onArc(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: C.x + sin(a) * px(r), y: C.y + cos(a) * px(r)) }
func local(_ x: CGFloat, _ z: CGFloat) -> CGPoint { CGPoint(x: C.x + px(x), y: px(z + 0.40)) }

func newCanvas() -> CGContext {
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1)
    return c
}

func arcText(_ ctx: CGContext, _ s: String, radius r: CGFloat, at center: CGFloat = 0, size: CGFloat, font: String = "Didot", tracking: CGFloat = 0, color: CGColor = ink) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    var adv: [CGFloat] = [], lines: [CTLine] = []
    for ch in s {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(ch), attributes: [.font: f, .foregroundColor: color]))
        lines.append(l); adv.append(CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) + tracking)
    }
    let total = adv.reduce(0, +) - tracking
    var a = center - total / 2 / px(r)
    for (i, l) in lines.enumerated() {
        let mid = a + adv[i] / 2 / px(r)
        let p = onArc(r, mid)
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: -mid); ctx.scaleBy(x: 1, y: -1)
        let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        ctx.textPosition = CGPoint(x: -CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) / 2, y: -b.midY)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
        a += adv[i] / px(r)
    }
}

/// Straight text centred at p, readable from the players' side.
func flatText(_ ctx: CGContext, _ s: String, _ p: CGPoint, size: CGFloat, font: String = "Didot", color: CGColor = ink, tracking: CGFloat = 0, rotate: CGFloat = 0) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color, .kern: tracking]))
    let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: -rotate); ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
    CTLineDraw(l, ctx)
    ctx.restoreGState()
}

func arcStroke(_ ctx: CGContext, radius r: CGFloat, from a0: CGFloat, to a1: CGFloat, width: CGFloat, color: CGColor = gold) {
    ctx.setStrokeColor(color); ctx.setLineWidth(width)
    ctx.addArc(center: C, radius: px(r), startAngle: .pi / 2 - a1, endAngle: .pi / 2 - a0, clockwise: false)
    ctx.strokePath()
}

/// A rounded box on an arc (a betting spot), rotated to face the dealer.
func arcSpot(_ ctx: CGContext, r: CGFloat, a: CGFloat, w: CGFloat, h: CGFloat, corner: CGFloat, label: String?, size: CGFloat = 40, lw: CGFloat = 6) {
    let p = onArc(r, a)
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: -a)
    let rect = CGRect(x: -px(w) / 2, y: -px(h) / 2, width: px(w), height: px(h))
    ctx.setStrokeColor(gold); ctx.setLineWidth(lw)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: px(corner), cornerHeight: px(corner), transform: nil)); ctx.strokePath()
    ctx.restoreGState()
    if let l = label { flatText(ctx, l, p, size: size, font: "Didot-Bold", color: ink, tracking: 3, rotate: a) }
}

func circleSpot(_ ctx: CGContext, r: CGFloat, a: CGFloat, radius: CGFloat, label: String?, size: CGFloat = 36) {
    let p = onArc(r, a)
    ctx.setStrokeColor(gold); ctx.setLineWidth(7)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(radius), y: p.y - px(radius), width: px(2 * radius), height: px(2 * radius)))
    ctx.setLineWidth(2.5)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(radius * 0.84), y: p.y - px(radius * 0.84), width: px(2 * radius * 0.84), height: px(2 * radius * 0.84)))
    if let l = label { flatText(ctx, l, p, size: size, font: "Didot-Bold", tracking: 2, rotate: a) }
}

func diamondSpot(_ ctx: CGContext, r: CGFloat, a: CGFloat, size s: CGFloat, label: String) {
    let p = onArc(r, a)
    ctx.saveGState(); ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: -a)
    let d = CGMutablePath()
    d.move(to: CGPoint(x: 0, y: -px(s))); d.addLine(to: CGPoint(x: px(s) * 1.25, y: 0)); d.addLine(to: CGPoint(x: 0, y: px(s))); d.addLine(to: CGPoint(x: -px(s) * 1.25, y: 0)); d.closeSubpath()
    ctx.setStrokeColor(gold); ctx.setLineWidth(7); ctx.addPath(d); ctx.strokePath()
    ctx.restoreGState()
    flatText(ctx, label, p, size: 23, font: "Didot-Bold", tracking: 1, rotate: a)
}

func save(_ ctx: CGContext, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
    print("wrote \(dir)/\(name)")
}

// ---------------------------------------------------------------- punto banco
do {
    let ctx = newCanvas()
    // the dealer's card boxes
    for (x, label) in [(CGFloat(-0.15), "PLAYER"), (0.15, "BANKER")] {
        let r = CGRect(x: local(x - 0.115, -0.375).x, y: local(0, -0.375).y, width: px(0.23), height: px(0.255))
        ctx.setStrokeColor(gold); ctx.setLineWidth(5)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 24, cornerHeight: 24, transform: nil)); ctx.strokePath()
        flatText(ctx, label, local(x, -0.345), size: 34, font: "Didot-Bold", color: gold, tracking: 8)
    }
    // bands: tie (0.40-0.48), banker (0.50-0.62), player (0.62-0.74)
    for r in [0.39, 0.495, 0.625, 0.745] as [CGFloat] { arcStroke(ctx, radius: r, from: -1.12, to: 1.12, width: 5) }
    for a in seats {
        circleSpot(ctx, r: 0.44, a: a, radius: 0.040, label: "TIE", size: 30)
        arcSpot(ctx, r: 0.56, a: a, w: 0.15, h: 0.095, corner: 0.03, label: "BANKER", size: 30)
        arcSpot(ctx, r: 0.685, a: a, w: 0.15, h: 0.095, corner: 0.03, label: "PLAYER", size: 30)
        circleSpot(ctx, r: 0.80, a: a - 0.095, radius: 0.034, label: "P", size: 34)
        circleSpot(ctx, r: 0.80, a: a + 0.095, radius: 0.034, label: "B", size: 34)
    }
    // band captions between the seats
    for a in [-0.73, -0.24, 0.24, 0.73] as [CGFloat] {
        arcText(ctx, "TIE 8 TO 1", radius: 0.443, at: a, size: 26, tracking: 3)
        arcText(ctx, "BANKER 0.95 TO 1", radius: 0.56, at: a, size: 26, tracking: 3)
        arcText(ctx, "PLAYER 1 TO 1", radius: 0.685, at: a, size: 26, tracking: 3)
    }
    arcText(ctx, "PAIRS PAY 11 TO 1", radius: 0.865, size: 32, tracking: 6, color: gold)
    arcStroke(ctx, radius: 0.93, from: -1.35, to: 1.35, width: 6)
    save(ctx, "bacc_felt.png")
}

// ---------------------------------------------------------------- three card poker
do {
    let ctx = newCanvas()
    arcText(ctx, "DEALER PLAYS WITH QUEEN HIGH OR BETTER", radius: 0.305, size: 46, font: "Didot-Bold", tracking: 6)
    arcText(ctx, "ANTE BONUS   STRAIGHT 1 TO 1  ·  THREE OF A KIND 4 TO 1  ·  STRAIGHT FLUSH 5 TO 1", radius: 0.375, size: 30, tracking: 3, color: gold)
    for a in tcpSeats {
        diamondSpot(ctx, r: 0.46, a: a, size: 0.045, label: "PAIR PLUS")
        circleSpot(ctx, r: 0.60, a: a, radius: 0.048, label: "ANTE", size: 30)
        arcSpot(ctx, r: 0.74, a: a, w: 0.12, h: 0.085, corner: 0.012, label: "PLAY", size: 30)
    }
    // pair plus pay tables either side of the dealer
    for side in [-1.0, 1.0] as [CGFloat] {
        let x0 = side * 0.66
        flatText(ctx, "PAIR PLUS", local(x0, -0.08), size: 44, font: "Didot-Bold", color: gold, tracking: 8)
        let rows = [("STRAIGHT FLUSH", "40 TO 1"), ("THREE OF A KIND", "30 TO 1"), ("STRAIGHT", "6 TO 1"), ("FLUSH", "4 TO 1"), ("PAIR", "1 TO 1")]
        for (k, row) in rows.enumerated() {
            let z = -0.03 + CGFloat(k) * 0.034
            flatText(ctx, row.0, CGPoint(x: local(x0 - 0.08, z).x, y: local(0, z).y), size: 28, tracking: 2)
            flatText(ctx, row.1, CGPoint(x: local(x0 + 0.13, z).x, y: local(0, z).y), size: 28, font: "Didot-Bold", tracking: 2)
        }
    }
    arcStroke(ctx, radius: 0.93, from: -1.35, to: 1.35, width: 6)
    save(ctx, "tcp_felt.png")
}

// ---------------------------------------------------------------- rectangular tables: shared helpers
// Same frame (x -1...1, z -0.40...0.60). Cells must match SicBoLayout / BigSixLayout in the app.
func cellRect(_ x0: CGFloat, _ x1: CGFloat, _ z0: CGFloat, _ z1: CGFloat) -> CGRect {
    let a = local(x0, z0), b = local(x1, z1)
    return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
}
func strokeCell(_ ctx: CGContext, _ r: CGRect, width: CGFloat = 5) {
    ctx.setStrokeColor(gold); ctx.setLineWidth(width); ctx.stroke(r.insetBy(dx: width / 2, dy: width / 2))
}
func die(_ ctx: CGContext, _ c: CGPoint, _ s: CGFloat, _ v: Int) {
    let r = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
    ctx.setFillColor(CGColor(red: 0.93, green: 0.90, blue: 0.82, alpha: 0.95)); ctx.fillPath()
    let red = v == 1 || v == 4
    ctx.setFillColor(red ? CGColor(red: 0.70, green: 0.06, blue: 0.05, alpha: 1) : CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1))
    let q = s * 0.26, pr = s * (v == 1 ? 0.13 : 0.085)
    let spots: [Int: [(CGFloat, CGFloat)]] = [1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
                                             5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], 6: [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)]]
    for (x, y) in spots[v]! { ctx.fillEllipse(in: CGRect(x: c.x + x * q - pr, y: c.y + y * q - pr, width: 2 * pr, height: 2 * pr)) }
}

// ---------------------------------------------------------------- sic bo
do {
    let ctx = newCanvas()
    let rows: [CGFloat] = [-0.02, 0.10, 0.20, 0.31, 0.42]
    func mid(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
    // row 1: small, doubles, triples, any triple, triples, doubles, big
    let small = cellRect(-0.95, -0.60, rows[0], rows[1]), big = cellRect(0.60, 0.95, rows[0], rows[1])
    for (r, name, range) in [(small, "SMALL", "4 TO 10"), (big, "BIG", "11 TO 17")] {
        strokeCell(ctx, r)
        flatText(ctx, name, CGPoint(x: r.midX, y: r.midY - 50), size: 76, font: "Didot-Bold", tracking: 10)
        flatText(ctx, "\(range)  ·  1 TO 1", CGPoint(x: r.midX, y: r.midY + 22), size: 30, font: "Didot", tracking: 3)
        flatText(ctx, "LOSES IF ANY TRIPLE", CGPoint(x: r.midX, y: r.midY + 66), size: 22, color: gold, tracking: 3)
    }
    for k in 0..<6 {
        let x0: CGFloat = k < 3 ? -0.60 + CGFloat(k) * 0.09 : 0.33 + CGFloat(k - 3) * 0.09
        let r = cellRect(x0, x0 + 0.09, rows[0], rows[1]); strokeCell(ctx, r, width: 4)
        die(ctx, CGPoint(x: r.midX, y: r.minY + 52), 56, k + 1); die(ctx, CGPoint(x: r.midX, y: r.minY + 118), 56, k + 1)
        flatText(ctx, "10:1", CGPoint(x: r.midX, y: r.maxY - 22), size: 22, font: "Didot-Bold", color: gold)
    }
    for k in 0..<6 {
        let x0: CGFloat = k < 3 ? -0.33 + CGFloat(k) * 0.075 : 0.105 + CGFloat(k - 3) * 0.075
        let r = cellRect(x0, x0 + 0.075, rows[0], rows[1]); strokeCell(ctx, r, width: 4)
        for j in 0..<3 { die(ctx, CGPoint(x: r.midX, y: r.minY + 38 + CGFloat(j) * 50), 42, k + 1) }
        flatText(ctx, "180:1", CGPoint(x: r.midX, y: r.maxY - 18), size: 18, font: "Didot-Bold", color: gold)
    }
    let any = cellRect(-0.105, 0.105, rows[0], rows[1]); strokeCell(ctx, any)
    flatText(ctx, "ANY TRIPLE", CGPoint(x: any.midX, y: any.minY + 40), size: 34, font: "Didot-Bold", tracking: 4)
    for v in 1...6 { die(ctx, CGPoint(x: any.minX + 40 + CGFloat((v - 1) % 3) * 70 + 35, y: any.minY + 95 + CGFloat((v - 1) / 3) * 62), 50, v) }
    flatText(ctx, "30 TO 1", CGPoint(x: any.midX, y: any.maxY - 22), size: 24, font: "Didot-Bold", color: gold)
    // row 2: totals
    let pays = [4: 60, 5: 30, 6: 17, 7: 12, 8: 8, 9: 6, 10: 6, 11: 6, 12: 6, 13: 8, 14: 12, 15: 17, 16: 30, 17: 60]
    let tw: CGFloat = 1.90 / 14
    for t in 4...17 {
        let x0 = -0.95 + CGFloat(t - 4) * tw
        let r = cellRect(x0, x0 + tw, rows[1], rows[2]); strokeCell(ctx, r, width: 4)
        flatText(ctx, "\(t)", CGPoint(x: r.midX, y: r.midY - 18), size: 84, font: "Didot-Bold")
        flatText(ctx, "\(pays[t]!) TO 1", CGPoint(x: r.midX, y: r.maxY - 26), size: 22, font: "Didot", color: gold, tracking: 1)
    }
    // row 3: combinations
    let cw: CGFloat = 1.90 / 15
    var k: CGFloat = 0
    for p in 1...5 { for q in (p + 1)...6 {
        let x0 = -0.95 + k * cw
        let r = cellRect(x0, x0 + cw, rows[2], rows[3]); strokeCell(ctx, r, width: 4)
        die(ctx, CGPoint(x: r.midX, y: r.minY + 52), 62, p); die(ctx, CGPoint(x: r.midX, y: r.minY + 124), 62, q)
        flatText(ctx, "5:1", CGPoint(x: r.midX, y: r.maxY - 22), size: 22, font: "Didot-Bold", color: gold)
        k += 1
    } }
    // row 4: odd, singles, even
    for (x0, x1, name) in [(-0.95 as CGFloat, -0.71 as CGFloat, "ODD"), (0.71, 0.95, "EVEN")] {
        let r = cellRect(x0, x1, rows[3], rows[4]); strokeCell(ctx, r)
        flatText(ctx, name, CGPoint(x: r.midX, y: r.midY - 14), size: 64, font: "Didot-Bold", tracking: 8)
        flatText(ctx, "1 TO 1  ·  LOSES IF ANY TRIPLE", CGPoint(x: r.midX, y: r.midY + 50), size: 18, color: gold, tracking: 1)
    }
    let sw: CGFloat = 1.42 / 6
    for n in 1...6 {
        let x0 = -0.71 + CGFloat(n - 1) * sw
        let r = cellRect(x0, x0 + sw, rows[3], rows[4]); strokeCell(ctx, r, width: 4)
        die(ctx, CGPoint(x: r.midX, y: r.midY - 10), 120, n)
        flatText(ctx, "ONE 1:1  ·  TWO 2:1  ·  THREE 3:1", CGPoint(x: r.midX, y: r.maxY - 22), size: 18, color: gold, tracking: 1)
    }
    flatText(ctx, "SALLE VERTE  ·  SIC BO  ·  THREE DICE", local(0, 0.49), size: 40, font: "Didot", color: gold, tracking: 14)
    save(ctx, "sicbo_felt.png")
}

// ---------------------------------------------------------------- big six
do {
    let ctx = newCanvas()
    let names = ["1", "2", "5", "10", "20", "JOKER", "★"]
    let pays = ["1 TO 1", "2 TO 1", "5 TO 1", "10 TO 1", "20 TO 1", "45 TO 1", "45 TO 1"]
    // the same inks as the wheel's face (BigSixScene.swift)
    let paper = [(0.86, 0.80, 0.66), (0.10, 0.19, 0.31), (0.72, 0.48, 0.12), (0.25, 0.29, 0.13), (0.40, 0.045, 0.05), (0.05, 0.05, 0.055), (0.045, 0.20, 0.115)]
        .map { CGColor(red: $0.0, green: $0.1, blue: $0.2, alpha: 0.95) }
    for k in 0..<7 {
        let x0 = -0.84 + CGFloat(k) * 0.24
        let r = cellRect(x0, x0 + 0.24, -0.20, 0.12)
        strokeCell(ctx, r, width: 6)
        let card = r.insetBy(dx: 70, dy: 60).offsetBy(dx: 0, dy: -40)
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 20, cornerHeight: 20, transform: nil)); ctx.setFillColor(paper[k]); ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 20, cornerHeight: 20, transform: nil)); ctx.setStrokeColor(gold); ctx.setLineWidth(4); ctx.strokePath()
        let dark = k != 0 && k != 2
        flatText(ctx, names[k], CGPoint(x: card.midX, y: card.midY), size: names[k].count > 2 ? 60 : 130, font: "Didot-Bold",
                 color: dark ? CGColor(red: 0.90, green: 0.85, blue: 0.72, alpha: 1) : CGColor(red: 0.10, green: 0.06, blue: 0.04, alpha: 1))
        flatText(ctx, pays[k], CGPoint(x: r.midX, y: r.maxY - 46), size: 34, font: "Didot-Bold", tracking: 3)
    }
    flatText(ctx, "SALLE VERTE  ·  BIG SIX WHEEL", local(0, -0.29), size: 46, font: "Didot", color: gold, tracking: 16)
    flatText(ctx, "BETS ARE PAID ON THE SYMBOL UNDER THE LEATHER  ·  TABLE LIMIT 5,000", local(0, 0.22), size: 26, color: gold, tracking: 5)
    save(ctx, "bigsix_felt.png")
}

// ---------------------------------------------------------------- the house poker tables and Dragon Tiger
// Straight layouts round the centre seat. Spots must match HouseCardModel.layout in the app.
func ringAt(_ ctx: CGContext, _ x: CGFloat, _ z: CGFloat, _ radius: CGFloat, _ label: String?, size: CGFloat = 30, sub: String? = nil) {
    let p = local(x, z)
    ctx.setStrokeColor(gold); ctx.setLineWidth(7)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(radius), y: p.y - px(radius), width: px(2 * radius), height: px(2 * radius)))
    ctx.setLineWidth(2.5)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(radius * 0.84), y: p.y - px(radius * 0.84), width: px(2 * radius * 0.84), height: px(2 * radius * 0.84)))
    if let l = label { flatText(ctx, l, sub == nil ? p : CGPoint(x: p.x, y: p.y - size * 0.45), size: size, font: "Didot-Bold", tracking: 2) }
    if let s = sub { flatText(ctx, s, CGPoint(x: p.x, y: p.y + size * 0.6), size: size * 0.62, color: gold, tracking: 2) }
}
func boxAt(_ ctx: CGContext, _ x: CGFloat, _ z: CGFloat, _ w: CGFloat, _ h: CGFloat, corner: CGFloat = 0.02, fill: CGColor? = nil, lw: CGFloat = 6) {
    let r = cellRect(x - w / 2, x + w / 2, z - h / 2, z + h / 2)
    let path = CGPath(roundedRect: r, cornerWidth: px(corner), cornerHeight: px(corner), transform: nil)
    if let f = fill { ctx.setFillColor(f); ctx.addPath(path); ctx.fillPath() }
    ctx.setStrokeColor(gold); ctx.setLineWidth(lw); ctx.addPath(path); ctx.strokePath()
}
/// A faint outline where a card lands.
func cardMark(_ ctx: CGContext, _ x: CGFloat, _ z: CGFloat) {
    let r = cellRect(x - 0.036, x + 0.036, z - 0.049, z + 0.049)
    ctx.setStrokeColor(CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.45)); ctx.setLineWidth(3)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)); ctx.strokePath()
}
func payTable(_ ctx: CGContext, x0: CGFloat, z0: CGFloat, title: String, rows: [(String, String)], step: CGFloat = 0.031, size: CGFloat = 26) {
    flatText(ctx, title, local(x0, z0), size: 40, font: "Didot-Bold", color: gold, tracking: 7)
    for (k, row) in rows.enumerated() {
        let z = z0 + 0.05 + CGFloat(k) * step
        flatText(ctx, row.0, CGPoint(x: local(x0 - 0.085, z).x, y: local(0, z).y), size: size, tracking: 2)
        flatText(ctx, row.1, CGPoint(x: local(x0 + 0.13, z).x, y: local(0, z).y), size: size, font: "Didot-Bold", tracking: 2)
    }
}
func lines(_ ctx: CGContext, x: CGFloat, z0: CGFloat, _ ls: [String], size: CGFloat = 28, step: CGFloat = 0.03, color: CGColor = ink) {
    for (k, l) in ls.enumerated() { flatText(ctx, l, local(x, z0 + CGFloat(k) * step), size: size, color: color, tracking: 3) }
}

// Ultimate Texas Hold'em
do {
    let ctx = newCanvas()
    for k in 0..<2 { cardMark(ctx, (CGFloat(k) - 0.5) * 0.072, -0.215); cardMark(ctx, (CGFloat(k) - 0.5) * 0.072, 0.40) }
    for k in 0..<5 { cardMark(ctx, (CGFloat(k) - 2) * 0.072, -0.085) }
    ringAt(ctx, 0, 0.02, 0.042, "TRIPS", size: 26)
    ringAt(ctx, -0.065, 0.13, 0.045, "ANTE", size: 26)
    ringAt(ctx, 0.065, 0.13, 0.045, "BLIND", size: 26)
    flatText(ctx, "=", local(0, 0.13), size: 44, font: "Didot-Bold", color: gold)
    boxAt(ctx, 0, 0.255, 0.12, 0.085, corner: 0.012)
    flatText(ctx, "PLAY", local(0, 0.255), size: 30, font: "Didot-Bold", tracking: 3)
    payTable(ctx, x0: -0.6, z0: -0.13, title: "BLIND PAYS", rows: [("ROYAL FLUSH", "500 TO 1"), ("STRAIGHT FLUSH", "50 TO 1"), ("FOUR OF A KIND", "10 TO 1"),
                                                                ("FULL HOUSE", "3 TO 1"), ("FLUSH", "3 TO 2"), ("STRAIGHT", "1 TO 1"), ("ALL OTHERS", "PUSH")])
    payTable(ctx, x0: 0.6, z0: -0.13, title: "TRIPS PAYS", rows: [("ROYAL FLUSH", "50 TO 1"), ("STRAIGHT FLUSH", "40 TO 1"), ("FOUR OF A KIND", "30 TO 1"),
                                                               ("FULL HOUSE", "8 TO 1"), ("FLUSH", "6 TO 1"), ("STRAIGHT", "5 TO 1"), ("THREE OF A KIND", "3 TO 1")])
    arcText(ctx, "DEALER OPENS WITH A PAIR OR BETTER  ·  PLAY PAYS 1 TO 1", radius: 0.905, size: 32, tracking: 5, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "uth_felt.png")
}

// Caribbean Stud
do {
    let ctx = newCanvas()
    for k in 0..<5 { cardMark(ctx, (CGFloat(k) - 2) * 0.072, -0.21); cardMark(ctx, (CGFloat(k) - 2) * 0.072, 0.42) }
    ringAt(ctx, 0, 0.12, 0.05, "ANTE", size: 30)
    boxAt(ctx, 0, 0.26, 0.13, 0.09, corner: 0.012)
    flatText(ctx, "BET", local(0, 0.26), size: 32, font: "Didot-Bold", tracking: 4)
    payTable(ctx, x0: 0.58, z0: -0.15, title: "BET PAYS", rows: [("ROYAL FLUSH", "100 TO 1"), ("STRAIGHT FLUSH", "50 TO 1"), ("FOUR OF A KIND", "20 TO 1"),
                                                              ("FULL HOUSE", "7 TO 1"), ("FLUSH", "5 TO 1"), ("STRAIGHT", "4 TO 1"),
                                                              ("THREE OF A KIND", "3 TO 1"), ("TWO PAIR", "2 TO 1"), ("ONE PAIR", "1 TO 1")], step: 0.029)
    lines(ctx, x: -0.58, z0: -0.13, ["DEALER QUALIFIES", "WITH ACE · KING", "OR BETTER"], size: 34, step: 0.04)
    lines(ctx, x: -0.58, z0: 0.03, ["DEALER DOESN'T QUALIFY:", "ANTE PAYS 1 TO 1, BET PUSHES"], size: 24, step: 0.03, color: gold)
    arcText(ctx, "FIVE CARD STUD", radius: 0.905, size: 40, font: "Didot-Bold", tracking: 12, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "csp_felt.png")
}

// Let It Ride
do {
    let ctx = newCanvas()
    for k in 0..<3 { cardMark(ctx, (CGFloat(k) - 1) * 0.072, 0.40) }
    for k in 0..<2 { cardMark(ctx, (CGFloat(k) - 0.5) * 0.08, -0.12) }
    ringAt(ctx, -0.115, 0.2, 0.045, "1", size: 50)
    ringAt(ctx, 0, 0.2, 0.045, "2", size: 50)
    ringAt(ctx, 0.115, 0.2, 0.045, "$", size: 50)
    payTable(ctx, x0: -0.58, z0: -0.15, title: "THREE BETS PAY", rows: [("ROYAL FLUSH", "1000 TO 1"), ("STRAIGHT FLUSH", "200 TO 1"), ("FOUR OF A KIND", "50 TO 1"),
                                                                       ("FULL HOUSE", "11 TO 1"), ("FLUSH", "8 TO 1"), ("STRAIGHT", "5 TO 1"),
                                                                       ("THREE OF A KIND", "3 TO 1"), ("TWO PAIR", "2 TO 1"), ("TENS OR BETTER", "1 TO 1")], step: 0.029)
    lines(ctx, x: 0.58, z0: -0.12, ["BET 1 MAY COME BACK", "AFTER YOUR THREE CARDS"], size: 26, step: 0.032)
    lines(ctx, x: 0.58, z0: -0.03, ["BET 2 MAY COME BACK", "AFTER THE FIRST CARD TURNS"], size: 26, step: 0.032)
    lines(ctx, x: 0.58, z0: 0.06, ["THE $ BET ALWAYS RIDES"], size: 26, color: gold)
    arcText(ctx, "THREE BETS  ·  TENS OR BETTER", radius: 0.905, size: 40, font: "Didot-Bold", tracking: 12, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "lir_felt.png")
}

// Dragon Tiger
do {
    let ctx = newCanvas()
    let red = CGColor(red: 0.36, green: 0.03, blue: 0.03, alpha: 0.26)
    let amber = CGColor(red: 0.40, green: 0.25, blue: 0.03, alpha: 0.22)
    for (x, name) in [(CGFloat(-0.13), "DRAGON"), (0.13, "TIGER")] {
        boxAt(ctx, x, -0.19, 0.2, 0.17, corner: 0.02, lw: 5)
        cardMark(ctx, x, -0.17)
        flatText(ctx, name, local(x, -0.255), size: 30, font: "Didot-Bold", color: gold, tracking: 8)
    }
    boxAt(ctx, -0.25, 0.14, 0.24, 0.17, corner: 0.03, fill: red)
    flatText(ctx, "DRAGON", local(-0.25, 0.125), size: 56, font: "Didot-Bold", tracking: 8)
    flatText(ctx, "1 TO 1", local(-0.25, 0.185), size: 26, color: gold, tracking: 3)
    boxAt(ctx, 0.25, 0.14, 0.24, 0.17, corner: 0.03, fill: amber)
    flatText(ctx, "TIGER", local(0.25, 0.125), size: 56, font: "Didot-Bold", tracking: 8)
    flatText(ctx, "1 TO 1", local(0.25, 0.185), size: 26, color: gold, tracking: 3)
    ringAt(ctx, 0, 0.075, 0.05, "TIE", size: 32, sub: "8 TO 1")
    ringAt(ctx, 0, 0.22, 0.045, "SUITED", size: 22, sub: "50 TO 1")
    lines(ctx, x: -0.62, z0: -0.1, ["HIGH CARD WINS", "ACE LOW · KING HIGH"], size: 30, step: 0.038)
    lines(ctx, x: 0.62, z0: -0.1, ["ON A TIE, DRAGON", "AND TIGER LOSE HALF"], size: 30, step: 0.038)
    arcText(ctx, "DRAGON  ·  TIGER", radius: 0.905, size: 44, font: "Didot-Bold", tracking: 16, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "dt_felt.png")
}

// ---------------------------------------------------------------- the Texas Hold'em oval
// Frame: x -1.2...1.2 across, z -0.7...0.7 (row 0 = the far side), 4000 px wide. The print covers the
// felt plane in tools/blender_scene.py `poker_table`; board marks must match HoldemModel.boardSpot.
do {
    let a: CGFloat = 1.2, b: CGFloat = 0.7
    let w = 4000, h = Int(4000 * b / a)
    let s = CGFloat(w) / (2 * a)
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
    func P(_ x: CGFloat, _ z: CGFloat) -> CGPoint { CGPoint(x: (x + a) * s, y: (z + b) * s) }
    func ellipse(_ k: CGFloat, width lw: CGFloat, color: CGColor = gold, dash: [CGFloat]? = nil) {
        ctx.setStrokeColor(color); ctx.setLineWidth(lw)
        if let d = dash { ctx.setLineDash(phase: 0, lengths: d) } else { ctx.setLineDash(phase: 0, lengths: []) }
        ctx.strokeEllipse(in: CGRect(x: P(-a * k, -b * k).x, y: P(-a * k, -b * k).y, width: 2 * a * k * s, height: 2 * b * k * s))
    }
    func text(_ str: String, _ p: CGPoint, size: CGFloat, font: String = "Didot-Bold", color: CGColor = gold, tracking: CGFloat = 0) {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: str, attributes: [.font: f, .foregroundColor: color, .kern: tracking]))
        let bb = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        ctx.saveGState(); ctx.translateBy(x: p.x, y: p.y); ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = CGPoint(x: -bb.midX, y: -bb.midY); CTLineDraw(l, ctx); ctx.restoreGState()
    }
    ellipse(0.965, width: 7)
    ellipse(0.952, width: 2.5)
    ellipse(0.56, width: 4, color: CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.55), dash: [26, 18])
    for k in 0..<5 {
        let c = P((CGFloat(k) - 2) * 0.075, -0.02)
        let r = CGRect(x: c.x - 0.036 * s, y: c.y - 0.049 * s, width: 0.072 * s, height: 0.098 * s)
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setStrokeColor(CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.4)); ctx.setLineWidth(3)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)); ctx.strokePath()
    }
    text("SALLE VERTE", P(0, -0.165), size: 92, tracking: 26)
    text("NO LIMIT  ·  TEXAS HOLD'EM", P(0, -0.115), size: 34, font: "Didot", color: ink, tracking: 12)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/holdem_felt.png"))
    print("wrote \(dir)/holdem_felt.png")
}

// Casino War
do {
    let ctx = newCanvas()
    for (x, name) in [(CGFloat(0), "DEALER"), (0.09, "WAR")] {
        cardMark(ctx, x, -0.2)
        flatText(ctx, name, local(x, -0.135), size: 22, color: gold, tracking: 5)
    }
    for (x, name) in [(CGFloat(0), "PLAYER"), (0.09, "WAR")] {
        cardMark(ctx, x, -0.02)
        flatText(ctx, name, local(x, 0.045), size: 22, color: gold, tracking: 5)
    }
    ringAt(ctx, 0, 0.11, 0.038, "TIE", size: 28, sub: "10 TO 1")
    ringAt(ctx, -0.07, 0.22, 0.048, "BET", size: 34)
    ringAt(ctx, 0.07, 0.22, 0.048, "WAR", size: 34)
    lines(ctx, x: -0.58, z0: -0.12, ["HIGH CARD WINS", "ACES HIGH", "EVEN MONEY"], size: 30, step: 0.038)
    lines(ctx, x: 0.58, z0: -0.12, ["ON A TIE, GO TO WAR", "OR SURRENDER HALF", "A WAR WIN PAYS THE RAISE"], size: 26, step: 0.034)
    arcText(ctx, "CASINO WAR  ·  SIX DECKS", radius: 0.905, size: 42, font: "Didot-Bold", tracking: 14, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "war_felt.png")
}

// Mississippi Stud
do {
    let ctx = newCanvas()
    for x in [CGFloat(-0.08), 0, 0.08] { cardMark(ctx, x, -0.17) }
    flatText(ctx, "3RD · 4TH · 5TH STREET", local(0, -0.245), size: 22, color: gold, tracking: 5)
    for x in [CGFloat(-0.042), 0.042] { cardMark(ctx, x, 0.0) }
    ringAt(ctx, -0.1, 0.13, 0.042, "3RD", size: 28)
    ringAt(ctx, 0, 0.13, 0.042, "4TH", size: 28)
    ringAt(ctx, 0.1, 0.13, 0.042, "5TH", size: 28)
    ringAt(ctx, 0, 0.255, 0.045, "ANTE", size: 30)
    payTable(ctx, x0: -0.58, z0: -0.15, title: "RIVERBOAT STUD PAYS", rows: [("ROYAL FLUSH", "500 TO 1"), ("STRAIGHT FLUSH", "100 TO 1"), ("FOUR OF A KIND", "40 TO 1"),
                                                                            ("FULL HOUSE", "10 TO 1"), ("FLUSH", "6 TO 1"), ("STRAIGHT", "4 TO 1"),
                                                                            ("THREE OF A KIND", "3 TO 1"), ("TWO PAIR", "2 TO 1"), ("JACKS OR BETTER", "1 TO 1"),
                                                                            ("SIXES TO TENS", "PUSH")], step: 0.028)
    lines(ctx, x: 0.58, z0: -0.12, ["BET 1, 2 OR 3 TIMES", "THE ANTE ON EACH STREET", "OR FOLD"], size: 26, step: 0.034)
    lines(ctx, x: 0.58, z0: 0.0, ["ALL BETS PAID", "AT THE SAME ODDS"], size: 26, step: 0.034, color: gold)
    arcText(ctx, "RIVERBOAT STUD", radius: 0.905, size: 44, font: "Didot-Bold", tracking: 16, color: gold)
    arcStroke(ctx, radius: 0.95, from: -1.35, to: 1.35, width: 6)
    save(ctx, "ms_felt.png")
}
