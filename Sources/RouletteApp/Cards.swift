import Foundation
import Metal
import MetalKit
import CoreGraphics
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import BlackjackCore

/// Playing cards: a thin laminated card (63 x 88 mm, poker size) and a 53-tile atlas (52 faces + back).
/// The face is on the card's local +y; its top edge (corner index) is at local -z.
enum Cards {
    static let width: Float = 0.063
    static let length: Float = 0.088
    static let thickness: Float = 0.0003
    static let backTile: Int32 = 52
    static let columns = 8, rows = 7
    static let tileW = 360, tileH = 504

    static func tile(_ c: Card) -> Int32 { Int32(c.suit.rawValue * 13 + (c.rank - 1)) }

    static func mesh() -> MeshData {
        var m = MeshData()
        let hx = width / 2, hz = length / 2, hy = thickness / 2, r: Float = 0.0051, inset: Float = 0.0005
        // outline: four quarter circles, counter-clockwise seen from above
        var ring: [(p: SIMD2<Float>, n: SIMD2<Float>)] = []
        for (k, c) in [SIMD2<Float>(1, 1), SIMD2(1, -1), SIMD2(-1, -1), SIMD2(-1, 1)].enumerated() {
            for s in 0...8 {
                let a = .pi / 2 - (Float(k) + Float(s) / 8) * .pi / 2, n = SIMD2<Float>(cos(a), sin(a))
                ring.append((c * SIMD2(hx - inset - r, hz - inset - r) + n * r, n))
            }
        }
        for (y, ny) in [(hy, Float(1)), (-hy, -1)] {
            let base = m.vertexCount
            m.add([0, y, 0], [0, ny, 0], SIMD2(0.5, 0.5))
            for q in ring { m.add([q.p.x, y, q.p.y], [0, ny, 0], SIMD2(q.p.x / width + 0.5, q.p.y / length + 0.5)) }
            for k in 0..<ring.count {
                let a = base + 1 + UInt32(k), b = base + 1 + UInt32((k + 1) % ring.count)
                m.i += ny > 0 ? [base, a, b] : [base, b, a]
            }
        }
        let base = m.vertexCount
        for q in ring { for y in [-hy, hy] { m.add([q.p.x, y, q.p.y], [q.n.x, 0, q.n.y], SIMD2(q.p.x / width + 0.5, q.p.y / length + 0.5)) } }
        for k in 0..<ring.count {
            let a = base + UInt32(2 * k), b = base + UInt32(2 * ((k + 1) % ring.count))
            m.i += [a, b, b + 1, a, b + 1, a + 1]
        }
        return m
    }

    // MARK: atlas

