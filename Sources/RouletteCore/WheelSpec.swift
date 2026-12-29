import Foundation

/// Physical dimensions of the wheel, in metres. Shared by the physics and the mesh builder so the
/// ball collides with exactly the surfaces that are drawn.
/// Profiles are polylines in the meridian plane (r = distance from the axis, y = height above felt).
public enum WheelSpec {
    public static let ballRadius: Double = 0.0105

    // Rotor (rotating part)
    public static let pocketInnerR: Double = 0.200
    public static let pocketOuterR: Double = 0.239
    public static let pocketFloorY: Double = 0.010
    public static let fretTopY: Double = 0.026
    public static let fretHalfThickness: Double = 0.0012
    public static let numberRingOuterR: Double = 0.267
    public static let turretBaseR: Double = 0.062

    // Diamonds (deflectors) on the stator cone
    public static let diamondR: Double = 0.318
    public static let diamondCount = 8
    public static let diamondHalfLength: Double = 0.013
    public static let diamondThickness: Double = 0.005

    public static let trackFilletCentre = (r: 0.364, y: 0.089)
    public static let trackFilletRadius = 0.025

    /// Static surfaces the ball can touch: lip, undercut ball track, stator cone.
    public static let statorProfile: [(r: Double, y: Double)] = {
        var p: [(Double, Double)] = []
        p.append((0.386, 0.1005))      // lip underside, inner edge
        p.append((0.389, 0.0985))
        // undercut track wall curving down into the fillet
        let c = trackFilletCentre, R = trackFilletRadius
        let n = 14
        for i in 0...n {
            let a = Double(i) / Double(n) * (-Double.pi / 2)   // 0 -> -90 deg
            p.append((c.r + R * cos(a), c.y + R * sin(a)))
        }
        // stator cone (gentle at first, then ~20 degrees)
        p.append((0.355, 0.0625))
        p.append((0.272, 0.0330))
        p.append((0.2705, 0.0270))     // inner edge drops to the rotor
        return p.map { (r: $0.0, y: $0.1) }
    }()

    /// Rotor surfaces: number ring, pocket walls and floor, rotor cone, turret base.
    public static let rotorProfile: [(r: Double, y: Double)] = [
        (0.2695, 0.0255),
        (numberRingOuterR, 0.0300),
        (pocketOuterR, 0.0240),
        (pocketOuterR - 0.002, pocketFloorY + 0.001),
        (pocketInnerR + 0.003, pocketFloorY),
        (pocketInnerR, 0.0260),
        (0.150, 0.0390),
        (0.100, 0.0500),
        (turretBaseR + 0.004, 0.0580),
        (turretBaseR, 0.0620),
        (turretBaseR - 0.004, 0.1000),
    ].map { (r: $0.0, y: $0.1) }

    public static func statorConeY(atR r: Double) -> Double {
        // linear segment (0.355, 0.0625) -> (0.272, 0.0330)
        0.0625 + (r - 0.355) * (0.0625 - 0.0330) / (0.355 - 0.272)
    }

    /// Angle (world, in the x-z plane via atan2(z, x)) of each diamond, and whether it is radial ("vertical").
    public static func diamond(_ i: Int) -> (angle: Double, radial: Bool) {
        (Double(i) / Double(diamondCount) * 2 * .pi + .pi / 8, i % 2 == 0)
    }

    public static let pocketAngle: Double = 2 * .pi / Double(EuropeanRoulette.pocketCount)
}
