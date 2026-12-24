public enum GraphicsProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case batterySaver, balanced, high

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .batterySaver: tr("Risparmio energetico", "Battery saver")
        case .balanced: tr("Bilanciato", "Balanced")
        case .high: tr("Qualità elevata", "High quality")
        }
    }
}

public enum ThermalLevel: Sendable, Equatable {
    case nominal, fair, serious, critical
}

/// Resource budgets only. Collision verification and tracking safety remain
/// part of every authoritative operation regardless of the selected workload.
public struct PerformanceTuning: Sendable, Equatable {
    public let scanInterval: Double
    public let depthStep: Int
    public let meshInterval: Double
    public let gameInterval: Double
    public let pathBudget: Int
    public let maxActiveDrones: Int
    public let preferredFPS: Int
    public let particleLimit: Int
    public let debugInterval: Double

    /// Intervals are in seconds. System power and thermal limits can only lower
    /// the selected quality; cooling or disabling low power restores it.
    public static func effective(profile: GraphicsProfile, thermal: ThermalLevel, lowPower: Bool) -> Self {
        if thermal == .critical {
            return Self(scanInterval: 0.75, depthStep: 24, meshInterval: 0.4, gameInterval: 0.2,
                        pathBudget: 240, maxActiveDrones: 1, preferredFPS: 30, particleLimit: 0, debugInterval: 1)
        }
        if thermal == .serious {
            return Self(scanInterval: 0.45, depthStep: 18, meshInterval: 0.25, gameInterval: 0.16,
                        pathBudget: 500, maxActiveDrones: 2, preferredFPS: 30, particleLimit: 4, debugInterval: 0.75)
        }
        if lowPower || profile == .batterySaver {
            return Self(scanInterval: 0.35, depthStep: 16, meshInterval: 0.2, gameInterval: 0.13,
                        pathBudget: 720, maxActiveDrones: 3, preferredFPS: 30, particleLimit: 6, debugInterval: 0.55)
        }
        if thermal == .fair || profile == .balanced {
            return Self(scanInterval: 0.15, depthStep: 10, meshInterval: 0.1, gameInterval: 0.09,
                        pathBudget: 1200, maxActiveDrones: 4, preferredFPS: 60, particleLimit: 12, debugInterval: 0.35)
        }
        return Self(scanInterval: 0.1, depthStep: 8, meshInterval: 0.08, gameInterval: 0.075,
                    pathBudget: 1600, maxActiveDrones: 4, preferredFPS: 60, particleLimit: 16, debugInterval: 0.25)
    }
}