    static let red = CGColor(srgbRed: 0.70, green: 0.07, blue: 0.07, alpha: 1)
    static let black = CGColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)
    static let gold = CGColor(srgbRed: 0.78, green: 0.62, blue: 0.34, alpha: 1)
    static let stock = CGColor(srgbRed: 0.965, green: 0.945, blue: 0.900, alpha: 1)

    /// Suit shape in a unit box centred on the origin (y up).
    static func suitPath(_ s: Card.Suit) -> CGPath {
        let p = CGMutablePath()
        switch s {
        case .diamonds:
            p.move(to: CGPoint(x: 0, y: 0.5))
            p.addQuadCurve(to: CGPoint(x: 0.36, y: 0), control: CGPoint(x: 0.12, y: 0.18))
            p.addQuadCurve(to: CGPoint(x: 0, y: -0.5), control: CGPoint(x: 0.12, y: -0.18))
            p.addQuadCurve(to: CGPoint(x: -0.36, y: 0), control: CGPoint(x: -0.12, y: -0.18))
            p.addQuadCurve(to: CGPoint(x: 0, y: 0.5), control: CGPoint(x: -0.12, y: 0.18))
        case .hearts:
            p.move(to: CGPoint(x: 0, y: -0.48))
            p.addCurve(to: CGPoint(x: -0.46, y: 0.18), control1: CGPoint(x: -0.12, y: -0.30), control2: CGPoint(x: -0.46, y: -0.08))
            p.addCurve(to: CGPoint(x: 0, y: 0.26), control1: CGPoint(x: -0.46, y: 0.50), control2: CGPoint(x: -0.06, y: 0.52))
            p.addCurve(to: CGPoint(x: 0.46, y: 0.18), control1: CGPoint(x: 0.06, y: 0.52), control2: CGPoint(x: 0.46, y: 0.50))
            p.addCurve(to: CGPoint(x: 0, y: -0.48), control1: CGPoint(x: 0.46, y: -0.08), control2: CGPoint(x: 0.12, y: -0.30))
        case .spades:
            p.move(to: CGPoint(x: 0, y: 0.50))
            p.addCurve(to: CGPoint(x: -0.46, y: -0.08), control1: CGPoint(x: -0.12, y: 0.32), control2: CGPoint(x: -0.46, y: 0.14))
            p.addCurve(to: CGPoint(x: -0.03, y: -0.14), control1: CGPoint(x: -0.46, y: -0.36), control2: CGPoint(x: -0.10, y: -0.36))
            p.addQuadCurve(to: CGPoint(x: -0.17, y: -0.50), control: CGPoint(x: -0.04, y: -0.40))
            p.addLine(to: CGPoint(x: 0.17, y: -0.50))
            p.addQuadCurve(to: CGPoint(x: 0.03, y: -0.14), control: CGPoint(x: 0.04, y: -0.40))
            p.addCurve(to: CGPoint(x: 0.46, y: -0.08), control1: CGPoint(x: 0.10, y: -0.36), control2: CGPoint(x: 0.46, y: -0.36))
            p.addCurve(to: CGPoint(x: 0, y: 0.50), control1: CGPoint(x: 0.46, y: 0.14), control2: CGPoint(x: 0.12, y: 0.32))
        case .clubs:
            let r: CGFloat = 0.205
            p.addEllipse(in: CGRect(x: -r, y: 0.27 - r, width: 2 * r, height: 2 * r))
            p.addEllipse(in: CGRect(x: -0.24 - r, y: -0.06 - r, width: 2 * r, height: 2 * r))
            p.addEllipse(in: CGRect(x: 0.24 - r, y: -0.06 - r, width: 2 * r, height: 2 * r))
            p.addRect(CGRect(x: -0.08, y: -0.10, width: 0.16, height: 0.24))
            p.move(to: CGPoint(x: -0.04, y: -0.02))
            p.addQuadCurve(to: CGPoint(x: -0.17, y: -0.50), control: CGPoint(x: -0.04, y: -0.40))
            p.addLine(to: CGPoint(x: 0.17, y: -0.50))
            p.addQuadCurve(to: CGPoint(x: 0.04, y: -0.02), control: CGPoint(x: 0.04, y: -0.40))
            p.closeSubpath()
        }
        return p
    }

    static func colour(_ s: Card.Suit) -> CGColor { s == .hearts || s == .diamonds ? red : black }

    static func makeAtlas(device: MTLDevice) throws -> MTLTexture {
        let W = columns * tileW, H = rows * tileH
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // y grows downward inside each tile
        ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
        for suit in Card.Suit.allCases {
            for rank in 1...13 {
                let c = Card(rank, suit)
                let t = Int(tile(c))
                drawFace(ctx, c, origin: CGPoint(x: (t % columns) * tileW, y: (t / columns) * tileH))
            }
        }
        drawBack(ctx, origin: CGPoint(x: (52 % columns) * tileW, y: (52 / columns) * tileH))
        return try Assets.texture(ctx.makeImage()!, device: device)
    }

    private static func cardShape(_ o: CGPoint) -> CGPath {
        let inset: CGFloat = 3
        return CGPath(roundedRect: CGRect(x: o.x + inset, y: o.y + inset, width: CGFloat(tileW) - 2 * inset, height: CGFloat(tileH) - 2 * inset),
                      cornerWidth: 26, cornerHeight: 26, transform: nil)
    }

    /// Draw a suit centred at p, `size` px tall, optionally upside down (pips in the lower half).
    private static func pip(_ ctx: CGContext, _ s: Card.Suit, at p: CGPoint, size: CGFloat, flipped: Bool = false) {
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.scaleBy(x: size, y: flipped ? size : -size)          // context is y-down; suit paths are y-up
        ctx.addPath(suitPath(s))
        ctx.setFillColor(colour(s))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func text(_ ctx: CGContext, _ s: String, at p: CGPoint, size: CGFloat, font: String, color: CGColor, rotated: Bool = false) {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        if rotated { ctx.rotate(by: .pi) }
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func drawFace(_ ctx: CGContext, _ c: Card, origin o: CGPoint) {
        let w = CGFloat(tileW), h = CGFloat(tileH)
        ctx.addPath(cardShape(o)); ctx.setFillColor(stock); ctx.fillPath()
        let rankText = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"][c.rank - 1]
        let col = colour(c.suit)
        // corner indices (top-left, and bottom-right upside down)
        for flip in [false, true] {
            let ix: CGFloat = flip ? w - 40 : 40, iy: CGFloat = flip ? h - 52 : 52, sy: CGFloat = flip ? h - 118 : 118
            text(ctx, rankText, at: CGPoint(x: o.x + ix, y: o.y + iy), size: c.rank == 10 ? 50 : 60, font: "Didot-Bold", color: col, rotated: flip)
            pip(ctx, c.suit, at: CGPoint(x: o.x + ix, y: o.y + sy), size: 40, flipped: flip)
        }
        if c.rank == 1 {
            pip(ctx, c.suit, at: CGPoint(x: o.x + w / 2, y: o.y + h / 2), size: c.suit == .spades ? 190 : 150)
            if c.suit == .spades {
                ctx.setStrokeColor(gold); ctx.setLineWidth(3)
                ctx.strokeEllipse(in: CGRect(x: o.x + w / 2 - 128, y: o.y + h / 2 - 128, width: 256, height: 256))
            }
        } else if c.rank <= 10 {
            let L: CGFloat = 0.30, M: CGFloat = 0.5, R: CGFloat = 0.70
            let layouts: [Int: [(CGFloat, CGFloat)]] = [
                2: [(M, 0), (M, 1)],
                3: [(M, 0), (M, 0.5), (M, 1)],
                4: [(L, 0), (R, 0), (L, 1), (R, 1)],
                5: [(L, 0), (R, 0), (M, 0.5), (L, 1), (R, 1)],
                6: [(L, 0), (R, 0), (L, 0.5), (R, 0.5), (L, 1), (R, 1)],
                7: [(L, 0), (R, 0), (M, 0.25), (L, 0.5), (R, 0.5), (L, 1), (R, 1)],
                8: [(L, 0), (R, 0), (M, 0.25), (L, 0.5), (R, 0.5), (M, 0.75), (L, 1), (R, 1)],
                9: [(L, 0), (R, 0), (L, 1 / 3), (R, 1 / 3), (M, 0.5), (L, 2 / 3), (R, 2 / 3), (L, 1), (R, 1)],
                10: [(L, 0), (R, 0), (M, 1 / 6), (L, 1 / 3), (R, 1 / 3), (L, 2 / 3), (R, 2 / 3), (M, 5 / 6), (L, 1), (R, 1)],
            ]
            let y0 = h * 0.17, y1 = h * 0.83
            for (fx, fy) in layouts[c.rank]! {
                let p = CGPoint(x: o.x + w * fx, y: o.y + y0 + (y1 - y0) * fy)
                pip(ctx, c.suit, at: p, size: 68, flipped: fy > 0.5)
            }
        } else {
            // court cards: a framed panel with a large serif monogram, suit above and below
            let frame = CGRect(x: o.x + 78, y: o.y + 70, width: w - 156, height: h - 140)
            ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.89, blue: 0.80, alpha: 1)); ctx.fill(frame)
            ctx.saveGState()
            ctx.clip(to: frame)
            ctx.setStrokeColor(CGColor(srgbRed: 0.80, green: 0.68, blue: 0.46, alpha: 0.35)); ctx.setLineWidth(1.5)
            var k: CGFloat = -frame.height
            while k < frame.width {
                ctx.move(to: CGPoint(x: frame.minX + k, y: frame.minY)); ctx.addLine(to: CGPoint(x: frame.minX + k + frame.height, y: frame.maxY))
                ctx.move(to: CGPoint(x: frame.minX + k + frame.height, y: frame.minY)); ctx.addLine(to: CGPoint(x: frame.minX + k, y: frame.maxY))
                k += 22
            }
            ctx.strokePath()
            ctx.restoreGState()
            ctx.setStrokeColor(gold); ctx.setLineWidth(4); ctx.stroke(frame)
            ctx.setLineWidth(1.5); ctx.stroke(frame.insetBy(dx: 8, dy: 8))
            text(ctx, rankText, at: CGPoint(x: frame.midX, y: frame.midY), size: 230, font: "Didot-Bold", color: col)
            pip(ctx, c.suit, at: CGPoint(x: frame.midX, y: frame.minY + 44), size: 46)
            pip(ctx, c.suit, at: CGPoint(x: frame.midX, y: frame.maxY - 44), size: 46, flipped: true)
        }
    }

    static func drawBack(_ ctx: CGContext, origin o: CGPoint) {
        let w = CGFloat(tileW), h = CGFloat(tileH)
        ctx.addPath(cardShape(o)); ctx.setFillColor(stock); ctx.fillPath()
        let inner = CGRect(x: o.x + 22, y: o.y + 22, width: w - 44, height: h - 44)
        ctx.setFillColor(CGColor(srgbRed: 0.40, green: 0.045, blue: 0.055, alpha: 1)); ctx.fill(inner)
        ctx.saveGState()
        ctx.clip(to: inner)
        ctx.setStrokeColor(CGColor(srgbRed: 0.80, green: 0.62, blue: 0.34, alpha: 0.55)); ctx.setLineWidth(2)
        var k: CGFloat = -inner.height
        while k < inner.width {
            ctx.move(to: CGPoint(x: inner.minX + k, y: inner.minY)); ctx.addLine(to: CGPoint(x: inner.minX + k + inner.height, y: inner.maxY))
            ctx.move(to: CGPoint(x: inner.minX + k + inner.height, y: inner.minY)); ctx.addLine(to: CGPoint(x: inner.minX + k, y: inner.maxY))
            k += 26
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setStrokeColor(gold); ctx.setLineWidth(3); ctx.stroke(inner.insetBy(dx: 10, dy: 10))
        let c = CGPoint(x: o.x + w / 2, y: o.y + h / 2)
        ctx.setFillColor(CGColor(srgbRed: 0.40, green: 0.045, blue: 0.055, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c.x - 78, y: c.y - 78, width: 156, height: 156))
        ctx.setStrokeColor(gold); ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: c.x - 78, y: c.y - 78, width: 156, height: 156))
        text(ctx, "SV", at: c, size: 76, font: "Didot", color: gold)
    }
}
