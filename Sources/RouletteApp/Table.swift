import Foundation
import CoreGraphics
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import MetalKit
import simd
import RouletteCore

/// Where the betting layout lies on the felt (scene_spec.json "layout", shared with tools/blender_scene.py)
/// and the chips that go on it.
enum Table {
    private static let spec = try? Assets.spec()
    static let halfWidth: Float = spec?.layout.halfWidth ?? 0.28     // across the table (x)
    static let nearZ: Float = spec?.layout.nearZ ?? -0.62            // layout edge nearest the wheel
    static let length: Float = spec?.layout.length ?? 1.32           // along the table (-z)
    static let feltY: Float = 0.0008

    static func world(_ p: BettingLayout.Point) -> SIMD3<Float> {
        let x = Float(p.y / BettingLayout.height) * 2 * halfWidth - halfWidth
        let z = nearZ - Float(p.x / BettingLayout.width) * length
        return SIMD3(x, feltY, z)
    }

    static func layout(_ w: SIMD3<Float>) -> BettingLayout.Point {
        BettingLayout.Point(Double((nearZ - w.z) / length) * BettingLayout.width,
                            Double((w.x + halfWidth) / (2 * halfWidth)) * BettingLayout.height)
    }

    /// Centre and half extents (x across, z along) of a layout rectangle on the felt.
    static func world(_ r: BettingLayout.Rect) -> (center: SIMD3<Float>, half: SIMD2<Float>) {
        (world(r.center), SIMD2(Float(r.h / BettingLayout.height) * halfWidth,
                                Float(r.w / BettingLayout.width) * length / 2))
    }
}

/// Virtual-credit chips. Restrained palette: ivory, oxblood, emerald, black, aubergine, amber.
enum Chips {
    /// The yaw a chip is drawn at: within about 25 degrees of reading upright from the player's chair, so the value on
    /// top of a stack is never upside down. `scatter` is the old free angle, 0 to 2 pi.
    static func facing(_ scatter: Float) -> Float {
        upright + (scatter - .pi) * 0.14
    }
    static let upright: Float = Float(ProcessInfo.processInfo.environment["ROULETTE_CHIP_UP"].flatMap(Double.init) ?? 3 * .pi / 2)

    static let values = [1, 5, 25, 100, 500, 1000]
    static let radius: Float = 0.0195
    static let height: Float = 0.0033

    struct Look { var base: (Double, Double, Double); var spot: (Double, Double, Double); var ink: (Double, Double, Double) }
    static let looks: [Look] = [
        Look(base: (0.86, 0.82, 0.72), spot: (0.10, 0.32, 0.20), ink: (0.12, 0.10, 0.08)),
        Look(base: (0.50, 0.06, 0.05), spot: (0.90, 0.86, 0.76), ink: (0.95, 0.91, 0.82)),
        Look(base: (0.05, 0.30, 0.15), spot: (0.90, 0.86, 0.76), ink: (0.95, 0.91, 0.82)),
        Look(base: (0.07, 0.065, 0.06), spot: (0.86, 0.72, 0.46), ink: (0.95, 0.91, 0.82)),
        Look(base: (0.26, 0.09, 0.27), spot: (0.90, 0.86, 0.76), ink: (0.95, 0.91, 0.82)),
        Look(base: (0.62, 0.44, 0.16), spot: (0.16, 0.10, 0.05), ink: (0.14, 0.09, 0.04)),
    ]

    /// Index of the chip denomination, largest first, that make up `amount` (bottom of the stack first).
    static func stack(_ amount: Int, max: Int = 24) -> [Int] {
        var left = amount, out: [Int] = []
        for i in stride(from: values.count - 1, through: 0, by: -1) {
            while left >= values[i] && out.count < max { out.append(i); left -= values[i] }
        }
        return out
    }

    static func label(_ v: Int) -> String { v >= 1000 ? "\(v / 1000)K" : "\(v)" }

