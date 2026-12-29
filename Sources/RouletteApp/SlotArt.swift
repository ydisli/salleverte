#if os(macOS)
import AppKit
#else
import UIKit
#endif
import ImageIO
import CoreGraphics
import CoreText
import SlotCore
import VideoSlotCore

/// Printed and on-screen art for the slot machines, drawn with CoreGraphics at start-up from the same
/// strips the rules use (so the pictures can never disagree with the maths). All contexts are y-down.
enum SlotArt {
    static let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    static func canvas(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
        c.setShouldAntialias(true); c.interpolationQuality = .high
        return c
    }

    static func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    /// Centred single-line text. `gradient` fills the glyphs with a vertical gradient (top to bottom).
    static func text(_ c: CGContext, _ s: String, _ p: CGPoint, size: CGFloat, font: String, fill: CGColor,
                     stroke: CGColor? = nil, strokeW: CGFloat = 0, tracking: CGFloat = 0, gradient: [CGColor]? = nil,
                     shadow: CGFloat = 0) {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .kern: tracking, .foregroundColor: fill]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        // glyph outlines as one path, so they can be filled with gradients and stroked
        let path = CGMutablePath()
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        for run in runs {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
            let rf = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            for i in 0..<n {
                if let g = CTFontCreatePathForGlyph(rf, glyphs[i], nil) {
                    path.addPath(g, transform: CGAffineTransform(translationX: pos[i].x - b.midX, y: pos[i].y - b.midY))
                }
            }
        }
        c.saveGState()
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: 1, y: -1)
        if shadow > 0 {
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: -shadow * 0.5), blur: shadow, color: col(0, 0, 0, 0.75))
            c.addPath(path); c.setFillColor(fill); c.fillPath()
            c.restoreGState()
        }
        if let st = stroke, strokeW > 0 {
            c.addPath(path); c.setStrokeColor(st); c.setLineWidth(strokeW * 2); c.setLineJoin(.round); c.strokePath()
        }
        if let g = gradient {
            c.saveGState()
            c.addPath(path); c.clip()
            let gr = CGGradient(colorsSpace: cs, colors: g as CFArray, locations: nil)!
            c.drawLinearGradient(gr, start: CGPoint(x: 0, y: b.height / 2), end: CGPoint(x: 0, y: -b.height / 2), options: [])
            c.restoreGState()
        } else {
            c.addPath(path); c.setFillColor(fill); c.fillPath()
        }
        c.restoreGState()
    }

    static func radial(_ c: CGContext, _ center: CGPoint, _ r: CGFloat, _ colors: [CGColor], _ locs: [CGFloat]? = nil, focus: CGPoint? = nil) {
        let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
        c.drawRadialGradient(g, startCenter: focus ?? center, startRadius: 0, endCenter: center, endRadius: r, options: [.drawsAfterEndLocation])
    }

    static func linear(_ c: CGContext, _ a: CGPoint, _ b: CGPoint, _ colors: [CGColor], _ locs: [CGFloat]? = nil) {
        let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
        c.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Fill a path with a gradient (clip, then paint).
    static func fill(_ c: CGContext, _ p: CGPath, radial center: CGPoint, _ r: CGFloat, _ colors: [CGColor], focus: CGPoint? = nil, _ locs: [CGFloat]? = nil) {
        c.saveGState(); c.addPath(p); c.clip(); radial(c, center, r, colors, locs, focus: focus); c.restoreGState()
    }
    static func fill(_ c: CGContext, _ p: CGPath, linear a: CGPoint, _ b: CGPoint, _ colors: [CGColor], _ locs: [CGFloat]? = nil) {
        c.saveGState(); c.addPath(p); c.clip(); linear(c, a, b, colors, locs); c.restoreGState()
    }

    static func image(_ c: CGContext) -> CGImage { c.makeImage()! }

    static func save(_ img: CGImage, _ path: String) {
        let type = (path.hasSuffix(".jpg") ? "public.jpeg" : "public.png") as CFString
        guard let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, type, 1, nil) else { return }
        CGImageDestinationAddImage(d, img, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        CGImageDestinationFinalize(d)
    }

    static func roundRect(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: min(k, r.width / 2, r.height / 2), cornerHeight: min(k, r.width / 2, r.height / 2), transform: nil) }
}
