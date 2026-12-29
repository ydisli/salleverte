// The salons' carpet: one seamless tile of a regency lattice (madder red ground, bottle-green ogee trellis,
// ochre rosettes, a fine dark outline), woven-looking rather than printed. Repeats every 0.9 m on the floor.
//   swift tools/gen_carpet.swift build_assets/carpet.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let N = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build_assets/carpet.png"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: N, height: N, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, 1])! }
let ground = rgb(0.36, 0.055, 0.050)      // madder
let groundDeep = rgb(0.27, 0.040, 0.038)
let green = rgb(0.045, 0.12, 0.080)       // bottle green
let ochre = rgb(0.46, 0.30, 0.10)         // old-gold thread
let ink = rgb(0.10, 0.030, 0.025)
let S = Double(N)

ctx.setFillColor(ground); ctx.fill(CGRect(x: 0, y: 0, width: N, height: N))

// everything is drawn at the tile's four corners and centre too, so the repeat is seamless
func tiled(_ draw: (Double, Double) -> Void) {
    for dx in [-S, 0, S] { for dy in [-S, 0, S] { draw(dx, dy) } }
}

// a deeper diamond field inside each lattice cell
tiled { dx, dy in
    for (cx, cy) in [(0.0, 0.0), (S / 2, S / 2)] {
        let p = CGMutablePath(), r = S * 0.30
        p.move(to: CGPoint(x: dx + cx, y: dy + cy - r)); p.addLine(to: CGPoint(x: dx + cx + r, y: dy + cy))
        p.addLine(to: CGPoint(x: dx + cx, y: dy + cy + r)); p.addLine(to: CGPoint(x: dx + cx - r, y: dy + cy)); p.closeSubpath()
        ctx.addPath(p); ctx.setFillColor(groundDeep); ctx.fillPath()
    }
}

// the ogee trellis: S-curved green bands joining the cell corners
func ogee(_ a: CGPoint, _ b: CGPoint, bulge: Double) -> CGPath {
    let p = CGMutablePath(), mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2
    let nx = -(b.y - a.y), ny = b.x - a.x, l = (nx * nx + ny * ny).squareRoot()
    let k = bulge / l
    p.move(to: a)
    p.addCurve(to: CGPoint(x: mx, y: my), control1: CGPoint(x: a.x + (mx - a.x) * 0.5 + nx * k, y: a.y + (my - a.y) * 0.5 + ny * k),
               control2: CGPoint(x: mx - (b.x - a.x) * 0.15 + nx * k * 0.6, y: my - (b.y - a.y) * 0.15 + ny * k * 0.6))
    p.addCurve(to: b, control1: CGPoint(x: mx + (b.x - a.x) * 0.15 - nx * k * 0.6, y: my + (b.y - a.y) * 0.15 - ny * k * 0.6),
               control2: CGPoint(x: b.x - (b.x - mx) * 0.5 - nx * k, y: b.y - (b.y - my) * 0.5 - ny * k))
    return p
}
tiled { dx, dy in
    for (ax, ay, bx, by) in [(0.0, 0.0, S / 2, S / 2), (S / 2, S / 2, S, S), (S, 0.0, S / 2, S / 2), (S / 2, S / 2, 0.0, S)] {
        let path = ogee(CGPoint(x: dx + ax, y: dy + ay), CGPoint(x: dx + bx, y: dy + by), bulge: S * 0.07)
        ctx.addPath(path); ctx.setStrokeColor(ink); ctx.setLineWidth(S * 0.040); ctx.strokePath()
        ctx.addPath(path); ctx.setStrokeColor(green); ctx.setLineWidth(S * 0.030); ctx.strokePath()
        ctx.addPath(path); ctx.setStrokeColor(ochre); ctx.setLineWidth(S * 0.004); ctx.strokePath()
    }
}

// rosettes where the trellis crosses, and a small sprig in the middle of each cell
func rosette(_ c: CGPoint, _ r: Double) {
    for k in 0..<8 {
        let a = Double(k) * .pi / 4
        let petal = CGRect(x: -r * 0.22, y: 0, width: r * 0.44, height: r)
        ctx.saveGState(); ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: a)
        ctx.setFillColor(ink); ctx.fillEllipse(in: petal.insetBy(dx: -r * 0.05, dy: -r * 0.05))
        ctx.setFillColor(k % 2 == 0 ? ochre : green); ctx.fillEllipse(in: petal)
        ctx.restoreGState()
    }
    ctx.setFillColor(ink); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.32, y: c.y - r * 0.32, width: r * 0.64, height: r * 0.64))
    ctx.setFillColor(ground); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.24, y: c.y - r * 0.24, width: r * 0.48, height: r * 0.48))
    ctx.setFillColor(ochre); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.10, y: c.y - r * 0.10, width: r * 0.20, height: r * 0.20))
}
func sprig(_ c: CGPoint, _ r: Double) {
    for k in 0..<4 {
        ctx.saveGState(); ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: Double(k) * .pi / 2 + .pi / 4)
        ctx.setFillColor(green); ctx.fillEllipse(in: CGRect(x: -r * 0.16, y: r * 0.15, width: r * 0.32, height: r * 0.75))
        ctx.restoreGState()
    }
    ctx.setFillColor(ochre); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.18, y: c.y - r * 0.18, width: r * 0.36, height: r * 0.36))
}
tiled { dx, dy in
    for (x, y) in [(0.0, 0.0), (S, 0.0), (0.0, S), (S, S), (S / 2, S / 2)] { rosette(CGPoint(x: dx + x, y: dy + y), S * 0.085) }
    for (x, y) in [(S / 2, 0.0), (0.0, S / 2), (S, S / 2), (S / 2, S)] { sprig(CGPoint(x: dx + x, y: dy + y), S * 0.07) }
}

// weave: a faint cross-hatch of light and dark threads so close views read as pile, not print
var rng = SystemRandomNumberGenerator()
ctx.setBlendMode(.multiply)
for i in stride(from: 0, to: N, by: 2) {
    let v = 0.90 + Double.random(in: 0...0.10, using: &rng)
    ctx.setFillColor(rgb(v, v, v)); ctx.fill(CGRect(x: i, y: 0, width: 1, height: N))
}
for j in stride(from: 1, to: N, by: 2) {
    let v = 0.92 + Double.random(in: 0...0.08, using: &rng)
    ctx.setFillColor(rgb(v, v, v)); ctx.fill(CGRect(x: 0, y: j, width: N, height: 1))
}

let img = ctx.makeImage()!
let url = URL(fileURLWithPath: out)
let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dst, img, nil); CGImageDestinationFinalize(dst)
print("CARPET", out)
