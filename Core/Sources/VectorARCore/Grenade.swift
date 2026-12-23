import simd

/// Una granata in volo: parte dritta, cala un poco e scoppia al primo contatto.
public struct Grenade: Sendable, Identifiable {
    public let id: Int
    public private(set) var position: SIMD3<Float>
    public private(set) var velocity: SIMD3<Float>
    private var age: Float = 0

    public static let speed: Float = 15
    /// Meta' della gravita' vera: in una stanza la parabola piena finirebbe sul pavimento.
    private static let fall: Float = 4.9
    private static let fuse: Float = 3

    public init(id: Int, origin: SIMD3<Float>, direction: SIMD3<Float>) {
        self.id = id
        position = origin
        velocity = direction * Self.speed
    }

    /// Avanza di un passo e dice dove scoppia, se scoppia. `reach` e' quanto e' libera una direzione,
    /// `touch` la distanza del primo fantasma lungo la strada.
    public mutating func update(_ dt: Float, reach: (SIMD3<Float>, SIMD3<Float>, Float) -> Float,
                                touch: (SIMD3<Float>, SIMD3<Float>, Float) -> Float?) -> SIMD3<Float>? {
        guard dt.isFinite, dt > 0 else { return nil }
        age += dt
        velocity.y -= Self.fall * dt
        let length = simd_length(velocity) * dt
        let direction = simd_normalize(velocity)
        let free = reach(position, direction, length)
        let body = touch(position, direction, length)
        if let body, body <= free {
            position += direction * body
            return position
        }
        // Un palmo prima della parete, o lo scoppio partirebbe dentro il muro e non vedrebbe nessuno.
        position += direction * (free < length ? max(0, free - 0.08) : length)
        return free < length || age >= Self.fuse ? position : nil
    }
}
