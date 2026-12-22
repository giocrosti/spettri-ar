import simd

/// L'urlo di un fantasma: un fronte che si allarga viaggiando dritto. Punta a dove
/// stava il giocatore quando e' partito, quindi un passo di lato o un mobile bastano.
public struct ScreamWave: Sendable, Identifiable {
    public enum Outcome: Sendable, Equatable { case flying, hit, spent }

    public let id: Int
    public let origin: SIMD3<Float>
    public let direction: SIMD3<Float>
    public let speed: Float
    /// Fin dove arriva prima di una parete.
    public let reach: Float
    public private(set) var travelled: Float = 0

    public init?(id: Int, origin: SIMD3<Float>, target: SIMD3<Float>, speed: Float, reach: Float) {
        let axis = target - origin
        let length = simd_length(axis)
        guard length.isFinite, length > 0.05, speed > 0, reach > 0 else { return nil }
        self.id = id
        self.origin = origin
        self.speed = speed
        self.reach = reach
        direction = axis / length
    }

    public var radius: Float { 0.10 + 0.09 * travelled }
    public var center: SIMD3<Float> { origin + direction * travelled }

    public mutating func update(_ dt: Float, player: SIMD3<Float>) -> Outcome {
        guard dt.isFinite, dt > 0 else { return .flying }
        let before = travelled
        travelled += speed * dt
        let offset = player - origin
        let along = simd_dot(offset, direction)
        // Il fronte passa accanto alla testa in un solo istante.
        if along > before && along <= travelled && along <= reach {
            let aside = simd_length(offset - direction * along)
            if aside <= radius + 0.10 { return .hit }
        }
        return travelled >= reach ? .spent : .flying
    }
}
