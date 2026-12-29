import Foundation
@preconcurrency import Metal
import MetalKit
import simd
import os
import RouletteCore
import SlotCore
import VideoSlotCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Hybrid renderer: a pre-rendered, pre-blurred background plate + a live, physically shaded wheel.
@MainActor
final class Renderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let model: GameModel
    let spec: SceneSpec

    // pipelines
    private var mainPSO: MTLRenderPipelineState!
    /// The same shading for the wheel's own parts, without coverage writes, so hidden layers are never traced;
    /// and the same again built without tracing, for when the chip cannot afford a ray (the code for rays alone
    /// makes the shader several times slower, even where it traces nothing).
    private var wheelPSO: MTLRenderPipelineState!
    private var wheelPlainPSO: MTLRenderPipelineState!
    private var platePSO: MTLRenderPipelineState!
    private var shadowPSO: MTLRenderPipelineState!
    private var finalPSO: MTLRenderPipelineState!
    private var depthLess: MTLDepthStencilState!
    private var depthOff: MTLDepthStencilState!
    private var depthTestOnly: MTLDepthStencilState!
    private var decalMulPSO, decalAddPSO: MTLRenderPipelineState!
    private var kDofPrep, kDofGather, kComposite, kBloomDown, kBloomUp, kTileMax: MTLComputePipelineState!

    // static resources
    private var meshes: [GPUMesh] = []
    private var ballMesh: GPUMesh!
    private var chipMesh, markerMesh: GPUMesh!
    private var chipAtlas: MTLTexture!
    private var cardMesh: GPUMesh!
    private var cardAtlas: MTLTexture!
    /// The blackjack table's cards and chips are drawn too: it stands in the same room.
    var blackjack: BlackjackModel?
    /// The machines: only the one the camera is at is drawn live (its reels and lever, or its screen).
    weak var casino: CasinoModel?
    private struct ReelGPU { var reel, rod, knob: GPUMesh; var strip: MTLTexture }
    private var reelGPU: [String: ReelGPU] = [:]
    /// Bound where a frame has no strip or screen of its own.
    private var blank: MTLTexture!
    /// Sic Bo's cage and dice, and the Big Six wheel: live at their own cameras only.
    var sicbo: SicBoModel?
    var bigsix: BigSixModel?
    private var cageMesh, crankMesh, wheelFace, wheelRim, wheelBrass, wheelPegs, flapperMesh: GPUMesh?
    private var wheelPrint: MTLTexture?
    private func propMeshes() {
        guard cageMesh == nil else { return }
        cageMesh = upload(SicBoModel.cageMesh(), .brass, .stator)
        crankMesh = upload(SicBoModel.crankMesh(), .brass, .stator)
        if let b = bigsix {
            wheelFace = upload(b.faceMesh(), .wheelFace, .stator)
            let tr = b.trimMeshes()
            wheelRim = upload(tr.rim, .lacquer, .stator)
            wheelBrass = upload(tr.brass, .brass, .stator)
            wheelPegs = upload(tr.pegs, .nickel, .stator)
            flapperMesh = upload(BigSixModel.flapperMesh(), .leather, .stator)
            wheelPrint = try? Assets.texture(BigSixModel.faceImage(), device: device)
        }
    }
    private struct ScreenGPU { var mesh: GPUMesh; var overlay: MTLTexture; var version = -1; var credits = -1; var strip: MTLTexture?; var rows: Float = 1 }
    private var screenGPU: [String: ScreenGPU] = [:]
    private func screenResources(_ g: any ScreenGame) -> ScreenGPU {
        var r: ScreenGPU
        if let have = screenGPU[g.camera] { r = have } else {
            if screenGPU.count >= 4 { screenGPU.removeAll() }       // the symbol strips are large; keep the last few machines'
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: ScreenArt.W, height: ScreenArt.H, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            r = ScreenGPU(mesh: upload(g.frame.mesh(), .screen, .stator), overlay: device.makeTexture(descriptor: d)!)
            if let (img, rows) = g.strip() { r.strip = try? Assets.texture(img, device: device); r.rows = Float(rows) }
        }
        if r.version != g.overlayVersion || r.credits != g.wallet.balance {
            let img = g.overlay()
            if let data = img.dataProvider?.data, let bytes = CFDataGetBytePtr(data) {
                r.overlay.replace(region: MTLRegionMake2D(0, 0, ScreenArt.W, ScreenArt.H), mipmapLevel: 0,
                                  withBytes: bytes, bytesPerRow: img.bytesPerRow)
            }
            r.version = g.overlayVersion
            r.credits = g.wallet.balance
        }
        screenGPU[g.camera] = r
        return r
    }
    private func reelResources(_ s: SlotModel) -> ReelGPU {
        let m = s.machine
        if let g = reelGPU[m.id] { return g }
        let g = ReelGPU(reel: upload(m.reelMesh(), .reel, .stator), rod: upload(m.rodMesh(), .nickel, .stator),
                        knob: upload(m.knobMesh(), .knob, .stator), strip: (try? Assets.texture(ReelPrint.strip(m.id), device: device)) ?? blank)
        reelGPU[m.id] = g
        return g
    }
    /// The craps table's dice, puck and chips.
    var craps: CrapsModel?
    /// Baccarat and Three Card Poker: their cards and chips, wherever the camera is.
    var cardTables: [any LiveCardTable] = []
    private var dieMesh: GPUMesh!
    private var materials: MTLBuffer!
    private var plates: [String: MTLTexture] = [:]
    /// The pictures in memory, the one seen last at the end.
    private var plateOrder: [String] = []
    /// Pictures read ahead on a background queue, waiting to be used (guarded by its lock).
    private let platesAhead = OSAllocatedUnfairLock<[String: MTLTexture]>(uncheckedState: [:])
    private var platesAsked: Set<String> = []
    private let plateQueue = DispatchQueue(label: "plates ahead", qos: .utility)

    /// The views a player moves between without a word from the menu: the next one is read before it is needed,
    /// so pressing Spin (betting to wheel) never waits on the disk inside a frame.
    private static let plateGroups: [[String]] = [["betting", "table", "wheel"], ["craps", "dice"], ["bigsix", "bigsix_wheel"],
                                                   ["lobby", "lobby_cards", "lobby_poker", "lobby_machines", "lobby_video"]]

    private func readAhead(around name: String) {
        let cap = device.supportsBCTextureCompression ? 12 : 4
        platesAhead.withLockUnchecked { ahead in for k in Array(ahead.keys) where plates[k] != nil { ahead[k] = nil } }   // read twice: keep one
        guard let group = Self.plateGroups.first(where: { $0.contains(name) }), group.count < cap else { return }
        for n in group where plates[n] == nil && !platesAsked.contains(n) {
            platesAsked.insert(n)
            plateQueue.async { [device, platesAhead] in
                guard let t = try? Assets.loadPlate(n, device: device) else { return }
                platesAhead.withLockUnchecked { $0[n] = t }
            }
        }
    }
    private var prefiltered: MTLTexture!
    private var irradiance: MTLTexture!
    private var wood: MTLTexture!
    private var woodBurl, woodStraight, woodBook: MTLTexture!
    private var photoWood = (burl: false, straight: false, book: false)
    private var ring: MTLTexture!
    private var shadowMap: MTLTexture!
    private var linearRepeat, linearClamp, shadowCmp: MTLSamplerState!
    private let prefilterLevels = 7
    /// The wheel as traced geometry: one acceleration structure for the bowl, one for the rotor, one for the ball.
    private var wheelBLAS: [MTLAccelerationStructure] = []
    /// Each triangle's normals, texture place and material, read by the traced rays: it has to be resident wherever they run.
    private var wheelTriData: [MTLBuffer] = []
    /// How many rays the wheel's reflections get, from what the last frames cost (stills always get them all).
    private let rayBudget = RayBudget(fixedFull: Review.on && PerfLog.shared == nil)
    private var wheelTLAS: [MTLAccelerationStructure] = []
    private var wheelInstances: [MTLBuffer] = []
    private var tlasScratch: MTLBuffer!
    private var tlasIndex = 0
    private var wheelAO: [MTLBuffer] = []
    private var noAO: MTLBuffer!
    /// The wheel's own reflections are traced where the graphics chip can; elsewhere the room's light stands in.
    private let traces: Bool
    /// View depth of the live parts, for the depth of field. The iPad's older chips cannot average 32-bit floats.
    #if os(macOS)
    private let auxFormat = MTLPixelFormat.rg32Float
    #else
    private let auxFormat = MTLPixelFormat.rg16Float
    #endif

    // size-dependent targets
    private var size = CGSize.zero
    private var msaaColor, msaaAux, msaaDepth, hdr, aux, dofPrep, dofOut, composite, prev, tiles: MTLTexture!
    private var bloomDown: [MTLTexture] = []
    private var bloomUp: [MTLTexture] = []

    // camera state
    var mouse = SIMD2<Float>.zero              // -1...1, set by the view
    /// Whether the pointer is on the picture: always with a mouse, only while a finger is down on the iPad.
    var pointing = !UI.touch
    private var smoothMouse = SIMD2<Float>.zero
    private var currentCamera = "table"
    private var crossfade: Float = 0
    private var lastTime = 0.0
    private var lastBall = SIMD3<Float>.zero
    var exposure: Float = 1.0
    /// Last frame's camera, for turning the pointer into a point on the felt.
    private var lastInvViewProj = float4x4.identity
    private var lastViewProj = float4x4.identity
    private var lastEye = SIMD3<Float>.zero
    var frameTimeMS: Double = 0
    /// ROULETTE_SNAP="path.png@seconds": write the frame at that time to a PNG, then quit (for review).
    var snapshot: (path: String, at: Double)?
    /// Snapshot this many seconds after the payout starts instead (ROULETTE_SNAP=path@p1.2).
    var snapshotAfterPayout: Double?
    private var snapshotTaken = false

    init(view: MTKView, model: GameModel) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw NSError(domain: "Roulette", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Metal device"]) }
        self.device = device
        self.queue = device.makeCommandQueue()!
        self.traces = device.supportsRaytracing && ProcessInfo.processInfo.environment["ROULETTE_NO_TRACE"] == nil
        self.model = model
        self.spec = try Assets.spec()
        super.init()
        view.device = device
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.depthStencilPixelFormat = .invalid
        view.sampleCount = 1
        #if os(macOS)
        view.preferredFramesPerSecond = 120
        #else
        view.preferredFramesPerSecond = 60
        #endif
        view.framebufferOnly = true
        try buildPipelines(view: view)
        try loadResources()
    }

    // MARK: setup

    private func buildPipelines(view: MTKView) throws {
        #if os(macOS)
        let src = try String(contentsOf: Assets.url("Shaders.metal"), encoding: .utf8)
        let lib = try device.makeLibrary(source: src, options: { let o = MTLCompileOptions(); o.mathMode = .fast; return o }())
        #else
        guard let lib = device.makeDefaultLibrary() else { throw NSError(domain: "Roulette", code: 2, userInfo: [NSLocalizedDescriptionKey: "No shaders in the app"]) }
        #endif
        let constants = MTLFunctionConstantValues()
        var traced = traces
        constants.setConstantValue(&traced, type: .bool, index: 0)
        #if os(macOS)
        var fewRays = ProcessInfo.processInfo.environment["ROULETTE_FEW_RAYS"] != nil
        #else
        var fewRays = !device.supportsFamily(.apple9)
        #endif
        constants.setConstantValue(&fewRays, type: .bool, index: 1)
        var allParts = true
        constants.setConstantValue(&allParts, type: .bool, index: 2)

        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "vs_main")
        d.fragmentFunction = try lib.makeFunction(name: "fs_main", constantValues: constants)
        d.colorAttachments[0].pixelFormat = .rgba16Float
        d.colorAttachments[1].pixelFormat = auxFormat
        d.depthAttachmentPixelFormat = .depth32Float
        d.rasterSampleCount = 4
        mainPSO = try device.makeRenderPipelineState(descriptor: d)
        allParts = false
        constants.setConstantValue(&allParts, type: .bool, index: 2)
        d.fragmentFunction = try lib.makeFunction(name: "fs_main", constantValues: constants)
        wheelPSO = try device.makeRenderPipelineState(descriptor: d)
        var untraced = false
        constants.setConstantValue(&untraced, type: .bool, index: 0)
        d.fragmentFunction = try lib.makeFunction(name: "fs_main", constantValues: constants)
        wheelPlainPSO = try device.makeRenderPipelineState(descriptor: d)

        d.vertexFunction = lib.makeFunction(name: "vs_fullscreen")
        d.fragmentFunction = lib.makeFunction(name: "fs_plate")
        platePSO = try device.makeRenderPipelineState(descriptor: d)

        // decals over the plate: contact shadows multiply, highlights add; never touch the DOF aux target
        d.vertexFunction = lib.makeFunction(name: "vs_decal")
        d.fragmentFunction = lib.makeFunction(name: "fs_decal")
        d.colorAttachments[1].writeMask = []
        d.colorAttachments[0].isBlendingEnabled = true
        d.colorAttachments[0].rgbBlendOperation = .add; d.colorAttachments[0].alphaBlendOperation = .add
        d.colorAttachments[0].sourceRGBBlendFactor = .destinationColor; d.colorAttachments[0].destinationRGBBlendFactor = .zero
        d.colorAttachments[0].sourceAlphaBlendFactor = .zero; d.colorAttachments[0].destinationAlphaBlendFactor = .one
        decalMulPSO = try device.makeRenderPipelineState(descriptor: d)
        d.colorAttachments[0].sourceRGBBlendFactor = .one; d.colorAttachments[0].destinationRGBBlendFactor = .one
        decalAddPSO = try device.makeRenderPipelineState(descriptor: d)

        let s = MTLRenderPipelineDescriptor()
        s.vertexFunction = lib.makeFunction(name: "vs_shadow")
        s.depthAttachmentPixelFormat = .depth32Float
        shadowPSO = try device.makeRenderPipelineState(descriptor: s)

        let f = MTLRenderPipelineDescriptor()
        f.vertexFunction = lib.makeFunction(name: "vs_fullscreen")
        f.fragmentFunction = lib.makeFunction(name: "fs_final")
        f.colorAttachments[0].pixelFormat = view.colorPixelFormat
        finalPSO = try device.makeRenderPipelineState(descriptor: f)

        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .less
        ds.isDepthWriteEnabled = true
        depthLess = device.makeDepthStencilState(descriptor: ds)
        ds.depthCompareFunction = .less
        ds.isDepthWriteEnabled = false
        depthTestOnly = device.makeDepthStencilState(descriptor: ds)
        ds.depthCompareFunction = .always
        ds.isDepthWriteEnabled = false
        depthOff = device.makeDepthStencilState(descriptor: ds)

        func k(_ n: String) throws -> MTLComputePipelineState { try device.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
        kDofPrep = try k("k_dof_prep"); kDofGather = try k("k_dof_gather"); kComposite = try k("k_composite")
        kBloomDown = try k("k_bloom_down"); kBloomUp = try k("k_bloom_up"); kTileMax = try k("k_tilemax")

        // precompute pass kernels (used once)
        let kPrefilter = try k("k_prefilter"), kIrr = try k("k_irradiance"), kWood = try k("k_wood")
        precompute = (kPrefilter, kIrr, kWood)
        kVeneer = try k("k_veneer")
        if traces { kBakeAO = try k("k_bake_ao") }
    }
    private var kVeneer, kBakeAO: MTLComputePipelineState!

    // MARK: the traced wheel

    private func buildTracedWheel(_ parts: [(MeshData, Mat, Transform)]) {
        var one: Float = 1
        noAO = device.makeBuffer(bytes: &one, length: 4)!
        guard traces else {
            wheelAO = parts.map { p in device.makeBuffer(bytes: [Float](repeating: 1, count: p.0.v.count / 8), length: p.0.v.count / 2, options: .storageModeShared)! }
            return
        }
        func blas(_ ms: [(MeshData, Mat)]) -> MTLAccelerationStructure {
            var pos: [Float] = [], tri: [Float] = []
            for (m, mat) in ms {
                for k in stride(from: 0, to: m.i.count, by: 3) {
                    let c = (0..<3).map { Int(m.i[k + $0]) * 8 }
                    for v in c { pos += m.v[v..<(v + 3)] }
                    for v in c { tri += m.v[(v + 3)..<(v + 6)] }
                    for v in c { tri += m.v[(v + 6)..<(v + 8)] }
                    tri.append(Float(bitPattern: UInt32(mat.rawValue)))
                }
            }
            let g = MTLAccelerationStructureTriangleGeometryDescriptor()
            g.vertexBuffer = device.makeBuffer(bytes: pos, length: pos.count * 4)
            g.vertexStride = 12; g.vertexFormat = .float3
            g.triangleCount = pos.count / 9
            let triData = device.makeBuffer(bytes: tri, length: tri.count * 4)!
            wheelTriData.append(triData)
            g.primitiveDataBuffer = triData
            g.primitiveDataStride = 64; g.primitiveDataElementSize = 64
            g.opaque = true
            let d = MTLPrimitiveAccelerationStructureDescriptor()
            d.geometryDescriptors = [g]
            return build(d)
        }
        func build(_ d: MTLAccelerationStructureDescriptor) -> MTLAccelerationStructure {
            let sz = device.accelerationStructureSizes(descriptor: d)
            let a = device.makeAccelerationStructure(size: sz.accelerationStructureSize)!
            let sc = device.makeBuffer(length: max(sz.buildScratchBufferSize, 16), options: .storageModePrivate)!
            let cb = queue.makeCommandBuffer()!, e = cb.makeAccelerationStructureCommandEncoder()!
            e.build(accelerationStructure: a, descriptor: d, scratchBuffer: sc, scratchBufferOffset: 0)
            e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            return a
        }
        wheelBLAS = [blas(parts.filter { $0.2 == .stator }.map { ($0.0, $0.1) }), blas(parts.filter { $0.2 == .rotor }.map { ($0.0, $0.1) }),
                     blas([(MeshBuilder.sphere(radius: Float(WheelSpec.ballRadius)), .ball)])]
        for _ in 0..<3 { wheelInstances.append(device.makeBuffer(length: 3 * MemoryLayout<MTLAccelerationStructureInstanceDescriptor>.stride, options: .storageModeShared)!) }
        let sz = device.accelerationStructureSizes(descriptor: tlasDescriptor(0))
        for _ in 0..<3 { wheelTLAS.append(device.makeAccelerationStructure(size: sz.accelerationStructureSize)!) }
        tlasScratch = device.makeBuffer(length: max(sz.buildScratchBufferSize, 16), options: .storageModePrivate)!

        // occlusion per vertex, with the rotor at rest (its pockets repeat, so turning changes nothing that matters)
        let cb = queue.makeCommandBuffer()!
        let scene = encodeTracedWheel(cb, rotor: 0, ball: SIMD3(0, 5, 0))
        let e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(kBakeAO)
        e.setAccelerationStructure(scene, bufferIndex: 2)
        for b in wheelBLAS { e.useResource(b, usage: .read) }
        for (k, m) in meshes.enumerated() {
            let n = parts[k].0.v.count / 8
            let ao = device.makeBuffer(length: n * 4, options: .storageModeShared)!
            e.setBuffer(m.vb, offset: 0, index: 0); e.setBuffer(ao, offset: 0, index: 1)
            e.dispatchThreads(MTLSize(width: n, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
            wheelAO.append(ao)
        }
        e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    }

    private func tlasDescriptor(_ i: Int) -> MTLInstanceAccelerationStructureDescriptor {
        let d = MTLInstanceAccelerationStructureDescriptor()
        d.instancedAccelerationStructures = wheelBLAS
        d.instanceCount = 3
        d.instanceDescriptorBuffer = wheelInstances[i]
        return d
    }

    /// This frame's scene: the rotor turned, the ball where it is.
    private func encodeTracedWheel(_ cb: MTLCommandBuffer, rotor: Float, ball: SIMD3<Float>) -> MTLAccelerationStructure {
        tlasIndex = (tlasIndex + 1) % 3
        let p = wheelInstances[tlasIndex].contents().bindMemory(to: MTLAccelerationStructureInstanceDescriptor.self, capacity: 3)
        for (k, m) in [float4x4.identity, float4x4.rotor(rotor), float4x4.translation(ball)].enumerated() {
            var t = MTLPackedFloat4x3()
            t.columns.0 = MTLPackedFloat3Make(m.columns.0.x, m.columns.0.y, m.columns.0.z)
            t.columns.1 = MTLPackedFloat3Make(m.columns.1.x, m.columns.1.y, m.columns.1.z)
            t.columns.2 = MTLPackedFloat3Make(m.columns.2.x, m.columns.2.y, m.columns.2.z)
            t.columns.3 = MTLPackedFloat3Make(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            p[k] = MTLAccelerationStructureInstanceDescriptor(transformationMatrix: t, options: .opaque, mask: k == 2 ? 4 : 1,
                                                              intersectionFunctionTableOffset: 0, accelerationStructureIndex: UInt32(k))
        }
        let e = cb.makeAccelerationStructureCommandEncoder()!
        e.build(accelerationStructure: wheelTLAS[tlasIndex], descriptor: tlasDescriptor(tlasIndex), scratchBuffer: tlasScratch, scratchBufferOffset: 0)
        e.endEncoding()
        return wheelTLAS[tlasIndex]
    }
    private var precompute: (MTLComputePipelineState, MTLComputePipelineState, MTLComputePipelineState)!

    private func sampler(_ addr: MTLSamplerAddressMode, compare: Bool = false) -> MTLSamplerState {
        let d = MTLSamplerDescriptor()
        d.minFilter = .linear; d.magFilter = .linear; d.mipFilter = .linear
        d.sAddressMode = addr; d.tAddressMode = addr
        d.maxAnisotropy = compare ? 1 : 16
        if compare { d.compareFunction = .lessEqual; d.mipFilter = .notMipmapped }
        return device.makeSamplerState(descriptor: d)!
    }

    /// The picture behind a camera, read the first time the player goes there.
    private func plate(_ name: String) -> MTLTexture {
        if let p = plates[name] { plateOrder.removeAll { $0 == name }; plateOrder.append(name); return p }
        while plateOrder.count >= (device.supportsBCTextureCompression ? 12 : 4) {
            let gone = plateOrder.removeFirst(); plates[gone] = nil; platesAsked.remove(gone)
        }
        plateOrder.append(name)
        defer { readAhead(around: name) }
        if let ready = platesAhead.withLockUnchecked({ $0.removeValue(forKey: name) }) { plates[name] = ready; return ready }
        let readStart = CACurrentMediaTime()
        defer { PerfLog.shared?.readInFrame((CACurrentMediaTime() - readStart) * 1000) }
        let p = (try? Assets.loadPlate(name, device: device)) ?? {
            // a camera added before its plate is rendered: a dark stand-in, so the art export still runs
            print("warning: no plate for \(name); run ./run.sh --plates")
            return blank
        }()
        plates[name] = p
        return p
    }

    private func loadResources() throws {
        linearRepeat = sampler(.repeat)
        linearClamp = sampler(.clampToEdge)
        shadowCmp = sampler(.clampToEdge, compare: true)

        let env = try Assets.loadRPLT("env.rplt", device: device, mipmapped: true)
        ring = try Assets.makeRingTexture(device: device)

        // GPU textures produced by kernels
        let pd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 1024, height: 512, mipmapped: true)
        pd.mipmapLevelCount = prefilterLevels
        pd.usage = [.shaderRead, .shaderWrite, .pixelFormatView]
        pd.storageMode = .private
        prefiltered = device.makeTexture(descriptor: pd)!
        let id = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 128, height: 64, mipmapped: false)
        id.usage = [.shaderRead, .shaderWrite]; id.storageMode = .private
        irradiance = device.makeTexture(descriptor: id)!
        let wd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 2048, height: 2048, mipmapped: true)
        wd.usage = [.shaderRead, .shaderWrite]; wd.storageMode = .private
        wood = device.makeTexture(descriptor: wd)!
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 2048, height: 2048, mipmapped: false)
        sd.usage = [.renderTarget, .shaderRead]; sd.storageMode = .private
        shadowMap = device.makeTexture(descriptor: sd)!

        let cb = queue.makeCommandBuffer()!
        let blit = cb.makeBlitCommandEncoder()!
        blit.generateMipmaps(for: env)
        blit.endEncoding()
        let ce = cb.makeComputeCommandEncoder()!
        let (kPre, kIrr, kWood) = precompute!
        for level in 0..<prefilterLevels {
            let view = prefiltered.makeTextureView(pixelFormat: .rgba16Float, textureType: .type2D, levels: level..<(level + 1), slices: 0..<1)!
            var rough = Float(level) / Float(prefilterLevels - 1)
            ce.setComputePipelineState(kPre)
            ce.setTexture(env, index: 0); ce.setTexture(view, index: 1)
            ce.setBytes(&rough, length: 4, index: 0)
            ce.setSamplerState(linearClamp, index: 0)
            dispatch(ce, kPre, view.width, view.height)
        }
        ce.setComputePipelineState(kIrr)
        ce.setTexture(env, index: 0); ce.setTexture(irradiance, index: 1)
        ce.setSamplerState(linearClamp, index: 0)
        dispatch(ce, kIrr, irradiance.width, irradiance.height)
        ce.setComputePipelineState(kWood)
        ce.setTexture(wood, index: 0)
        dispatch(ce, kWood, wood.width, wood.height)
        ce.endEncoding()
        let blit2 = cb.makeBlitCommandEncoder()!
        blit2.generateMipmaps(for: wood)
        blit2.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()

        // meshes
        let wheelParts = WheelModel.build()
        for (data, mat, tr) in wheelParts { meshes.append(upload(data, mat, tr)) }
        buildTracedWheel(wheelParts)
        ballMesh = upload(MeshBuilder.sphere(radius: Float(WheelSpec.ballRadius)), .ball, .ball)
        chipMesh = upload(Chips.mesh(), .chip, .stator)
        markerMesh = upload(Marker.mesh(), .brass, .stator)
        chipAtlas = try Chips.makeAtlas(device: device)
        cardMesh = upload(Cards.mesh(), .card, .stator)
        cardAtlas = try Cards.makeAtlas(device: device)
        dieMesh = upload(CrapsModel.dieMesh(), .die, .stator)
        // photographed veneers from Assets/textures (fall back to the procedural wood if missing)
        func photo(_ name: String) -> MTLTexture? {
            let loader = MTKTextureLoader(device: device)
            for ext in ["png", "jpg", "jpeg"] {
                let u = Assets.url("textures/\(name).\(ext)")
                guard FileManager.default.fileExists(atPath: u.path) else { continue }
                if let t = try? loader.newTexture(URL: u, options: [.SRGB: true, .generateMipmaps: true,
                                                                     .textureStorageMode: MTLStorageMode.private.rawValue,
                                                                     .textureUsage: MTLTextureUsage.shaderRead.rawValue]) { return t }
            }
            return nil
        }
        let b = photo("burl_walnut"), st = photo("walnut_straight")
        let bd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 4, mipmapped: false)
        bd.usage = .shaderRead; bd.storageMode = .shared
        blank = device.makeTexture(descriptor: bd)!
        blank.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: [UInt32](repeating: 0xFF10_1010, count: 16), bytesPerRow: 16)
        photoWood = (b != nil, st != nil, false)
        woodBurl = b ?? wood; woodStraight = st ?? wood
        do {      // the rotor's veneer
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 3072, height: 3072, mipmapped: true)
            d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
            woodBook = device.makeTexture(descriptor: d)!
            let cb = queue.makeCommandBuffer()!, ce = cb.makeComputeCommandEncoder()!
            ce.setComputePipelineState(kVeneer)
            ce.setTexture(woodBook, index: 0); ce.setTexture(woodBurl, index: 1)
            ce.setSamplerState(linearRepeat, index: 0)
            dispatch(ce, kVeneer, woodBook.width, woodBook.height)
            ce.endEncoding()
            let bl = cb.makeBlitCommandEncoder()!
            bl.generateMipmaps(for: woodBook); bl.endEncoding()
            cb.commit(); cb.waitUntilCompleted()
        }
        var mats = Mat.allCases.map { m -> MaterialGPU in
            var g = m.gpu
            switch m {
            case .housingTop, .track, .statorCone: if photoWood.burl { g.extra.w = 1 }
            case .housingSide: if photoWood.straight { g.extra.w = 1 }
            case .rotorVeneer: if photoWood.book { g.extra.w = 1 }
            default: break
            }
            return g
        }
        materials = device.makeBuffer(bytes: &mats, length: MemoryLayout<MaterialGPU>.stride * mats.count)
    }

    private func upload(_ m: MeshData, _ mat: Mat, _ tr: Transform) -> GPUMesh {
        GPUMesh(vb: device.makeBuffer(bytes: m.v, length: m.v.count * 4)!,
                ib: device.makeBuffer(bytes: m.i, length: m.i.count * 4)!,
                count: m.i.count, material: mat.rawValue, transform: tr)
    }

    /// Eye and view direction through a position in normalised view coordinates.
    func ray(ndc: SIMD2<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let far = lastInvViewProj * SIMD4(ndc.x, ndc.y, 1, 1)
        return (lastEye, simd_normalize(SIMD3(far.x, far.y, far.z) / far.w - lastEye))
    }

    /// The point on the felt plane under a position in normalised view coordinates (-1...1, y up).
    func feltWorld(ndc: SIMD2<Float>) -> SIMD3<Float>? {
        let far = lastInvViewProj * SIMD4(ndc.x, ndc.y, 1, 1)
        let dir = simd_normalize(SIMD3(far.x, far.y, far.z) / far.w - lastEye)
        guard dir.y < -1e-4 else { return nil }
        let t = (Table.feltY - lastEye.y) / dir.y
        return lastEye + dir * t
    }

    /// Where a world point lands in normalised view coordinates (-1...1, y up), if in front of the camera.
    /// Whether a point on the view falls on a small panel facing the player.
    func covers(_ center: SIMD3<Float>, _ half: SIMD2<Float>, _ ndc: SIMD2<Float>) -> Bool {
        guard let a = project(center + SIMD3(0, -half.y, -half.x)), let b = project(center + SIMD3(0, half.y, half.x)) else { return false }
        return ndc.x >= min(a.x, b.x) && ndc.x <= max(a.x, b.x) && ndc.y >= min(a.y, b.y) && ndc.y <= max(a.y, b.y)
    }
    /// The machine's key under the pointer, if any.
    func machineKey(_ id: String, at ndc: SIMD2<Float>) -> Int? {
        // a finger is wider than a pointer: on the iPad a key also answers a little outside its edge
        let grow = UI.touch ? SIMD2<Float>(0.004, 0.012) : .zero
        return Machines.keys(id).first { covers($0.center, $0.half + grow, ndc) }?.index
    }

    /// On the lever, anywhere along its arm.
    func onLever(_ m: ReelMachine, at ndc: SIMD2<Float>) -> Bool {
        [Float(0.35), 0.6, 0.8, 1].compactMap { project(m.pivot + (m.knobRest - m.pivot) * $0) }.contains { simd_distance($0, ndc) < 0.07 }
    }

    func project(_ p: SIMD3<Float>) -> SIMD2<Float>? {
        let c = lastViewProj * SIMD4(p, 1)
        guard c.w > 1e-4 else { return nil }
        return SIMD2(c.x, c.y) / c.w
    }

    /// The roulette layout point under the pointer, if on the felt.
    func feltPoint(ndc: SIMD2<Float>) -> BettingLayout.Point? { feltWorld(ndc: ndc).map(Table.layout) }

    private func dispatch(_ e: MTLComputeCommandEncoder, _ p: MTLComputePipelineState, _ w: Int, _ h: Int) {
        let tw = p.threadExecutionWidth, th = max(1, p.maxTotalThreadsPerThreadgroup / tw)
        e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
    }

    // MARK: size

    func mtkView(_ view: MTKView, drawableSizeWillChange newSize: CGSize) { makeTargets(newSize) }

    private func tex(_ fmt: MTLPixelFormat, _ w: Int, _ h: Int, msaa: Bool = false, memoryless: Bool = false,
                     usage: MTLTextureUsage = [.renderTarget, .shaderRead]) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
        if msaa { d.textureType = .type2DMultisample; d.sampleCount = 4 }
        d.storageMode = memoryless ? .memoryless : .private
        d.usage = usage
        return device.makeTexture(descriptor: d)!
    }

    private func makeTargets(_ s: CGSize) {
        guard s.width > 0, s.height > 0 else { return }
        size = s
        let w = Int(s.width), h = Int(s.height)
        msaaColor = tex(.rgba16Float, w, h, msaa: true, memoryless: true, usage: .renderTarget)
        msaaAux = tex(auxFormat, w, h, msaa: true, memoryless: true, usage: .renderTarget)
        msaaDepth = tex(.depth32Float, w, h, msaa: true, memoryless: true, usage: .renderTarget)
        hdr = tex(.rgba16Float, w, h)
        aux = tex(auxFormat, w, h)
        let rw = [MTLTextureUsage.shaderRead, .shaderWrite]
        dofPrep = tex(.rgba16Float, (w + 1) / 2, (h + 1) / 2, usage: MTLTextureUsage(rw))
        dofOut = tex(.rgba16Float, (w + 1) / 2, (h + 1) / 2, usage: MTLTextureUsage(rw))
        composite = tex(.rgba16Float, w, h, usage: MTLTextureUsage(rw))
        tiles = tex(.r16Float, (dofPrep.width + 15) / 16, (dofPrep.height + 15) / 16, usage: MTLTextureUsage(rw))
        prev = tex(.rgba16Float, w, h, usage: MTLTextureUsage(rw))
        bloomDown = []; bloomUp = []
        var bw = (w + 1) / 2, bh = (h + 1) / 2
        for _ in 0..<6 {
            bloomDown.append(tex(.rgba16Float, bw, bh, usage: MTLTextureUsage(rw)))
            bloomUp.append(tex(.rgba16Float, bw, bh, usage: MTLTextureUsage(rw)))
            bw = max(1, bw / 2); bh = max(1, bh / 2)
        }
    }

    // MARK: frame

    func draw(in view: MTKView) {
        if size != view.drawableSize { makeTargets(view.drawableSize) }
        guard hdr != nil, let drawable = view.currentDrawable else { return }
        #if os(iOS)
        (view as? TouchMTKView)?.tick()
        #endif
        let cpuStart = CACurrentMediaTime()
        let perf = PerfLog.shared
        casino?.tally()
        let t = model.now()
        let dt = Float(lastTime == 0 ? 1.0 / 60 : min(0.1, t - lastTime))
        lastTime = t

        // camera switch -> keep the last frame and dissolve into the new view
        var switched = false
        if model.cameraName != currentCamera { currentCamera = model.cameraName; switched = true }
        let cam = spec.cameras[currentCamera]!

        // In the entrance view only, a gentle sway following the pointer. Anywhere closer the live parts (reels,
        // screens, cards, the wheel) sit inside the plate, and any shift would slide them about in their frames.
        smoothMouse += ((pointing ? mouse : .zero) - smoothMouse) * min(1, dt * 3)
        let fwd = simd_normalize(cam.tgt - cam.pos)
        let right = simd_normalize(simd_cross(fwd, SIMD3(0, 1, 0)))
        let up = simd_cross(right, fwd)
        let breathe = SIMD2<Float>(sin(Float(t) * 0.37) * 0.0015, sin(Float(t) * 0.23 + 1.0) * 0.0012)
        let sway = currentCamera.hasPrefix("lobby") ? (smoothMouse * SIMD2(0.012, 0.008)) + breathe : .zero
        let offset = right * sway.x + up * sway.y
        let eye = cam.pos + offset
        let viewM = float4x4.lookAt(eye: eye, target: cam.tgt + offset)

        // framing: the plate is 4:3 at the camera's horizontal field of view; a wider window sees less above and
        // below, a narrower one less at the sides ("cover"). Machines with a screen are seen from a little closer on the iPad.
        let aspect = Float(size.width / size.height)
        let plateTexture = plate(currentCamera)
        let plateAspect = plateTexture.width > 8 ? Float(plateTexture.width) / Float(plateTexture.height) : 4.0 / 3
        let closer: Float = UI.touch && Machines.exists(currentCamera) && Machines.cabinet(currentCamera).kind == "screen" ? 1.32 : 1
        let tanH = tan(cam.hFov / 2)
        var plateU = PlateU()
        var fovY: Float
        var sensorVisible = cam.sensorWidthMM
        if aspect >= plateAspect {
            fovY = 2 * atan(tanH / aspect)
            plateU.uvTransform = SIMD4(1, plateAspect / aspect, 0, (1 - plateAspect / aspect) / 2)
        } else {
            fovY = 2 * atan(tanH / plateAspect)
            plateU.uvTransform = SIMD4(aspect / plateAspect, 1, (1 - aspect / plateAspect) / 2, 0)
            sensorVisible *= aspect / plateAspect
        }
        if closer != 1 {
            fovY = 2 * atan(tan(fovY / 2) / closer)
            sensorVisible /= closer
            plateU.uvTransform = SIMD4(plateU.uvTransform.x / closer, plateU.uvTransform.y / closer,
                                       plateU.uvTransform.z + plateU.uvTransform.x * (1 - 1 / closer) / 2,
                                       plateU.uvTransform.w + plateU.uvTransform.y * (1 - 1 / closer) / 2)
        }
        let dEff: Float = 3.0
        plateU.uvTransform.z += sway.x / (dEff * 2 * tanH)
        plateU.uvTransform.w -= sway.y / (dEff * 2 * tanH / plateAspect)
        plateU.params.x = 1.0

        let proj = float4x4.perspective(fovY: fovY, aspect: aspect, near: 0.02, far: 60)

        // lights
        let k = spec.keyLight
        let kp = SIMD3(k.position[0], k.position[1], k.position[2]), kt = SIMD3(k.target[0], k.target[1], k.target[2])
        let kdir = simd_normalize(kt - kp)
        let half = k.spotAngleDeg * .pi / 360
        let cosOuter = cos(half), cosInner = cosOuter + k.spotBlend * (1 - cosOuter)
        let intensity = k.blenderPowerW / (4 * .pi)       // calibrated: Blender W / 4pi == radiance units here
        let shadowVP = float4x4.perspective(fovY: half * 2 + 0.25, aspect: 1, near: 0.6, far: 2.4) * float4x4.lookAt(eye: kp, target: kt, up: SIMD3(0, 0, -1))

        let ball = model.ballPosition(at: t)
        let rotorA = Float(model.rotorAngle(at: t))
        // rolling sound follows the ball's speed relative to the surface under it
        do {
            let v = (ball - lastBall) / max(dt, 1e-3)
            lastBall = ball
            let r = simd_length(SIMD2(ball.x, ball.z))
            let onRotor = r < 0.268
            let surf = onRotor ? SIMD3<Float>(-ball.z, 0, ball.x) * Float(model.rotorOmega) : .zero
            let rel = simd_length(v - surf)
            model.audio.update(speed: rel < 8 ? rel : 0, onTrack: !onRotor)
        }

        var fu = FrameU()
        fu.viewProj = proj * viewM
        fu.view = viewM
        fu.shadowViewProj = shadowVP
        fu.cameraPos = SIMD4(eye, Float(t))
        fu.keyPos = SIMD4(kp, k.radius)
        fu.keyDir = SIMD4(kdir, cosOuter)
        fu.keyColor = SIMD4(SIMD3(k.color[0], k.color[1], k.color[2]) * intensity, cosInner)
        // the two lamps over the layout (same power as in the Blender scene; calibrated W / 4pi)
        let lamps = spec.layoutLights
        func lamp(_ i: Int) -> (SIMD4<Float>, SIMD4<Float>) {
            let L = lamps[i]
            return (SIMD4(L.position[0], L.position[1], L.position[2], L.radius),
                    SIMD4(1.0, 0.72, 0.45, 0) * (L.blenderPowerW / (4 * .pi)))
        }
        (fu.fill0Pos, fu.fill0Color) = lamp(0)
        (fu.fill1Pos, fu.fill1Color) = lamp(min(1, lamps.count - 1))
        if currentCamera == "blackjack" {
            // at the blackjack table the live cards are lit by its pendant, like the plate
            let L = spec.blackjack.lamp
            fu.fill0Pos = SIMD4(L.position[0], L.position[1], L.position[2], L.radius)
            fu.fill0Color = SIMD4(1.0, 0.72, 0.45, 0) * (L.blenderPowerW / (4 * .pi))
            fu.fill1Pos = fu.fill0Pos + SIMD4(0.0, 0.0, 0.4, 0)
            fu.fill1Color = fu.fill0Color * 0.15
        }
        let liveReels = casino?.liveReelSlot.flatMap { $0.machine.camera == currentCamera ? $0 : nil }
        let liveScreen = casino?.liveScreenGame.flatMap { $0.camera == currentCamera ? $0 : nil }
        if let anchor = liveReels?.machine.window ?? liveScreen?.frame.center {
            // the downlight over the slot aisle lights the lever (power as in Blender, W / 4pi)
            func world(_ u: Float, _ v: Float, _ w: Float) -> SIMD3<Float> { anchor + SIMD3(-w, v, u) }
            let d = world(0, 1.75, 0.55)
            fu.fill0Pos = SIMD4(d, 0.12)
            fu.fill0Color = SIMD4(1.0, 0.78, 0.52, 0) * (55 / (4 * .pi))
            let d2 = world(0.7, 1.75, 0.55)
            fu.fill1Pos = SIMD4(d2, 0.12)
            fu.fill1Color = fu.fill0Color
        }
        if let ct = cardTables.first(where: { $0.camera == currentCamera }), let L = ct.lamp {
            fu.fill0Pos = SIMD4(L.position[0], L.position[1], L.position[2], L.radius)
            fu.fill0Color = SIMD4(1.0, 0.72, 0.45, 0) * (L.blenderPowerW / (4 * .pi))
            fu.fill1Pos = fu.fill0Pos + SIMD4(0.0, 0.0, 0.4, 0)
            fu.fill1Color = fu.fill0Color * 0.15
        }
        let atSicBo = currentCamera == "sicbo"
        let atBigSix = currentCamera == "bigsix" || currentCamera == "bigsix_wheel"
        if currentCamera == "bigsix_wheel", let b = bigsix {
            // the hooded spot over the wheel, as in the plate
            fu.fill0Pos = SIMD4(b.hub + SIMD3(0, 1.2, 1.1), 0.1)
            fu.fill0Color = SIMD4(1.0, 0.80, 0.58, 0) * (120 / (4 * .pi)) * 0.6
            fu.fill1Pos = SIMD4(b.table.origin + SIMD3(0, 1.80, 0.25), 0.12)
            fu.fill1Color = SIMD4(1.0, 0.72, 0.45, 0) * (130 / (4 * .pi))
        }
        if atBigSix && currentCamera == "bigsix", let b = bigsix {
            fu.fill1Pos = SIMD4(b.hub + SIMD3(0, 1.2, 1.1), 0.1)
            fu.fill1Color = SIMD4(1.0, 0.80, 0.58, 0) * (120 / (4 * .pi)) * 0.6
        }
        let atCraps = currentCamera == "craps" || currentCamera == "dice"
        if atCraps {
            // the two pendants over the craps table, as in the plate
            let L = spec.craps.lamps
            fu.fill0Pos = SIMD4(L[0].position[0], L[0].position[1], L[0].position[2], L[0].radius)
            fu.fill0Color = SIMD4(1.0, 0.72, 0.45, 0) * (L[0].blenderPowerW / (4 * .pi))
            fu.fill1Pos = SIMD4(L[1].position[0], L[1].position[1], L[1].position[2], L[1].radius)
            fu.fill1Color = SIMD4(1.0, 0.72, 0.45, 0) * (L[1].blenderPowerW / (4 * .pi))
        }
        var reelState: [(angle: Float, speed: Float)] = []
        if let s = liveReels {
            reelState = (0..<s.machine.reels).map { s.reel($0, at: t) }
            fu.slot0 = SIMD4(s.machine.window, s.machine.halfSize.x)
            fu.slot1 = SIMD4(s.machine.halfSize.y, 1.05, s.winGlow(at: t), Float(s.machine.reels))
            for (i, r) in reelState.enumerated() { if i < 4 { fu.slot2[i] = abs(r.speed) } else { fu.slot3.x = abs(r.speed) } }
        }
        var screenRes: ScreenGPU?
        if let g = liveScreen {
            let res = screenResources(g)
            screenRes = res
            fu.scr5 = SIMD4(0, 0, 0, 1.0)
            if let rs = g.reels(at: t) {
                fu.scr0 = rs.rect
                fu.scr1 = SIMD4(rs.position[0], rs.position[1], rs.position[2], rs.position[3])
                fu.scr2 = SIMD4(rs.speed[0], rs.speed[1], rs.speed[2], rs.speed[3])
                fu.scr3 = SIMD4(rs.length[0], rs.length[1], rs.length[2], rs.length[3])
                fu.scr4 = SIMD4(rs.position[4], rs.speed[4], rs.length[4], res.rows)
                fu.scr5 = SIMD4(Float(rs.winMask), 1, 0, 1.0)
            }
        }
        fu.ballPos = SIMD4(ball, Float(WheelSpec.ballRadius))
        fu.params = SIMD4(1.0, 0.00025, 1.0, Float(prefilterLevels))
        let traceWheel = traces && (currentCamera == "wheel" || currentCamera == "table")
        let rays = traceWheel ? rayBudget.rays(pixels: Double(size.width * size.height)) : (metal: Float(0), coat: Float(0))
        let traceNow = rays.metal > 0
        fu.look = SIMD4(Float(ProcessInfo.processInfo.environment["LAMP"] ?? "") ?? 7, rays.metal, rays.coat, 0)
        fu.rotor = SIMD4(rotorA, traceNow ? 1 : 0, 0, 0)

        let rotorM = float4x4.rotor(rotorA)
        func modelFor(_ tr: Transform) -> float4x4 { tr == .rotor ? rotorM : .identity }

        let cb = queue.makeCommandBuffer()!

        let wheelScene = traces ? encodeTracedWheel(cb, rotor: rotorA, ball: ball) : nil

        // ---- shadow pass
        let sp = MTLRenderPassDescriptor()
        sp.depthAttachment.texture = shadowMap
        sp.depthAttachment.loadAction = .clear
        sp.depthAttachment.storeAction = .store
        sp.depthAttachment.clearDepth = 1
        let se = cb.makeRenderCommandEncoder(descriptor: sp)!
        se.setRenderPipelineState(shadowPSO)
        se.setDepthStencilState(depthLess)
        se.setCullMode(.none)
        se.setDepthBias(0.00002, slopeScale: 1.5, clamp: 0.01)
        se.setVertexBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
        for m in meshes where m.castsShadow {
            var ou = ObjectU(model: modelFor(m.transform))
            se.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            se.setVertexBuffer(m.vb, offset: 0, index: 0)
            se.drawIndexedPrimitives(type: .triangle, indexCount: m.count, indexType: .uint32, indexBuffer: m.ib, indexBufferOffset: 0)
        }
        var bo = ObjectU(model: .translation(ball))
        se.setVertexBytes(&bo, length: MemoryLayout<ObjectU>.stride, index: 2)
        se.setVertexBuffer(ballMesh.vb, offset: 0, index: 0)
        se.drawIndexedPrimitives(type: .triangle, indexCount: ballMesh.count, indexType: .uint32, indexBuffer: ballMesh.ib, indexBufferOffset: 0)
        se.endEncoding()

        // ---- main pass (4x MSAA): plate, wheel, motion-blurred ball
        let mp = MTLRenderPassDescriptor()
        mp.colorAttachments[0].texture = msaaColor
        mp.colorAttachments[0].resolveTexture = hdr
        mp.colorAttachments[0].loadAction = .dontCare
        mp.colorAttachments[0].storeAction = .multisampleResolve
        mp.colorAttachments[1].texture = msaaAux
        mp.colorAttachments[1].resolveTexture = aux
        mp.colorAttachments[1].loadAction = .clear
        mp.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        mp.colorAttachments[1].storeAction = .multisampleResolve
        mp.depthAttachment.texture = msaaDepth
        mp.depthAttachment.loadAction = .clear
        mp.depthAttachment.storeAction = .dontCare
        mp.depthAttachment.clearDepth = 1
        let me = cb.makeRenderCommandEncoder(descriptor: mp)!
        me.setRenderPipelineState(platePSO)
        me.setDepthStencilState(depthOff)
        me.setFragmentBytes(&plateU, length: MemoryLayout<PlateU>.stride, index: 0)
        me.setFragmentTexture(plateTexture, index: 0)
        me.setFragmentSamplerState(linearClamp, index: 0)
        me.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        me.setRenderPipelineState(mainPSO)
        me.setDepthStencilState(depthLess)
        me.setCullMode(.none)
        me.setVertexBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
        me.setFragmentBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
        me.setFragmentBuffer(materials, offset: 0, index: 3)
        me.setFragmentTexture(wood, index: 0)
        me.setFragmentTexture(ring, index: 1)
        me.setFragmentTexture(prefiltered, index: 2)
        me.setFragmentTexture(irradiance, index: 3)
        me.setFragmentTexture(shadowMap, index: 4)
        me.setFragmentTexture(woodBurl, index: 5)
        me.setFragmentTexture(woodStraight, index: 6)
        me.setFragmentTexture(woodBook, index: 7)
        me.setFragmentTexture(chipAtlas, index: 8)
        me.setFragmentTexture(cardAtlas, index: 9)
        me.setFragmentTexture(liveReels.map { reelResources($0).strip } ?? blank, index: 10)
        me.setFragmentTexture(screenRes?.strip ?? blank, index: 11)
        me.setFragmentTexture(screenRes?.overlay ?? blank, index: 12)
        me.setFragmentTexture(wheelPrint ?? blank, index: 13)
        me.setFragmentSamplerState(linearRepeat, index: 0)
        me.setFragmentSamplerState(linearClamp, index: 1)
        me.setFragmentSamplerState(shadowCmp, index: 2)
        if let wheelScene { me.setFragmentAccelerationStructure(wheelScene, bufferIndex: 6) }
        for b in wheelBLAS { me.useResource(b, usage: .read, stages: .fragment) }
        me.useResources(wheelTriData, usage: .read, stages: .fragment)
        me.setRenderPipelineState(traceWheel && !traceNow ? wheelPlainPSO : wheelPSO)
        for (k, m) in meshes.enumerated() {
            me.setVertexBuffer(wheelAO[k], offset: 0, index: 5)
            var ou = ObjectU(model: modelFor(m.transform), info: SIMD4(Int32(m.material), 0xF, 0, 0))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setVertexBuffer(m.vb, offset: 0, index: 0)
            me.drawIndexedPrimitives(type: .triangle, indexCount: m.count, indexType: .uint32, indexBuffer: m.ib, indexBufferOffset: 0)
        }
        me.setRenderPipelineState(mainPSO)
        me.setVertexBuffer(noAO, offset: 0, index: 5)
        // ball: 4 sub-frame positions, each writing one MSAA sample -> exact 4-tap shutter motion blur
        let shutter = 0.5 / 60.0
        for i in 0..<4 {
            let ts = t - shutter * Double(3 - i) / 3
            let p = i == 3 ? ball : model.ballPosition(at: ts)
            var ou = ObjectU(model: .translation(p), info: SIMD4(Int32(Mat.ball.rawValue), Int32(1 << i), 1, 0))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setVertexBuffer(ballMesh.vb, offset: 0, index: 0)
            me.drawIndexedPrimitives(type: .triangle, indexCount: ballMesh.count, indexType: .uint32, indexBuffer: ballMesh.ib, indexBufferOffset: 0)
        }
        // chips and the win marker on the layout
        let crapsLive = atCraps ? craps : nil
        let chips = model.chips(at: t) + (blackjack?.chips(at: t) ?? []) + (crapsLive?.chips(at: t) ?? []) + cardTables.flatMap { $0.chips(at: t) }
        let diceM = (crapsLive?.diceTransforms(at: t) ?? []) + (atSicBo ? sicbo?.diceTransforms(at: t) ?? [] : [])
        if atSicBo || atBigSix { propMeshes() }
        let puck = crapsLive?.puck(at: t)
        let cards = (blackjack?.cards(at: t) ?? []) + cardTables.flatMap { $0.cards(at: t) }
        let markerP = model.markerPosition(at: t)
        me.setVertexBuffer(chipMesh.vb, offset: 0, index: 0)
        for c in chips {
            var ou = ObjectU(model: .translation(c.position) * float4x4.rotor(Chips.facing(c.angle)), info: SIMD4(Int32(Mat.chip.rawValue), 0xF, 2, Int32(c.denomination)))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: chipMesh.count, indexType: .uint32, indexBuffer: chipMesh.ib, indexBufferOffset: 0)
        }
        if let pk = puck {
            var ou = ObjectU(model: .translation(pk.position) * float4x4.rotor(.pi / 2) * float4x4(diagonal: SIMD4(1.6, 2.6, 1.6, 1)),
                             info: SIMD4(Int32(Mat.chip.rawValue), 0xF, 2, pk.on ? 6 : 7))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: chipMesh.count, indexType: .uint32, indexBuffer: chipMesh.ib, indexBufferOffset: 0)
        }
        me.setVertexBuffer(dieMesh.vb, offset: 0, index: 0)
        for d in diceM {
            var ou = ObjectU(model: d, info: SIMD4(Int32(Mat.die.rawValue), 0xF, 2, 0))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: dieMesh.count, indexType: .uint32, indexBuffer: dieMesh.ib, indexBufferOffset: 0)
        }
        me.setVertexBuffer(cardMesh.vb, offset: 0, index: 0)
        for c in cards {
            var ou = ObjectU(model: c.transform, info: SIMD4(Int32(Mat.card.rawValue), 0xF, 2, c.tile))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: cardMesh.count, indexType: .uint32, indexBuffer: cardMesh.ib, indexBufferOffset: 0)
        }
        func drawProp(_ mesh: GPUMesh?, _ mat: Mat, _ model: float4x4) {
            guard let mesh else { return }
            var ou = ObjectU(model: model, info: SIMD4(Int32(mat.rawValue), 0xF, 2, 0))
            me.setVertexBuffer(mesh.vb, offset: 0, index: 0)
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint32, indexBuffer: mesh.ib, indexBufferOffset: 0)
        }
        if atSicBo, let sb = sicbo {
            let c = SicBoLayout.cageCenter
            let a = sb.cageAngle(at: t)
            drawProp(cageMesh, .brass, .translation(sb.table.world(c)) * float4x4.rotation(angle: a, axis: [1, 0, 0]))
            let axleEnd = sb.table.world(SIMD3(SicBoLayout.cageHalfLength + 0.115, c.y, c.z))
            drawProp(crankMesh, .brass, .translation(axleEnd) * float4x4.rotation(angle: sb.crankAngle(at: t), axis: [1, 0, 0]))
        }
        if atBigSix, let b = bigsix {
            let m = float4x4.translation(b.hub) * float4x4.rotation(angle: -b.wheelAngle(at: t), axis: [0, 0, 1])
            drawProp(wheelFace, .wheelFace, m)
            drawProp(wheelRim, .lacquer, m)
            drawProp(wheelBrass, .brass, m)
            drawProp(wheelPegs, .nickel, m)
            drawProp(flapperMesh, .leather, .translation(b.flapperPivot) * float4x4.rotation(angle: b.flapperAngle(at: t), axis: [0, 0, 1]))
        }
        if let g = liveScreen, let res = screenRes {
            var ou = ObjectU(model: .translation(g.frame.center), info: SIMD4(Int32(Mat.screen.rawValue), 0xF, 2, 0))
            me.setVertexBuffer(res.mesh.vb, offset: 0, index: 0)
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.drawIndexedPrimitives(type: .triangle, indexCount: res.mesh.count, indexType: .uint32, indexBuffer: res.mesh.ib, indexBufferOffset: 0)
        }
        if let s = liveReels {
            let g = reelResources(s)
            me.setVertexBuffer(g.reel.vb, offset: 0, index: 0)
            for (i, st) in reelState.enumerated() {
                var ou = ObjectU(model: .translation(s.machine.reelCenter(i)) * float4x4.rotation(angle: st.angle, axis: [0, 0, 1]),
                                 info: SIMD4(Int32(Mat.reel.rawValue), 0xF, 2, Int32(i)))
                me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
                me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
                me.drawIndexedPrimitives(type: .triangle, indexCount: g.reel.count, indexType: .uint32, indexBuffer: g.reel.ib, indexBufferOffset: 0)
            }
            let lever = float4x4.translation(s.machine.pivot) * float4x4.rotation(angle: s.leverAngle(at: t), axis: [0, 0, 1])
            for (mesh, mat) in [(g.rod, Mat.nickel), (g.knob, Mat.knob)] {
                var ou = ObjectU(model: lever, info: SIMD4(Int32(mat.rawValue), 0xF, 2, 0))
                me.setVertexBuffer(mesh.vb, offset: 0, index: 0)
                me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
                me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
                me.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint32, indexBuffer: mesh.ib, indexBufferOffset: 0)
            }
        }
        if let mp = markerP {
            var ou = ObjectU(model: .translation(mp), info: SIMD4(Int32(Mat.brass.rawValue), 0xF, 2, 0))
            me.setVertexBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setFragmentBytes(&ou, length: MemoryLayout<ObjectU>.stride, index: 2)
            me.setVertexBuffer(markerMesh.vb, offset: 0, index: 0)
            me.drawIndexedPrimitives(type: .triangle, indexCount: markerMesh.count, indexType: .uint32, indexBuffer: markerMesh.ib, indexBufferOffset: 0)
        }
        // soft contact shadows under stacks (lit from a big soft lamp above) and highlights on the cells
        me.setDepthStencilState(depthTestOnly)
        me.setRenderPipelineState(decalMulPSO)
        var bases: [SIMD3<Float>] = []
        for c in chips where !bases.contains(where: { simd_distance_squared($0, c.position) < 0.0002 && abs($0.y - Table.feltY) < 0.001 }) {
            if c.position.y < Table.feltY + 0.002 { bases.append(c.position) }
        }
        func decal(_ d: inout DecalU) {
            me.setVertexBytes(&d, length: MemoryLayout<DecalU>.stride, index: 4)
            me.setFragmentBytes(&d, length: MemoryLayout<DecalU>.stride, index: 4)
            me.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        me.setVertexBytes(&fu, length: MemoryLayout<FrameU>.stride, index: 1)
        for b in bases {
            var d = DecalU(center: SIMD4(b.x + 0.002, Table.feltY + 0.0001, b.z - 0.001, 0), size: SIMD4(0.03, 0.03, 0.6, 0))
            decal(&d)
        }
        for c in chips where c.position.y > Table.feltY + 0.004 && c.position.y < 0.08 {     // chips in the air
            let k = 1 - min(1, (c.position.y - Table.feltY) / 0.08)
            var d = DecalU(center: SIMD4(c.position.x, Table.feltY + 0.0001, c.position.z, 0), size: SIMD4(0.03, 0.03, 0.35 * k, 0))
            decal(&d)
        }
        for m in diceM {
            let p = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
            let lift = p.y - Table.feltY - DiceThrow.half
            guard lift < 0.12 else { continue }
            let k = 1 - lift / 0.12
            var d = DecalU(center: SIMD4(p.x + 0.002, Table.feltY + 0.0001, p.z - 0.001, 2),
                           size: SIMD4(DiceThrow.half + 0.003, DiceThrow.half + 0.003, 0.55 * k * k, 0.006), color: SIMD4(1, 0, 0, 0))
            decal(&d)
        }
        if let pk = puck {
            var d = DecalU(center: SIMD4(pk.position.x + 0.002, Table.feltY + 0.0001, pk.position.z, 0), size: SIMD4(0.045, 0.045, 0.6, 0))
            decal(&d)
        }
        if let mp = markerP {
            var d = DecalU(center: SIMD4(mp.x + 0.002, Table.feltY + 0.0001, mp.z, 0), size: SIMD4(0.022, 0.022, 0.6, 0))
            decal(&d)
        }
        for c in cards {
            let p = SIMD3(c.transform.columns.3.x, c.transform.columns.3.y, c.transform.columns.3.z)
            let lift = p.y - Table.feltY
            guard lift < 0.06 else { continue }
            let k = 1 - lift / 0.06
            // a tight shadow right under the card (it falls on the felt, or on the card below) and a wide faint one
            let ax = simd_normalize(SIMD2(c.transform.columns.2.z, c.transform.columns.2.x))
            for (grow, strength, soft) in [(0.0012, 0.55, 0.0022), (0.0055, 0.30, 0.010)] as [(Float, Float, Float)] {
                let y = grow < 0.002 && lift < 0.004 ? p.y - Cards.thickness / 2 - 0.00001 : Table.feltY + 0.00005
                var d = DecalU(center: SIMD4(p.x + 0.0006, y, p.z - 0.0004, 2),
                               size: SIMD4(Cards.width / 2 + grow, Cards.length / 2 + grow, strength * k * k, soft), color: SIMD4(ax.x, ax.y, 0, 0))
                decal(&d)
            }
        }
        me.setRenderPipelineState(decalAddPSO)
        if let r = crapsLive?.highlight() {
            let c = CrapsTable.world(r.center.x, r.center.y)
            var d = DecalU(center: SIMD4(c.x, Table.feltY + 0.00005, c.z, 1),
                           size: SIMD4(r.half.y, r.half.x, 0.35, 0.008), color: SIMD4(1.0, 0.80, 0.52, 0))
            decal(&d)
        }
        if pointing, let ct = cardTables.first(where: { $0.camera == currentCamera }), let w = feltWorld(ndc: mouse), let h = ct.hoverSpot(ct.table.local(w)) {
            let c = ct.table.world(h.center.x, h.center.y)
            var d = DecalU(center: SIMD4(c.x, Table.feltY + 0.00005, c.z, 1),
                           size: SIMD4(h.radius, h.radius, 0.30, 0.012), color: SIMD4(1.0, 0.80, 0.52, 0))
            decal(&d)
        }
        for h in model.highlights(at: t) {
            let w = Table.world(h.rect)
            var d = DecalU(center: SIMD4(w.center.x, Table.feltY + 0.00005, w.center.z, 1),
                           size: SIMD4(w.half.x, w.half.y, 0.45 * h.strength, 0.008), color: SIMD4(1.0, 0.80, 0.52, 0))
            decal(&d)
        }
        me.endEncoding()

        // pointer -> felt, for hover and clicks
        lastInvViewProj = (proj * viewM).inverse
        lastViewProj = proj * viewM
        lastEye = eye
        if let c = craps {
            let h: CrapsTable.Spot? = c.canBet && pointing && currentCamera == "craps" ? feltWorld(ndc: mouse).flatMap { CrapsTable.spot(at: CrapsTable.local($0)) } : nil
            if h != c.hover { c.hover = h }
        }
        if model.canBet && pointing && currentCamera == "betting" { model.setHover(at: feltPoint(ndc: mouse)) }
        else { model.setHover(at: nil) }

        // ---- post
        var pu = PostU()
        let fmm = cam.focalLengthMM, sMM = cam.focusDistance * 1000
        let A = fmm / cam.fStop
        let cocDiamMMPerUnit = A * fmm / (sMM - fmm)                 // * |d - s| / d
        pu.dof = SIMD4(0.5 * cocDiamMMPerUnit / sensorVisible * Float(size.width), cam.focusDistance, 20, 0.85)
        pu.res = SIMD4(Float(size.width), Float(size.height), Float(dofPrep.width), Float(dofPrep.height))
        if switched {
            let b = cb.makeBlitCommandEncoder()!
            b.copy(from: composite, to: prev)
            b.endEncoding()
            crossfade = 1
        }
        crossfade = max(0, crossfade - dt / 0.7)
        pu.tone = SIMD4(exposure * (cam.exposure ?? 1), 0.022, Float(t), crossfade * crossfade * (3 - 2 * crossfade))
        pu.look = SIMD4(0.55, 0.030, 0, 1.04)

        let ce = cb.makeComputeCommandEncoder()!
        ce.setComputePipelineState(kDofPrep)
        ce.setTexture(hdr, index: 0); ce.setTexture(aux, index: 1); ce.setTexture(dofPrep, index: 2)
        dispatch(ce, kDofPrep, dofPrep.width, dofPrep.height)
        ce.setComputePipelineState(kTileMax)
        ce.setTexture(dofPrep, index: 0); ce.setTexture(tiles, index: 1)
        ce.setBytes(&pu, length: MemoryLayout<PostU>.stride, index: 0)
        dispatch(ce, kTileMax, tiles.width, tiles.height)
        ce.setComputePipelineState(kDofGather)
        ce.setTexture(dofPrep, index: 0); ce.setTexture(dofOut, index: 1); ce.setTexture(tiles, index: 2)
        ce.setBytes(&pu, length: MemoryLayout<PostU>.stride, index: 0)
        ce.setSamplerState(linearClamp, index: 0)
        dispatch(ce, kDofGather, dofOut.width, dofOut.height)
        ce.setComputePipelineState(kComposite)
        ce.setTexture(hdr, index: 0); ce.setTexture(dofOut, index: 1); ce.setTexture(composite, index: 2)
        dispatch(ce, kComposite, composite.width, composite.height)
        // bloom
        var first: Float = 1
        ce.setComputePipelineState(kBloomDown)
        for i in 0..<bloomDown.count {
            ce.setTexture(i == 0 ? composite : bloomDown[i - 1], index: 0)
            ce.setTexture(bloomDown[i], index: 1)
            first = i == 0 ? 1 : 0
            ce.setBytes(&first, length: 4, index: 0)
            dispatch(ce, kBloomDown, bloomDown[i].width, bloomDown[i].height)
        }
        ce.setComputePipelineState(kBloomUp)
        for i in stride(from: bloomDown.count - 2, through: 0, by: -1) {
            ce.setTexture(i == bloomDown.count - 2 ? bloomDown[i + 1] : bloomUp[i + 1], index: 0)
            ce.setTexture(bloomDown[i], index: 1)
            ce.setTexture(bloomUp[i], index: 2)
            dispatch(ce, kBloomUp, bloomUp[i].width, bloomUp[i].height)
        }
        ce.endEncoding()

        // ---- final: tone map + lens to the drawable
        let fp = MTLRenderPassDescriptor()
        fp.colorAttachments[0].texture = drawable.texture
        fp.colorAttachments[0].loadAction = .dontCare
        fp.colorAttachments[0].storeAction = .store
        let fe = cb.makeRenderCommandEncoder(descriptor: fp)!
        fe.setRenderPipelineState(finalPSO)
        fe.setFragmentBytes(&pu, length: MemoryLayout<PostU>.stride, index: 0)
        fe.setFragmentTexture(composite, index: 0)
        fe.setFragmentTexture(bloomUp[0], index: 1)
        fe.setFragmentTexture(prev, index: 2)
        fe.setFragmentSamplerState(linearClamp, index: 0)
        fe.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        fe.endEncoding()

        if let rel = snapshotAfterPayout, let p0 = model.payoutStartedAt, snapshot == nil || snapshot!.at > 1e8 {
            snapshot = (snapshot?.path ?? "", p0 + rel)
        }
        if let snap = snapshot, !snapshotTaken, t >= snap.at {
            snapshotTaken = true
            print("PHASE", model.phase, "credits", model.credits, "HOVER", model.hover.map { "\($0.bet)" } ?? "none", "mouse", mouse, "highlights", model.highlights(at: t).count)
            let w = Int(size.width), h = Int(size.height)
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: view.colorPixelFormat, width: w, height: h, mipmapped: false)
            td.usage = [.renderTarget]; td.storageMode = .private
            let off = device.makeTexture(descriptor: td)!
            let op = MTLRenderPassDescriptor()
            op.colorAttachments[0].texture = off
            op.colorAttachments[0].loadAction = .dontCare
            op.colorAttachments[0].storeAction = .store
            let oe = cb.makeRenderCommandEncoder(descriptor: op)!
            oe.setRenderPipelineState(finalPSO)
            oe.setFragmentBytes(&pu, length: MemoryLayout<PostU>.stride, index: 0)
            oe.setFragmentTexture(composite, index: 0)
            oe.setFragmentTexture(bloomUp[0], index: 1)
            oe.setFragmentTexture(prev, index: 2)
            oe.setFragmentSamplerState(linearClamp, index: 0)
            oe.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            oe.endEncoding()
            let buf = device.makeBuffer(length: w * h * 4, options: .storageModeShared)!
            let b = cb.makeBlitCommandEncoder()!
            b.copy(from: off, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                   to: buf, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
            b.endEncoding()
            let path = snap.path
            cb.addCompletedHandler { _ in
                let cs = CGColorSpace(name: CGColorSpace.sRGB)!
                let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                let ctx = CGContext(data: buf.contents(), width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info.rawValue)!
                SlotArt.save(ctx.makeImage()!, path)
                print("SNAPSHOT \(path)")
                if ProcessInfo.processInfo.environment["ROULETTE_HUD_SNAP"] == nil { DispatchQueue.main.async { exit(0) } }
            }
        }

        let pixels = Double(size.width * size.height)
        cb.addCompletedHandler { [weak self] buf in
            let ms = (buf.gpuEndTime - buf.gpuStartTime) * 1000
            perf?.gpuFrame(ms)
            Task { @MainActor in
                guard let self else { return }
                self.frameTimeMS = self.frameTimeMS * 0.9 + ms * 0.1
                self.rayBudget.frame(ms: ms, rays: rays, pixels: pixels)
            }
        }
        cb.present(drawable)
        cb.commit()
        perf?.frame(start: cpuStart, end: CACurrentMediaTime(), label: "\(currentCamera) \(model.phase) rays \(Int(rays.metal))")
    }
}
