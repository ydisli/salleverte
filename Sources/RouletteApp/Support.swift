import Foundation
import Metal
import MetalKit
import simd
import CoreGraphics
import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Math

extension float4x4 {
    static let identity = matrix_identity_float4x4

    static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> float4x4 {
        let y = 1 / tan(fovY * 0.5)
        let x = y / aspect
        let z = far / (near - far)
        return float4x4(columns: (SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, z, -1), SIMD4(0, 0, z * near, 0)))
    }

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float> = SIMD3(0, 1, 0)) -> float4x4 {
        let f = simd_normalize(target - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return float4x4(columns: (SIMD4(s.x, u.x, -f.x, 0), SIMD4(s.y, u.y, -f.y, 0), SIMD4(s.z, u.z, -f.z, 0),
                                  SIMD4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)))
    }

    /// Rotor rotation: rotor-local angle phi (atan2(z, x)) appears at world angle phi + a.
    static func rotor(_ a: Float) -> float4x4 {
        let c = cos(a), s = sin(a)
        return float4x4(columns: (SIMD4(c, 0, s, 0), SIMD4(0, 1, 0, 0), SIMD4(-s, 0, c, 0), SIMD4(0, 0, 0, 1)))
    }

    /// Rotation about a unit axis (right-handed).
    static func rotation(angle a: Float, axis: SIMD3<Float>) -> float4x4 {
        float4x4(simd_quatf(angle: a, axis: simd_normalize(axis)))
    }

    static func translation(_ t: SIMD3<Float>) -> float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }
}

// MARK: - GPU structs (layout mirrors Shaders.metal)

struct FrameU {
    var viewProj = float4x4.identity
    var view = float4x4.identity
    var shadowViewProj = float4x4.identity
    var cameraPos = SIMD4<Float>.zero
    var keyPos = SIMD4<Float>.zero
    var keyDir = SIMD4<Float>.zero
    var keyColor = SIMD4<Float>.zero
    var fill0Pos = SIMD4<Float>.zero, fill0Color = SIMD4<Float>.zero
    var fill1Pos = SIMD4<Float>.zero, fill1Color = SIMD4<Float>.zero
    var ballPos = SIMD4<Float>.zero
    var params = SIMD4<Float>.zero
    var look = SIMD4<Float>.zero
    var rotor = SIMD4<Float>.zero
    var slot0 = SIMD4<Float>.zero     // reel window centre (xyz), half width
    var slot1 = SIMD4<Float>.zero     // half height, reel lamp brightness, win flicker, number of reels
    var slot2 = SIMD4<Float>.zero     // angular speed of reels 1 to 4
    var slot3 = SIMD4<Float>.zero     // x angular speed of reel 5
    // video screen (texMode 12): reel rect, positions, speeds, lengths, (pos4, speed4, len4, rows), (winMask, hasReels, -, brightness)
    var scr0 = SIMD4<Float>.zero, scr1 = SIMD4<Float>.zero, scr2 = SIMD4<Float>.zero
    var scr3 = SIMD4<Float>.zero, scr4 = SIMD4<Float>.zero, scr5 = SIMD4<Float>.zero
}

struct ObjectU {
    var model = float4x4.identity
    var info = SIMD4<Int32>(0, 0xF, 0, 0)
}

struct MaterialGPU {
    var base: SIMD4<Float>     // rgb, roughness
    var props: SIMD4<Float>    // metallic, clearcoat, coat roughness, texMode
    var extra: SIMD4<Float>    // uvScale, ao mode, specular scale, -
}

/// A soft quad on the felt: mode 0 = contact shadow (multiplied), 1 = highlight (added).
struct DecalU {
    var center = SIMD4<Float>.zero     // xyz, w = mode
    var size = SIMD4<Float>.zero       // half extent x, half extent z, strength, softness
    var color = SIMD4<Float>.zero
}

struct PlateU { var uvTransform = SIMD4<Float>(1, 1, 0, 0); var params = SIMD4<Float>(1, 0, 0, 0) }

struct PostU {
    var dof = SIMD4<Float>.zero
    var res = SIMD4<Float>.zero
    var tone = SIMD4<Float>.zero
    var look = SIMD4<Float>.zero
}

// MARK: - Scene spec (shared with tools/blender_scene.py)

