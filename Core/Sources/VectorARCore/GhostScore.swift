import Foundation

/// La musica segue i fantasmi vivi, ma cede il passo: si deve sentire da che parte entrano.
public struct GhostScore: Sendable, Equatable {
    /// Da quanti fantasmi vivi parte, e da quanti si aggiunge il ritmo del combattimento.
    public static let start = 3
    public static let battle = 5
    static let duck: Float = 0.3
    static let duckTime: Float = 1.8

    public private(set) var tension: Float = 0
    public private(set) var combat: Float = 0
    private var ducking: Float = 0

    public init() {}

    /// `entered` dice se in questo passo e' entrato qualcuno.
    public mutating func update(_ dt: Float, living: Int, red: Bool, entered: Bool, fighting: Bool) {
        guard dt.isFinite, dt > 0 else { return }
        ducking = entered ? Self.duckTime : max(0, ducking - dt)
        let room: Float = ducking > 0 ? Self.duck : 1
        let on = fighting && living >= Self.start
        approach(&tension, on ? room : 0, dt)
        approach(&combat, on && (living >= Self.battle || red) ? room : 0, dt)
    }

    private func approach(_ value: inout Float, _ target: Float, _ dt: Float) {
        // Si abbassa in fretta e risale piano, o coprirebbe proprio il primo passo di chi entra.
        let step = dt * (target < value ? 1.6 : 0.5)
        value += min(step, max(-step, target - value))
    }
}

/// Il battito quando la vita sta per finire, sempre piu' fitto.
public struct Heartbeat: Sendable, Equatable {
    public static let threshold: Float = 30
    private var wait: Float = 0

    public init() {}

    public static func interval(health: Float) -> Float? {
        guard health > 0, health < threshold else { return nil }
        return 0.45 + 0.55 * health / threshold
    }

    /// Vero quando deve battere.
    public mutating func update(_ dt: Float, health: Float) -> Bool {
        guard dt.isFinite, dt > 0, let interval = Self.interval(health: health) else { wait = 0; return false }
        wait -= dt
        guard wait <= 0 else { return false }
        wait = interval
        return true
    }
}
