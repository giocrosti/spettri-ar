import simd

/// Normalized against the combined starting pool, including shields.
public struct DamageFeedback: Sendable, Equatable {
    public let hull: Float
    public let shield: Float
    public let previous: Float
    public let hullDamage: Int
    public let shieldDamage: Int
    public let brokeShield: Bool
    public let critical: Bool

    public init(before: MatchDrone, after: MatchDrone?, tuning: GameplayTuning) {
        let total = max(1, before.maxHealth + before.maxShield)
        let remaining = after?.health ?? 0
        let protected = after?.shield ?? 0
        hull = remaining / total
        shield = protected / total
        previous = (before.health + before.shield) / total
        hullDamage = Int(max(0, before.health - remaining).rounded())
        shieldDamage = Int(max(0, before.shield - protected).rounded())
        brokeShield = before.shield > 0 && protected == 0
        critical = hullDamage > 0 && hull + shield <= tuning.criticalHealth
    }

    public func trail(age: Float, delay: Float) -> Float {
        let progress = min(1, max(0, (age - delay) / delay))
        return previous + (hull + shield - previous) * progress
    }
}

public extension DroneSteering {
    /// Caller validates the swept volume before committing this displacement.
    func hitProposal(direction: SIMD3<Float>, distance: Float) -> SIMD3<Float> {
        guard direction.isFinitePoint, distance.isFinite, distance > 0,
              simd_length_squared(direction) > 0 else { return position }
        return position + simd_normalize(direction) * distance
    }
}