struct SceneSpec: Decodable {
    struct Camera: Decodable {
        var position: [Float]; var target: [Float]
        var focalLengthMM: Float; var sensorWidthMM: Float; var fStop: Float; var focusDistance: Float
        /// Optional exposure for this view (1 when absent), applied to the plate and the live objects alike.
        var exposure: Float?
        var pos: SIMD3<Float> { SIMD3(position[0], position[1], position[2]) }
        var tgt: SIMD3<Float> { SIMD3(target[0], target[1], target[2]) }
        /// Horizontal field of view for the 16:9 plate.
        var hFov: Float { 2 * atan(sensorWidthMM * 0.5 / focalLengthMM) }
    }
    struct Key: Decodable {
        var position: [Float]; var target: [Float]; var color: [Float]
        var blenderPowerW: Float; var radius: Float; var spotAngleDeg: Float; var spotBlend: Float
    }
    struct Size: Decodable { var width: Int; var height: Int }
    struct Layout: Decodable { var halfWidth: Float; var nearZ: Float; var length: Float }
    struct Lamp: Decodable { var position: [Float]; var blenderPowerW: Float; var radius: Float; var spotAngleDeg: Float }
    struct BlackjackSpec: Decodable {
        struct Lamp: Decodable { var position: [Float]; var blenderPowerW: Float; var radius: Float }
        var origin: [Float]; var lamp: Lamp
    }
    var layout: Layout
    var layoutLights: [Lamp]
    var blackjack: BlackjackSpec
    struct CrapsSpec: Decodable { var origin: [Float]; var lamps: [BlackjackSpec.Lamp] }
    var craps: CrapsSpec
    /// Baccarat and Three Card Poker: half-moon tables like blackjack's (origin + pendant).
    var cardTables: [String: BlackjackSpec]?
    struct HoldemSpec: Decodable { var center: [Float]; var a: Float; var b: Float; var lamp: BlackjackSpec.Lamp }
    var holdem: HoldemSpec?
    struct BigSixSpec: Decodable { var origin: [Float]?; var hub: [Float]; var radius: Float; var lamp: BlackjackSpec.Lamp }
    var bigsix: BigSixSpec?
    struct SicBoSpec: Decodable { var origin: [Float]; var lamp: BlackjackSpec.Lamp }
    var sicbo: SicBoSpec?
    var cameras: [String: Camera]
    var keyLight: Key
    var plate: Size
}

// MARK: - Asset loading

enum Assets {
    static let directory: URL = {
        if let env = ProcessInfo.processInfo.environment["ROULETTE_ASSETS"] { return URL(fileURLWithPath: env) }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Assets"),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("Shaders.metal").path) { return res }
        // development: the package's Assets folder, found by walking up from .build/<config>/ (no source path is compiled in)
        var dir = Bundle.main.executableURL?.deletingLastPathComponent()
        while let d = dir, d.path != "/" {
            let a = d.appendingPathComponent("Assets")
            if FileManager.default.fileExists(atPath: a.appendingPathComponent("scene_spec.json").path) { return a }
            dir = d.deletingLastPathComponent()
        }
        return Bundle.main.resourceURL?.appendingPathComponent("Assets") ?? URL(fileURLWithPath: "Assets")
    }()

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    static func spec() throws -> SceneSpec {
        try JSONDecoder().decode(SceneSpec.self, from: Data(contentsOf: url("scene_spec.json")))
    }

    /// A picture drawn in memory, as a texture. MetalKit's loader ignores its sRGB option for these and hands
    /// back undecoded colour, which made every print, card and chip look chalky; so the upload is done here.
    static func texture(_ image: CGImage, device: MTLDevice) throws -> MTLTexture {
        // the simulator's Metal stops at 8192 a side (devices at 16384); a longer reel strip is printed smaller
        // rather than refused, which would end the app
        #if targetEnvironment(simulator)
        let limit = 8192
        #else
        let limit = 16384
        #endif
        let s = min(1, Double(limit) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * s)), h = max(1, Int(Double(image.height) * s))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead; d.storageMode = .private
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let t = device.makeTexture(descriptor: d), let bytes = { ctx.setBlendMode(.copy); ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return ctx.data }(),
              let buf = device.makeBuffer(bytes: bytes, length: w * h * 4, options: .storageModeShared),
              let cb = device.makeCommandQueue()?.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else {
            throw NSError(domain: "Assets", code: 3, userInfo: [NSLocalizedDescriptionKey: "no texture for a \(w) x \(h) picture"])
        }
        blit.copy(from: buf, sourceOffset: 0, sourceBytesPerRow: w * 4, sourceBytesPerImage: w * h * 4, sourceSize: MTLSize(width: w, height: h, depth: 1),
                  to: t, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.generateMipmaps(for: t)
        blit.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        return t
    }

