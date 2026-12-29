// Generates the craps layout print (transparent background) for the felt of the craps table.
//
// Table-local frame (metres): x along the table (the player's right), z towards the player.
// The felt spans x -1.30...1.30, z -0.525...0.525 at 1200 px per metre; image row 0 is the far side.
// The player's half is x > 0 (mirrored on the left for the far end), propositions in the middle.
// Regions must match CrapsLayout in Sources/RouletteApp/CrapsScene.swift.
// Usage: swift tools/gen_craps_felt.swift <out.png>
import AppKit
import CoreGraphics
import CoreText

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "craps_felt.png"
let PPM: CGFloat = 1200
let HL: CGFloat = 1.30, HW: CGFloat = 0.525
let W = Int(2 * HL * PPM), H = Int(2 * HW * PPM)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)        // y grows towards the player

let ink = CGColor(red: 0.94, green: 0.89, blue: 0.74, alpha: 0.94)
let gold = CGColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 0.95)
let red = CGColor(red: 0.78, green: 0.10, blue: 0.08, alpha: 0.95)
let dieFill = CGColor(red: 0.70, green: 0.06, blue: 0.06, alpha: 0.95)

func P(_ x: CGFloat, _ z: CGFloat) -> CGPoint { CGPoint(x: (x + HL) * PPM, y: (z + HW) * PPM) }
func R(_ x0: CGFloat, _ x1: CGFloat, _ z0: CGFloat, _ z1: CGFloat) -> CGRect {
    let a = P(min(x0, x1), z0), b = P(max(x0, x1), z1)
    return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
}
func box(_ r: CGRect, width: CGFloat = 5, color: CGColor = gold) {
    ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.stroke(r)
}
func text(_ s: String, _ c: CGPoint, size: CGFloat, font: String = "Didot", color: CGColor = ink, tracking: CGFloat = 0, rotate: CGFloat = 0) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color, .kern: tracking]))
    let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: rotate); ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
    CTLineDraw(l, ctx)
    ctx.restoreGState()
}
func die(_ v: Int, _ c: CGPoint, _ s: CGFloat) {
    let r = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil))
    ctx.setFillColor(dieFill); ctx.fillPath()
    let o = s * 0.27, pr = s * 0.09
    let pips: [Int: [(CGFloat, CGFloat)]] = [
        1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
        5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], 6: [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)],
    ]
    ctx.setFillColor(CGColor(red: 0.97, green: 0.95, blue: 0.9, alpha: 1))
    for (x, y) in pips[v]! { ctx.fillEllipse(in: CGRect(x: c.x + x * o - pr, y: c.y + y * o - pr, width: 2 * pr, height: 2 * pr)) }
}

// ---------------------------------------------------------------- one half (mirrored for the far end)
let X0: CGFloat = 0.40, X1: CGFloat = 1.24
let numbersZ: (CGFloat, CGFloat) = (-0.49, -0.27)
let comeZ: (CGFloat, CGFloat) = (-0.27, -0.05)
let fieldZ: (CGFloat, CGFloat) = (-0.05, 0.15)
let dontPassZ: (CGFloat, CGFloat) = (0.15, 0.23)
let passZ: (CGFloat, CGFloat) = (0.23, 0.35)
let dcX: CGFloat = 0.54
let numbers = [4, 5, 6, 8, 9, 10]
let names = [4: "4", 5: "5", 6: "SIX", 8: "8", 9: "NINE", 10: "10"]

