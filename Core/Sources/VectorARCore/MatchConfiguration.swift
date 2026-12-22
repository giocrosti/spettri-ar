public enum GameMode: String, CaseIterable, Codable, Sendable {
    case training, survival, timeAttack

    public var label: String {
        switch self {
        case .training: "Allenamento"
        case .survival: "Sopravvivenza"
        case .timeAttack: "Time Attack"
        }
    }
}

public enum TrainingTarget: String, CaseIterable, Codable, Sendable {
    case staticTarget, moving

    public var label: String {
        switch self {
        case .staticTarget: "Statici"
        case .moving: "Mobili"
        }
    }
}

public enum Difficulty: String, CaseIterable, Codable, Sendable {
    case easy, normal, hard, expert

    public var label: String {
        switch self {
        case .easy: "Facile"
        case .normal: "Normale"
        case .hard: "Difficile"
        case .expert: "Estrema"
        }
    }

    public var healthMultiplier: Float {
        switch self {
        case .easy: 0.75
        case .normal: 1
        case .hard: 1.25
        case .expert: 1.5
        }
    }

    public var speedMultiplier: Float { GameplayTuning().flightMultiplier(difficulty: self, wave: 1) }

    public var attackMultiplier: Float {
        switch self {
        case .easy: 0.6
        case .normal: 1
        case .hard: 1.25
        case .expert: 1.5
        }
    }
}

public enum DroneKind: String, CaseIterable, Codable, Sendable {
    case scout, sentinel, titan, phantom

    public var label: String {
        switch self {
        case .scout: "Scout"
        case .sentinel: "Sentinel"
        case .titan: "Titan"
        case .phantom: "Phantom"
        }
    }

    public var configuration: DroneConfiguration {
        switch self {
        case .scout:
            DroneConfiguration(health: TuningControl.scoutHealth.spec.initial, shield: TuningControl.scoutShield.spec.initial, radius: 0.20, speed: 1, attackDamage: 6, score: 100)
        case .sentinel:
            DroneConfiguration(health: TuningControl.sentinelHealth.spec.initial, shield: TuningControl.sentinelShield.spec.initial, radius: 0.25, speed: 0.82, attackDamage: 10, score: 150)
        case .titan:
            DroneConfiguration(health: TuningControl.titanHealth.spec.initial, shield: TuningControl.titanShield.spec.initial, radius: 0.33, speed: 0.55, attackDamage: 16, score: 250)
        case .phantom:
            DroneConfiguration(health: TuningControl.phantomHealth.spec.initial, shield: TuningControl.phantomShield.spec.initial, radius: 0.22, speed: 1.2, attackDamage: 12, score: 200)
        }
    }
}

public struct DroneConfiguration: Sendable, Equatable {
    public let health: Float
    public let shield: Float
    /// Radius in meters and speed relative to the tactical movement speed.
    public let radius: Float
    public let speed: Float
    public let attackDamage: Float
    public let score: Int
}

public enum BonusKind: String, CaseIterable, Codable, Sendable {
    case shield, energyRecharge, slow, disable, scoreMultiplier

    public var label: String {
        switch self {
        case .shield: "Scudo temporaneo"
        case .energyRecharge: "Ricarica energetica"
        case .slow: "Rallentamento"
        case .disable: "Impulso disabilitante"
        case .scoreMultiplier: "Moltiplicatore punti"
        }
    }

    public var duration: Float {
        switch self {
        case .shield: 8
        case .energyRecharge: 0
        case .slow: 6
        case .disable: 4
        case .scoreMultiplier: 10
        }
    }
}

public struct MatchConfiguration: Codable, Sendable, Equatable {
    public var mode: GameMode
    public var difficulty: Difficulty
    public var weapon: WeaponKind
    public var trainingTarget: TrainingTarget
    public var unlimitedTraining: Bool
    public var timeLimit: Int

    public init(mode: GameMode = .training, difficulty: Difficulty = .normal, weapon: WeaponKind = .lx1,
                trainingTarget: TrainingTarget = .moving, unlimitedTraining: Bool = true, timeLimit: Int = 60) {
        self.mode = mode
        self.difficulty = difficulty
        self.weapon = weapon
        self.trainingTarget = trainingTarget
        self.unlimitedTraining = unlimitedTraining
        self.timeLimit = timeLimit
    }
}
