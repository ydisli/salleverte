import Foundation
import Metal

/// Unpacks a background picture for the graphics chips that cannot read its blocks themselves (iPads before the
/// M1). Only the four one-region modes tools/pack_plates.swift writes.
enum PlateDecoder {
    private static let weights: [Int32] = [0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64]

    static func texture(_ data: Data, _ w: Int, _ h: Int, _ device: MTLDevice) -> MTLTexture {
        let bw = w / 4, bh = h / 4
        var out = [UInt32](repeating: 0, count: w * h)
        data.withUnsafeBytes { raw in
            out.withUnsafeMutableBufferPointer { o in
                nonisolated(unsafe) let raw = raw, o = o
                DispatchQueue.concurrentPerform(iterations: bh) { by in
                    for bx in 0..<bw {
                        let p = 16 + (by * bw + bx) * 16
                        block(raw.loadUnaligned(fromByteOffset: p, as: UInt64.self), raw.loadUnaligned(fromByteOffset: p + 8, as: UInt64.self)) { x, y, v in
                            o[(by * 4 + y) * w + bx * 4 + x] = v
                        }
                    }
                }
            }
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgb9e5Float, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead; d.storageMode = .shared
        let t = device.makeTexture(descriptor: d)!
        out.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
        return t
    }

    @inline(__always) private static func block(_ lo: UInt64, _ hi: UInt64, _ put: (Int, Int, UInt32) -> Void) {
        var at: UInt64 = 0
        func bits(_ n: UInt64) -> Int32 {
            defer { at += n }
            let v = at >= 64 ? hi >> (at - 64) : (at == 0 ? lo : lo >> at | hi << (64 - at))
            return Int32(truncatingIfNeeded: v & ((1 << n) - 1))
        }
        let (size, delta): (Int32, Int32) = switch bits(5) { case 0x0F: (16, 4); case 0x0B: (12, 8); case 0x07: (11, 9); default: (10, 10) }
        var a = SIMD3<Int32>(bits(10), bits(10), bits(10)), b = SIMD3<Int32>.zero
        for k in 0..<3 {
            var d = bits(UInt64(delta))
            if delta == size { b[k] = d; continue }
            var h = size - 1
            while h >= 10 { a[k] |= bits(1) << h; h -= 1 }
            if d >> (delta - 1) == 1 { d -= 1 << delta }
            b[k] = (a[k] + d) & ((1 << size) - 1)
        }
        func open(_ q: Int32) -> Int32 { size >= 15 || q == 0 ? q : q == (1 << size) - 1 ? 65535 : ((q << 16) + 0x8000) >> size }
        let A = SIMD3(open(a.x), open(a.y), open(a.z)), B = SIMD3(open(b.x), open(b.y), open(b.z))
        for i in 0..<16 {
            let w = weights[Int(bits(i == 0 ? 3 : 4))]
            var c = SIMD3<Float>.zero
            for k in 0..<3 { c[k] = Float(Float16(bitPattern: UInt16(((((A[k] * (64 - w) + B[k] * w + 32) >> 6) * 31) >> 6)))) }
            put(i & 3, i >> 2, pack(c))
        }
    }

    /// Three 9-bit mantissas over one 5-bit exponent.
    @inline(__always) private static func pack(_ c: SIMD3<Float>) -> UInt32 {
        let top = min(max(c.x, c.y, c.z), 65408)
        guard top > 1e-7 else { return 0 }
        var e = max(-16, Int(top.exponent)) + 16
        var scale = Float(sign: .plus, exponent: 24 - e, significand: 1)
        if (top * scale).rounded() >= 512 { e += 1; scale /= 2 }
        func m(_ v: Float) -> UInt32 { UInt32(min(511, max(0, (v * scale).rounded()))) }
        return m(c.x) | m(c.y) << 9 | m(c.z) << 18 | UInt32(e) << 27
    }
}
