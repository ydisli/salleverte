// Text reads upright for a player standing on the +x side of the table (the betting camera).
// Generates the European roulette betting-layout texture used on the table felt in the
// Blender background plate. Transparent background; lines, numbers and cell fills only.
// Usage: swift tools/gen_layout.swift <out.png>
import AppKit
import CoreGraphics
import CoreText

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "layout.png"
let W = 3600, H = 1500
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Flip so y grows downwards (easier layout maths)
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)

let line = CGColor(red: 0.93, green: 0.88, blue: 0.74, alpha: 0.95)
let red = CGColor(red: 0.62, green: 0.06, blue: 0.05, alpha: 1)
let black = CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1)
let reds: Set<Int> = [1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36]

func text(_ s: String, _ cx: CGFloat, _ cy: CGFloat, size: CGFloat, color: CGColor, font: String = "Didot-Bold", rotate: CGFloat = 0) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let attr = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color])
    let l = CTLineCreateWithAttributedString(attr)
    let b = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds)
    ctx.saveGState()
    ctx.translateBy(x: cx, y: cy)
    ctx.rotate(by: rotate)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
    CTLineDraw(l, ctx)
    ctx.restoreGState()
}

let margin: CGFloat = 60
let zeroW: CGFloat = 260
let cellW: CGFloat = (CGFloat(W) - 2 * margin - zeroW - 260) / 12
let cellH: CGFloat = 300
let top: CGFloat = margin
ctx.setStrokeColor(line); ctx.setLineWidth(9)

// Zero (pentagon-ish cell spanning 3 rows)
let zx = margin, zy = top
let zp = CGMutablePath()
zp.move(to: CGPoint(x: zx + zeroW, y: zy))
zp.addLine(to: CGPoint(x: zx + 70, y: zy))
zp.addLine(to: CGPoint(x: zx, y: zy + cellH * 1.5))
zp.addLine(to: CGPoint(x: zx + 70, y: zy + cellH * 3))
zp.addLine(to: CGPoint(x: zx + zeroW, y: zy + cellH * 3))
ctx.addPath(zp); ctx.strokePath()
ctx.setFillColor(CGColor(red: 0.025, green: 0.20, blue: 0.095, alpha: 1))
ctx.fillEllipse(in: CGRect(x: zx + 60, y: zy + cellH * 1.5 - 95, width: 170, height: 190))
text("0", zx + 145, zy + cellH * 1.5, size: 130, color: line)

// Number grid
for col in 0..<12 {
    for row in 0..<3 {
        let n = col * 3 + (3 - row)
        let x = margin + zeroW + CGFloat(col) * cellW
        let y = top + CGFloat(row) * cellH
        ctx.stroke(CGRect(x: x, y: y, width: cellW, height: cellH))
        ctx.setFillColor(reds.contains(n) ? red : black)
        ctx.fillEllipse(in: CGRect(x: x + cellW / 2 - 95, y: y + cellH / 2 - 105, width: 190, height: 210))
        text("\(n)", x + cellW / 2, y + cellH / 2, size: 120, color: line)
    }
}
// 2 to 1 columns
for row in 0..<3 {
    let x = margin + zeroW + 12 * cellW
    let y = top + CGFloat(row) * cellH
    ctx.stroke(CGRect(x: x, y: y, width: 260, height: cellH))
    text("2 to 1", x + 130, y + cellH / 2, size: 66, color: line)
}
// Dozens
let dozY = top + 3 * cellH
for d in 0..<3 {
    let x = margin + zeroW + CGFloat(d * 4) * cellW
    ctx.stroke(CGRect(x: x, y: dozY, width: cellW * 4, height: 200))
    text(["1st 12", "2nd 12", "3rd 12"][d], x + cellW * 2, dozY + 100, size: 110, color: line)
}
// Even-money bets
let evY = dozY + 200
let labels = ["1-18", "EVEN", "", "", "ODD", "19-36"]
for i in 0..<6 {
    let x = margin + zeroW + CGFloat(i * 2) * cellW
    ctx.stroke(CGRect(x: x, y: evY, width: cellW * 2, height: 200))
    if i == 2 || i == 3 {
        let cx = x + cellW, cy = evY + 100
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx - 150, y: cy)); p.addLine(to: CGPoint(x: cx, y: cy - 70))
        p.addLine(to: CGPoint(x: cx + 150, y: cy)); p.addLine(to: CGPoint(x: cx, y: cy + 70)); p.closeSubpath()
        ctx.setFillColor(i == 2 ? red : black); ctx.addPath(p); ctx.fillPath()
        ctx.addPath(p); ctx.setLineWidth(5); ctx.strokePath(); ctx.setLineWidth(9)
    } else {
        text(labels[i], x + cellW, evY + 100, size: 100, color: line)
    }
}

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out) \(W)x\(H)")
