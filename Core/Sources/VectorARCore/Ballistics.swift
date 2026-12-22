import Foundation
import simd

public enum Ballistics {
    public struct Target: Sendable {
        public let id: Int
        public let center: SIMD3<Float>
        public let radius: Float
        public let visible: Bool

        public init(id: Int, center: SIMD3<Float>, radius: Float, visible: Bool = true) {
            self.id = id
            self.center = center
            self.radius = radius
            self.visible = visible
        }
    }

    public struct Contact: Sendable, Equatable {
        public let targetID: Int?
        public let distance: Float?
        public let registration: String
    }

    /// Resolve a spherical sweep independently from the source of the collision observations.
    /// A target may touch a real surface within the configured distance tolerance.
    public static func contact(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float,
                               targets: [Target], castDistances: [Int: Float],
                               surface: Float?, tuning: GameplayTuning, solidCover: Bool = false,
                               probe: inout GameplayMetrics.ShotProbe) -> Contact {
        var best: Target?
        var bestDistance = Float.infinity
        var registration = surface == nil ? "empty" : "surface"
        for target in targets {
            let entry = ArenaCollision.raySphere(origin: origin, direction: direction, center: target.center,
                radius: target.radius * tuning.hitboxScale + tuning.bulletRadius, maxDistance: range)
            if let entry { probe.observe(entry: entry, visible: target.visible, surface: surface) }
            // The enlarged hitbox is for aiming only. It must not project
            // through a foreground object that covers the real silhouette.
            if solidCover, let surface {
                let front = ArenaCollision.raySphere(origin: origin, direction: direction, center: target.center,
                    radius: target.radius, maxDistance: range) ?? simd_distance(origin, target.center)
                guard front < surface else { continue }
            }
            guard target.visible, let distance = castDistances[target.id] ?? entry,
                  distance.isFinite, distance >= 0, distance <= range,
                  surface.map({ distance <= $0 + tuning.meshTolerance }) ?? true,
                  distance < bestDistance || (distance == bestDistance && target.id < (best?.id ?? Int.max))
            else { continue }
            best = target
            bestDistance = distance
            registration = castDistances[target.id] == nil ? "sphere" : "trigger"
        }
        return Contact(targetID: best?.id, distance: best == nil ? surface : bestDistance,
                       registration: registration)
    }

    /// Recover an omitted trigger only if its actual sphere precedes the first solid.
    public static func precedesSurface(entry: Float, surface: Float?) -> Bool {
        guard entry.isFinite, entry > 0 else { return false }
        return surface.map { entry < $0 } ?? true
    }

    public static func assistAngle(to offset: SIMD3<Float>, forward: SIMD3<Float>,
                                   tuning: GameplayTuning, weapon: WeaponKind, aiming: Bool) -> Float? {
        let distance = simd_length(offset)
        guard distance > 0.001, tuning.aimAssistDegrees > 0, tuning.assistRange > 0 else { return nil }
        let cosine = simd_dot(offset / distance, forward)
        let limit = tuning.aimAssistDegrees * (aiming ? tuning.adsAssistMultiplier : 1)
            * (weapon.primary ? tuning.autoAssistMultiplier : 1)
            * min(1, tuning.assistRange / distance)
        let angle = acos(min(1, max(-1, cosine)))
        return angle <= limit * .pi / 180 ? angle : nil
    }

    public static func spread(_ forward: SIMD3<Float>, degrees: Float, phase: Float) -> SIMD3<Float> {
        let up: SIMD3<Float> = abs(forward.y) < 0.95 ? [0, 1, 0] : [1, 0, 0]
        let right = simd_normalize(simd_cross(forward, up))
        let tangent = right * cos(phase) + simd_cross(right, forward) * sin(phase)
        return simd_normalize(forward + tangent * tan(degrees * .pi / 180))
    }

    public struct Pattern: Sendable {
        public private(set) var offset = SIMD2<Float>.zero
        public private(set) var spread: Float = 0
        private var elapsed: Float = 0
        private var peakSpread: Float = 0
        private var seed: UInt64

        public init(seed: UInt64 = 0x564543544f52) { self.seed = seed }

        private mutating func random() -> Float {
            seed = seed &* 6364136223846793005 &+ 1
            return Float(seed >> 40) / 16777216
        }

        public mutating func update(dt: Float, spec: WeaponSpec) {
            guard dt > 0 && dt.isFinite else { return }
            elapsed += dt
            spread = peakSpread * max(0, 1 - elapsed / spec.spreadRecovery)
            let reduction = min(1, dt / spec.recovery)
            offset *= 1 - reduction
            if elapsed >= spec.recovery { offset = .zero }
        }

        /// Only later rounds in a string disperse. The camera pose is never mutated.
        public mutating func shot(spec: WeaponSpec, aiming: Bool, limit: Float) -> SIMD2<Float> {
            let cone = spread == 0 ? 0 : (aiming ? spec.aimedSpread : spec.dispersionDegrees) + spread
            let radius = sqrt(random()) * cone
            let phase = random() * 2 * Float.pi
            let scale: Float = aiming ? spec.adsReduction : 1
            let horizontal = (random() * 2 - 1 + (spec.id == .ak762 ? 0.4 : 0)) * spec.drift
            offset += SIMD2(horizontal, spec.recoil) * scale
            offset = simd_clamp(offset, SIMD2(-limit, 0), SIMD2(repeating: limit))
            spread = min(spec.spreadCap, spread + spec.growth * scale)
            peakSpread = spread
            elapsed = 0
            return SIMD2(cos(phase), sin(phase)) * radius
        }
    }

    public static func direction(_ axis: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>,
                                 angles: SIMD2<Float>) -> SIMD3<Float> {
        let radians = angles * (Float.pi / 180)
        return simd_normalize(axis + right * tan(radians.x) + up * tan(radians.y))
    }
}