for side: CGFloat in [1, -1] {
    func xs(_ a: CGFloat, _ b: CGFloat) -> (CGFloat, CGFloat) { side > 0 ? (a, b) : (-b, -a) }
    // don't come bar and the number boxes
    let (dc0, dc1) = xs(X0, dcX)
    let dcr = R(dc0, dc1, numbersZ.0, numbersZ.1)
    box(dcr)
    text("DON'T", CGPoint(x: dcr.midX, y: dcr.midY - 52), size: 34, tracking: 2)
    text("COME", CGPoint(x: dcr.midX, y: dcr.midY - 6), size: 34, tracking: 2)
    text("BAR", CGPoint(x: dcr.midX, y: dcr.midY + 40), size: 34, tracking: 2)
    die(6, CGPoint(x: dcr.midX - 26, y: dcr.midY + 92), 40); die(6, CGPoint(x: dcr.midX + 26, y: dcr.midY + 92), 40)
    let bw = (X1 - dcX) / 6
    for (k, n) in numbers.enumerated() {
        let (a, b) = xs(dcX + CGFloat(k) * bw, dcX + CGFloat(k + 1) * bw)
        let r = R(a, b, numbersZ.0, numbersZ.1)
        box(r)
        // the come/don't-come area at the top of each box, then the number itself
        ctx.setStrokeColor(gold); ctx.setLineWidth(2.5)
        ctx.move(to: CGPoint(x: r.minX, y: r.minY + 48)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.minY + 48)); ctx.strokePath()
        let nm = names[n]!
        text(nm, CGPoint(x: r.midX, y: r.midY + 30), size: nm.count > 2 ? 44 : 90, font: "Didot-Bold", color: n == 6 || n == 8 ? red : ink, tracking: nm.count > 2 ? 2 : 0)
        text(["9 TO 5", "7 TO 5", "7 TO 6", "7 TO 6", "7 TO 5", "9 TO 5"][k], CGPoint(x: r.midX, y: r.maxY - 26), size: 22, tracking: 1.5)
    }
    // come
    let (c0, c1) = xs(X0, X1)
    let come = R(c0, c1, comeZ.0, comeZ.1)
    box(come)
    text("COME", CGPoint(x: come.midX, y: come.midY), size: 150, font: "Didot-Bold", color: red, tracking: 30)
    // field
    let field = R(c0, c1, fieldZ.0, fieldZ.1)
    box(field)
    let fnums = side > 0 ? ["2", "3", "4", "9", "10", "11", "12"] : ["2", "3", "4", "9", "10", "11", "12"]
    for (i, s) in fnums.enumerated() {
        let x = field.minX + field.width * (CGFloat(i) + 0.5) / 7
        let special = s == "2" || s == "12"
        if special {
            ctx.setStrokeColor(gold); ctx.setLineWidth(3.5)
            ctx.strokeEllipse(in: CGRect(x: x - 48, y: field.midY - 70, width: 96, height: 96))
        }
        text(s, CGPoint(x: x, y: field.midY - 22), size: 66, font: "Didot-Bold")
    }
    text("FIELD   ·   2 PAYS DOUBLE   ·   12 PAYS TRIPLE", CGPoint(x: field.midX, y: field.maxY - 34), size: 26, color: gold, tracking: 3)
    // don't pass bar and the pass line
    let dp = R(c0, c1, dontPassZ.0, dontPassZ.1)
    box(dp)
    text("DON'T PASS BAR", CGPoint(x: dp.midX - 40, y: dp.midY), size: 50, tracking: 8)
    die(6, CGPoint(x: dp.midX + 300, y: dp.midY), 52); die(6, CGPoint(x: dp.midX + 362, y: dp.midY), 52)
    let pl = R(c0, c1, passZ.0, passZ.1)
    box(pl, width: 6)
    text("PASS LINE", CGPoint(x: pl.midX, y: pl.midY), size: 92, font: "Didot-Bold", tracking: 24)
}

// ---------------------------------------------------------------- propositions in the middle
let CX: CGFloat = 0.36
let seven = R(-CX, CX, -0.47, -0.39)
box(seven)
text("SEVEN  ·  4 TO 1", CGPoint(x: seven.midX, y: seven.midY), size: 52, font: "Didot-Bold", color: red, tracking: 6)
let hard: [[(Int, String)]] = [[(6, "9 TO 1"), (10, "7 TO 1")], [(8, "9 TO 1"), (4, "7 TO 1")]]
for (row, items) in hard.enumerated() {
    for (col, item) in items.enumerated() {
        let z0 = -0.39 + CGFloat(row) * 0.14
        let r = R(col == 0 ? -CX : 0, col == 0 ? 0 : CX, z0, z0 + 0.14)
        box(r)
        die(item.0 / 2, CGPoint(x: r.midX - 40, y: r.midY - 18), 64)
        die(item.0 / 2, CGPoint(x: r.midX + 40, y: r.midY - 18), 64)
        text(item.1, CGPoint(x: r.midX, y: r.maxY - 26), size: 26, tracking: 2)
    }
}
let oneRoll: [([Int], String)] = [([1, 1], "30 TO 1"), ([1, 2], "15 TO 1"), ([5, 6], "15 TO 1"), ([6, 6], "30 TO 1")]
for (i, item) in oneRoll.enumerated() {
    let x0 = -CX + CGFloat(i) * CX / 2
    let r = R(x0, x0 + CX / 2, -0.11, 0.07)
    box(r)
    die(item.0[0], CGPoint(x: r.midX - 32, y: r.midY - 22), 52)
    die(item.0[1], CGPoint(x: r.midX + 32, y: r.midY - 22), 52)
    text(item.1, CGPoint(x: r.midX, y: r.maxY - 28), size: 24, tracking: 1.5)
}
let anyCraps = R(-CX, CX, 0.07, 0.15)
box(anyCraps)
text("ANY CRAPS  ·  7 TO 1", CGPoint(x: anyCraps.midX, y: anyCraps.midY), size: 48, font: "Didot-Bold", color: red, tracking: 6)
text("SALLE VERTE", CGPoint(x: P(0, 0.30).x, y: P(0, 0.30).y), size: 60, color: gold, tracking: 18)

// a gold border following the felt's rounded outline
ctx.setStrokeColor(gold); ctx.setLineWidth(6)
let border = R(-HL + 0.035, HL - 0.035, -HW + 0.025, HW - 0.025)
ctx.addPath(CGPath(roundedRect: border, cornerWidth: 0.12 * PPM, cornerHeight: 0.12 * PPM, transform: nil)); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out) \(W)x\(H)")