    /// The picture behind a camera: BC6H blocks packed by tools/pack_plates.swift ("RPB6", w, h, 0), an eighth of
    /// the size of the raw half floats it falls back to.
    static func loadPlate(_ name: String, device: MTLDevice) throws -> MTLTexture {
        guard let data = try? Data(contentsOf: url("plates/\(name).rpb"), options: .alwaysMapped), data.prefix(4) == Data("RPB6".utf8) else {
            return try loadRPLT("plate_\(name).rplt", device: device, mipmapped: false)
        }
        let w = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) }), h = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self) })
        guard device.supportsBCTextureCompression, ProcessInfo.processInfo.environment["ROULETTE_NO_BC"] == nil else { return PlateDecoder.texture(data, w, h, device) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bc6H_rgbuFloat, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        let t = device.makeTexture(descriptor: d)!
        data.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress! + 16, bytesPerRow: (w + 3) / 4 * 16) }
        return t
    }

    /// Raw half-float RGBA written by tools/blender_scene.py ("RPLT", w, h, 4, data top row first).
    static func loadRPLT(_ name: String, device: MTLDevice, mipmapped: Bool) throws -> MTLTexture {
        let data = try Data(contentsOf: url(name), options: .alwaysMapped)
        precondition(data.prefix(4) == Data("RPLT".utf8), "bad plate header in \(name)")
        let w = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) })
        let h = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self) })
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: mipmapped)
        d.usage = [.shaderRead]
        d.storageMode = .shared
        let tex = device.makeTexture(descriptor: d)!
        data.withUnsafeBytes { raw in
            tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                        withBytes: raw.baseAddress!.advanced(by: 16), bytesPerRow: w * 8)
        }
        return tex
    }

    /// Number ring + pocket colours. u = rotor angle / 2pi (pocket k spans [k/37, (k+1)/37)).
    /// v in [0, 0.7]: number ring from outer edge (0) to inner edge (0.7). v ~ 0.88: pocket floor colour.
    static func makeRingTexture(device: MTLDevice) throws -> MTLTexture {
        let W = 8192, H = 512
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)   // y down = v
        let seg = CGFloat(W) / 37
        let red = CGColor(srgbRed: 0.62, green: 0.035, blue: 0.035, alpha: 1)
        let black = CGColor(srgbRed: 0.05, green: 0.048, blue: 0.05, alpha: 1)
        let green = CGColor(srgbRed: 0.02, green: 0.36, blue: 0.16, alpha: 1)
        let ivory = CGColor(srgbRed: 0.96, green: 0.93, blue: 0.86, alpha: 1)
        let gold = CGColor(srgbRed: 0.85, green: 0.68, blue: 0.38, alpha: 1)
        let font = CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, 300, nil)
        for k in 0..<37 {
            let n = EuropeanRouletteBridge.order[k]
            let col = n == 0 ? green : (EuropeanRouletteBridge.isRed(n) ? red : black)
            let x0 = CGFloat(k) * seg
            ctx.setFillColor(col)
            ctx.fill(CGRect(x: x0, y: 0, width: seg + 1, height: CGFloat(H) * 0.72))
            ctx.fill(CGRect(x: x0, y: CGFloat(H) * 0.78, width: seg + 1, height: CGFloat(H) * 0.22))
            // number: tops point to the wheel centre (+v), reading left-to-right for a viewer outside
            let attr = NSAttributedString(string: "\(n)", attributes: [.font: font, .foregroundColor: ivory])
            let line = CTLineCreateWithAttributedString(attr)
            let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.saveGState()
            ctx.translateBy(x: x0 + seg / 2, y: CGFloat(H) * 0.36)
            ctx.rotate(by: .pi)
            let sx = min(0.92, (seg * 0.80) / b.width)
            ctx.scaleBy(x: sx * 1.0, y: -1.0)
            ctx.textPosition = CGPoint(x: -b.midX, y: -b.midY)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
            // gold separators
            ctx.setFillColor(gold)
            ctx.fill(CGRect(x: x0 - 2, y: 0, width: 4, height: CGFloat(H) * 0.72))
        }
        // thin gold borders of the ring
        ctx.setFillColor(gold)
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(W), height: 7))
        ctx.fill(CGRect(x: 0, y: CGFloat(H) * 0.72 - 7, width: CGFloat(W), height: 7))
        return try Assets.texture(ctx.makeImage()!, device: device)
    }
}

import RouletteCore
enum EuropeanRouletteBridge {
    static let order = EuropeanRoulette.wheelOrder
    static func isRed(_ n: Int) -> Bool { EuropeanRoulette.colour(of: n) == .red }
}
