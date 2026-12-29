// Generates the blackjack felt print (transparent background): seat circles, insurance band and
// the house-rule text along arcs. Reads upright for players on the curved side of the table.
//
// Table-local frame (metres): x across the table, z towards the players. The dealer's straight
// edge is at z = -0.40 and the curved edge is a radius-1.0 arc around (0, -0.40). The texture
// spans x -1...1, z -0.40...0.60 at 2000 px per metre; image row 0 is the dealer edge.
// Must match BlackjackTable in Sources/RouletteApp/BlackjackScene.swift.
// Usage: swift tools/gen_bj_felt.swift <out.png>
import AppKit
import CoreGraphics
import CoreText

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "bj_felt.png"
let PPM: CGFloat = 2000
let W = 4000, H = 2000
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)        // y grows towards the players

let ink = CGColor(red: 0.93, green: 0.86, blue: 0.68, alpha: 0.92)
let gold = CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.95)
let C = CGPoint(x: CGFloat(W) / 2, y: 0)                                  // arc centre: dealer edge middle

func px(_ metres: CGFloat) -> CGFloat { metres * PPM }
/// Point on an arc around the dealer, angle 0 = straight towards the player, positive = player's right.
func onArc(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: C.x + sin(a) * px(r), y: C.y + cos(a) * px(r)) }

/// Text centred on an arc, each glyph rotated so its top points at the dealer.
func arcText(_ s: String, radius r: CGFloat, size: CGFloat, font: String = "Didot", tracking: CGFloat = 0, color: CGColor = ink) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    var advances: [CGFloat] = []
    var lines: [CTLine] = []
    for ch in s {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: String(ch), attributes: [.font: f, .foregroundColor: color]))
        lines.append(l)
        advances.append(CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) + tracking)
    }
    let total = advances.reduce(0, +) - tracking
    var a = -total / 2 / px(r)                                            // radians along the arc
    for (i, l) in lines.enumerated() {
        let mid = a + advances[i] / 2 / px(r)
        let p = onArc(r, mid)                                             // left-to-right for the player
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: -mid)                                              // glyph tops point at the dealer
        ctx.scaleBy(x: 1, y: -1)
        let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
        ctx.textPosition = CGPoint(x: -CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) / 2, y: -b.midY)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
        a += advances[i] / px(r)
    }
}

func arcStroke(radius r: CGFloat, from a0: CGFloat, to a1: CGFloat, width: CGFloat, color: CGColor) {
    ctx.setStrokeColor(color); ctx.setLineWidth(width)
    ctx.addArc(center: C, radius: px(r), startAngle: .pi / 2 - a1, endAngle: .pi / 2 - a0, clockwise: false)
    ctx.strokePath()
}

// seat circles on an arc of radius 0.74 (must match BlackjackTable.seatAngles / seatRadius)
let seatAngles: [CGFloat] = [-56, -28, 0, 28, 56].map { $0 * .pi / 180 }
for (i, a) in seatAngles.enumerated() {
    let p = onArc(0.74, a)
    ctx.setStrokeColor(gold); ctx.setLineWidth(9)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(0.058), y: p.y - px(0.058), width: px(0.116), height: px(0.116)))
    ctx.setLineWidth(3)
    ctx.strokeEllipse(in: CGRect(x: p.x - px(0.048), y: p.y - px(0.048), width: px(0.096), height: px(0.096)))
    _ = i
}

// insurance band
arcStroke(radius: 0.452, from: -0.92, to: 0.92, width: 5, color: gold)
arcStroke(radius: 0.526, from: -0.92, to: 0.92, width: 5, color: gold)
arcText("INSURANCE PAYS 2 TO 1", radius: 0.489, size: 70, font: "Didot", tracking: 16, color: gold)

// house rules
arcText("BLACKJACK PAYS 3 TO 2", radius: 0.375, size: 108, font: "Didot-Bold", tracking: 10)
arcText("Dealer stands on all 17s", radius: 0.303, size: 52, font: "Didot-Italic", tracking: 2)

// a thin gold line following the felt's curved edge, inset
arcStroke(radius: 0.93, from: -1.35, to: 1.35, width: 6, color: gold)

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out) \(W)x\(H)")