    /// 8 faces side by side (1024 px each): six clay chips, then the craps puck ON (white) and OFF (black).
    /// Clay chips are drawn like the real thing: a mottled compression-moulded body with grain, eight
    /// edge inserts running through the rim, a moulded ring, and a printed ivory inlay carrying the value
    /// and fine ring lettering. Nothing is perfectly clean: grime collects in the ring, ink is a hair off.
    static func makeAtlas(device: MTLDevice) throws -> MTLTexture {
        let T = 1024, W = T * 8
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: W, height: T, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func c(_ t: (Double, Double, Double), _ k: Double = 1, _ a: Double = 1) -> CGColor {
            CGColor(srgbRed: min(1, t.0 * k), green: min(1, t.1 * k), blue: min(1, t.2 * k), alpha: a)
        }
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 1_000_000) / 1_000_000 }
        let ivory = (0.90, 0.87, 0.79)
        for (i, look) in looks.enumerated() {
            let x0 = CGFloat(i * T)
            let cx = x0 + CGFloat(T / 2), cy = CGFloat(T / 2), R = CGFloat(T) / 2
            ctx.saveGState()
            ctx.clip(to: CGRect(x: x0, y: 0, width: CGFloat(T), height: CGFloat(T)))
            ctx.setFillColor(c(look.base)); ctx.fill(CGRect(x: x0, y: 0, width: CGFloat(T), height: CGFloat(T)))
            // clay mottling: soft blotches a shade lighter and darker
            for _ in 0..<260 {
                let r = CGFloat(8 + rnd() * 46), x = x0 + CGFloat(rnd()) * CGFloat(T), y = CGFloat(rnd()) * CGFloat(T)
                ctx.setFillColor(c(look.base, 0.86 + rnd() * 0.26, 0.10))
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
            // eight edge inserts, each three bars like moulded clay inserts, slightly irregular
            for k in 0..<8 {
                let mid = CGFloat(k) * .pi / 4 + CGFloat(rnd() - 0.5) * 0.02
                for (o, w) in [(-0.105, 0.045), (0, 0.06), (0.105, 0.045)] {
                    let a0 = mid + CGFloat(o) - CGFloat(w) / 2, a1 = a0 + CGFloat(w)
                    let p = CGMutablePath()
                    p.addArc(center: CGPoint(x: cx, y: cy), radius: R * 1.02, startAngle: a0, endAngle: a1, clockwise: false)
                    p.addArc(center: CGPoint(x: cx, y: cy), radius: R * 0.80, startAngle: a1, endAngle: a0, clockwise: true)
                    p.closeSubpath()
                    ctx.addPath(p); ctx.setFillColor(c(look.spot, 0.96 + rnd() * 0.06)); ctx.fillPath()
                }
            }
            // the moulded ring: a slightly darker band with a fine line either side (dirt sits in it)
            ctx.setStrokeColor(c(look.base, 0.78, 0.9)); ctx.setLineWidth(18)
            ctx.strokeEllipse(in: CGRect(x: cx - R * 0.735, y: cy - R * 0.735, width: R * 1.47, height: R * 1.47))
            ctx.setStrokeColor(c(look.base, 0.55, 0.6)); ctx.setLineWidth(2.5)
            for rr in [0.765, 0.705] as [CGFloat] { ctx.strokeEllipse(in: CGRect(x: cx - R * rr, y: cy - R * rr, width: 2 * R * rr, height: 2 * R * rr)) }
            // printed inlay (a hair off centre, as real inlays are)
            let ix = cx + CGFloat(rnd() - 0.5) * 6, iy = cy + CGFloat(rnd() - 0.5) * 6, IR = R * 0.62
            ctx.setFillColor(c(ivory, 0.97 + rnd() * 0.04))
            ctx.fillEllipse(in: CGRect(x: ix - IR, y: iy - IR, width: 2 * IR, height: 2 * IR))
            ctx.setStrokeColor(c(look.base, 1.0, 0.95)); ctx.setLineWidth(10)
            ctx.strokeEllipse(in: CGRect(x: ix - IR * 0.93, y: iy - IR * 0.93, width: 2 * IR * 0.93, height: 2 * IR * 0.93))
            ctx.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.58, blue: 0.32, alpha: 0.9)); ctx.setLineWidth(3)
            ctx.strokeEllipse(in: CGRect(x: ix - IR * 0.86, y: iy - IR * 0.86, width: 2 * IR * 0.86, height: 2 * IR * 0.86))
            // ring lettering round the inlay
            let ringFont = CTFontCreateWithName("Didot" as CFString, 26, nil)
            let text = Array("SALLE VERTE  ·  VIRTUAL CREDITS  ·  ")
            let ink = c(look.base == looks[0].base ? (0.10, 0.30, 0.19) : look.base, look.base == looks[3].base ? 1.6 : 0.9)
            for (k, ch) in text.enumerated() {
                let a = .pi / 2 - CGFloat(k) / CGFloat(text.count) * 2 * .pi     // clockwise, so it reads left to right
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(ch), attributes: [.font: ringFont, .foregroundColor: ink]))
                ctx.saveGState()
                ctx.translateBy(x: ix + cos(a) * IR * 0.76, y: iy + sin(a) * IR * 0.76)
                ctx.rotate(by: a - .pi / 2)
                ctx.textPosition = CGPoint(x: -6, y: -9)
                CTLineDraw(line, ctx)
                ctx.restoreGState()
            }
            // value
            let font = CTFontCreateWithName("Didot-Bold" as CFString, 300, nil)
            let valueInk = look.base == looks[0].base ? c((0.08, 0.24, 0.15)) : c(look.base, look.base == looks[3].base ? 1.0 : 0.62)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label(values[i]), attributes: [.font: font, .foregroundColor: valueInk]))
            let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let sc = min(1, (IR * 1.05) / b.width)
            ctx.saveGState()
            ctx.translateBy(x: ix + 1.5, y: iy - 1); ctx.scaleBy(x: sc, y: sc)
            ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
            // grain: fine speckle over everything (clay is never one flat colour), heavier wear at the very edge
            for _ in 0..<9000 {
                let a = rnd() * 2 * .pi, rr = sqrt(rnd()) * Double(R)
                let x = Double(cx) + cos(a) * rr, y = Double(cy) + sin(a) * rr
                let sz = 1.0 + rnd() * 2.2
                let light = rnd() < 0.5
                ctx.setFillColor(light ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.05 + rnd() * 0.06) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.06 + rnd() * 0.08))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: sz, height: sz))
            }
            let wear = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0), CGColor(srgbRed: 0.05, green: 0.04, blue: 0.03, alpha: 0.10)] as CFArray, locations: [0.90, 1.0])!
            ctx.drawRadialGradient(wear, startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy), endRadius: R, options: [.drawsAfterEndLocation])
            ctx.restoreGState()
        }
        for (i, on) in [(6, true), (7, false)] {
            let cx = CGFloat(i * T + T / 2), cy = CGFloat(T / 2), R = CGFloat(T) / 2
            let body = on ? CGColor(srgbRed: 0.90, green: 0.88, blue: 0.83, alpha: 1) : CGColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1)
            let ink = on ? CGColor(srgbRed: 0.06, green: 0.06, blue: 0.06, alpha: 1) : CGColor(srgbRed: 0.90, green: 0.88, blue: 0.83, alpha: 1)
            ctx.setFillColor(body); ctx.fill(CGRect(x: CGFloat(i * T), y: 0, width: CGFloat(T), height: CGFloat(T)))
            ctx.setStrokeColor(ink); ctx.setLineWidth(20)
            ctx.strokeEllipse(in: CGRect(x: cx - R * 0.80, y: cy - R * 0.80, width: R * 1.6, height: R * 1.6))
            let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, on ? 420 : 300, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: on ? "ON" : "OFF", attributes: [.font: font, .foregroundColor: ink]))
            let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.saveGState()
            ctx.translateBy(x: cx, y: cy)
            ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
            for _ in 0..<4000 {
                let x = Double(i * T) + rnd() * Double(T), y = rnd() * Double(T)
                ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.45, blue: 0.4, alpha: 0.06))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: 2, height: 2))
            }
        }
        let image = ctx.makeImage()!
        if let path = ProcessInfo.processInfo.environment["ROULETTE_EXPORT_CHIPS"] {
            // the same faces for the chips in the Blender plates (tools/blender_scene.py)
            SlotArt.save(image, path)
            print("CHIPS \(path)")
            exit(0)
        }
        return try Assets.texture(image, device: device)
    }

    static func mesh() -> MeshData {
        let R = Double(radius), h = Double(height), b = 0.0005
        var prof: [(r: Double, y: Double)] = [(0, 0.00012)]
        prof.append((R * 0.62, 0.00012)); prof.append((R * 0.64, 0))
        for k in 0...4 { let a = Double(k) / 4 * .pi / 2; prof.append((R - b + sin(a) * b, b - cos(a) * b)) }
        for k in 0...4 { let a = Double(k) / 4 * .pi / 2; prof.append((R - b + cos(a) * b, h - b + sin(a) * b)) }
        prof += [(R * 0.64, h), (R * 0.62, h - 0.00012), (0, h - 0.00012)]
        return MeshBuilder.lathe(prof, segments: 64, smoothDeg: 50)
    }
}

/// The brass marker the croupier sets on the winning number.
enum Marker {
    static func mesh() -> MeshData {
        MeshBuilder.lathe([(0, 0), (0.0125, 0), (0.013, 0.001), (0.0125, 0.003), (0.0075, 0.005), (0.0042, 0.009),
                           (0.0036, 0.017), (0.0068, 0.022), (0.0070, 0.0245), (0.0050, 0.0275), (0, 0.029)],
                          segments: 64, smoothDeg: 40)
    }
}
