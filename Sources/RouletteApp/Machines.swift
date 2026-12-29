import Foundation
import simd

/// Every slot, poker and keno machine on the floor: Assets/machines.json, shared with tools/cabinets.py,
/// which builds the cabinets the plates show. The one being played always stands on the same spot.
enum Machines {
    struct Info: Decodable, Identifiable, Sendable {
        let id: String, title: String, cabinet: String
        var keys: [String]?, bigKey: String?, reelRadius: Float?
    }
    struct Cabinet: Decodable, Sendable {
        let kind: String
        let height: Float, halfSize: [Float], bodyHalf: Float
        var reels: Int?, reelRadius: Float?, reelWidth: Float?, reelSpacing: Float?, reelInset: Float?
        var pivot: [Float]?, leverLength: Float?
    }
    struct Stage: Decodable, Sendable { let x: Float, z: Float }
    private struct File: Decodable { let stage: Stage, cabinets: [String: Cabinet], machines: [Info] }

    private static let file: File = {
        do { return try JSONDecoder().decode(File.self, from: Data(contentsOf: Assets.url("machines.json"))) }
        catch { fatalError("Assets/machines.json: \(error)") }
    }()

    static var all: [Info] { file.machines }
    static func exists(_ id: String) -> Bool { all.contains { $0.id == id } }
    static func info(_ id: String) -> Info { all.first { $0.id == id }! }
    static func cabinet(_ id: String) -> Cabinet { file.cabinets[info(id).cabinet]! }
    /// Centre of the glass, in the room.
    static func window(_ id: String) -> SIMD3<Float> { SIMD3(file.stage.x, cabinet(id).height, file.stage.z) }

    /// One of the cabinet's own keys: where it is and how big, in the room.
    struct Key: Sendable { let index: Int; let center: SIMD3<Float>; let half: SIMD2<Float> }

    /// The keys as tools/cabinets.py builds them, left to right; the big one (spin, deal) comes last.
    static func keys(_ id: String) -> [Key] {
        let c = cabinet(id), m = info(id), O = window(id), hh = c.halfSize[1], U = c.bodyHalf
        func key(_ i: Int, _ u: Float, _ v: Float, _ w: Float, _ hu: Float, _ hv: Float) -> Key {
            Key(index: i, center: O + SIMD3(-w, v, u), half: SIMD2(hu, hv))
        }
        switch m.cabinet {
        case "stepper":
            let y0 = -hh - 0.068
            return (0..<3).map { key($0, -0.200 + Float($0) * 0.105, y0 - 0.044, 0.108, 0.042, 0.022) }
        case "drumpoker":
            return (0..<5).map { key($0, (Float($0) - 2) * (c.reelSpacing ?? 0.084), -hh - 0.066, 0.02, 0.026, 0.026) }
        case "upright":
            let n = m.keys?.count ?? 0, step: Float = n <= 5 ? 0.092 : 0.080, y0 = -hh - 0.052
            return (0..<n).map { key($0, -U + 0.075 + Float($0) * step, y0 - 0.031, 0.081, 0.040, 0.016) } + [key(n, U - 0.095, y0 - 0.031, 0.081, 0.063, 0.022)]
        default: return []
        }
    }
}

/// A machine the player stands at: its keys are the controls, the overlay only adds what the cabinet cannot show.
@MainActor protocol CabinetGame: AnyObject {
    var machineID: String { get }
    var statusLine: String { get }
    var canLeave: Bool { get }
    func flash(_ s: String)
    func pressKey(_ i: Int)
}
