import Foundation

/// Bounded timing samples and event counts for a gameplay session.
public struct GameplayMetrics: Encodable, Sendable {
    public var frames = FrameProfile()
    public struct Entry: Encodable, Sendable {
        public let stage: String
        public let kind: String
        public let distance: Float
        public let waitSeconds: Double
        public let wave: Int
    }
    public private(set) var entries: [Entry] = []
    public private(set) var activeDrones = 0
    public private(set) var hiddenDrones = 0
    public private(set) var thermalLimit = 0
    public private(set) var thermalState = ""

    public mutating func recordEntry(stage: EntrySearch.Stage, kind: DroneKind, distance: Float, wait: Double, wave: Int) {
        if entries.count == Self.sampleLimit { entries.removeFirst() }
        entries.append(Entry(stage: stage.rawValue, kind: kind.rawValue, distance: distance, waitSeconds: wait, wave: wave))
        record("spawn.success." + stage.rawValue)
    }

    public mutating func population(active: Int, hidden: Int, limit: Int, thermal: String) {
        activeDrones = active
        hiddenDrones = hidden
        thermalLimit = limit
        thermalState = thermal
    }

    public struct Timing: Encodable, Sendable {
        public let p50: Double?
        public let p95: Double?
    }

    public enum Outcome: String, CaseIterable, Sendable {
        case hit = "shot.hit"
        case shield = "shot.shield"
        case blocked = "shot.blocked.surface"
        case miss = "shot.miss"
        case hidden = "shot.notVisible"
    }

    /// Passive observations only. Never change which entity receives damage.
    public struct ShotProbe: Sendable {
        public private(set) var hidden = false
        public private(set) var gap: Float?

        public init() {}

        public mutating func observe(entry: Float, visible: Bool, surface: Float?) {
            guard entry.isFinite, entry >= 0 else { return }
            if !visible, entry <= (surface ?? .infinity) { hidden = true }
            guard visible, let surface, surface.isFinite, surface >= 0, entry >= surface else { return }
            gap = min(gap ?? .infinity, entry - surface)
        }
    }

    public struct Block: Encodable, Sendable {
        public let shot: Int
        public let gapMeters: Float?
    }

    public private(set) var counters = Dictionary(uniqueKeysWithValues: Outcome.allCases.map { ($0.rawValue, 0) })
    public private(set) var blockedShots: [Block] = []

    /// Count a trigger once, even for multiple pellets or blast targets.
    @discardableResult
    public mutating func recordShot(_ resolution: ShotResolution, number: Int, probe: ShotProbe,
                                    before: [MatchDrone], after: [MatchDrone]) -> Outcome {
        let outcome: Outcome
        switch resolution {
        case .destroyed: outcome = .hit
        case .hit:
            let hullDamage = before.contains { old in
                after.contains { $0.id == old.id && $0.health < old.health }
            }
            outcome = hullDamage ? .hit : .shield
        case .miss, .blocked:
            if probe.hidden { outcome = .hidden }
            else if resolution == .blocked {
                outcome = .blocked
                if blockedShots.count == Self.sampleLimit { blockedShots.removeFirst() }
                blockedShots.append(Block(shot: number, gapMeters: probe.gap))
            } else { outcome = .miss }
        }
        record(outcome.rawValue)
        return outcome
    }
    private var automaticSamples: [Double] = []
    public var fourDroneAutomatic: Timing { timing(automaticSamples) }
    public var automaticFrames: Int { automaticSamples.count }
    private var simulationSamples: [Double] = []
    private var renderingSamples: [Double] = []
    private static let sampleLimit = 1024

    public init() {}

    public mutating func record(_ cause: String) {
        counters[cause, default: 0] += 1
    }

    public mutating func recordSimulation(milliseconds: Double, fourDronesFiring: Bool = false) {
        if fourDronesFiring { Self.append(milliseconds, to: &automaticSamples) }
        Self.append(milliseconds, to: &simulationSamples)
    }

    public mutating func recordRendering(milliseconds: Double) {
        Self.append(milliseconds, to: &renderingSamples)
    }

    public var simulation: Timing { timing(simulationSamples) }
    public var rendering: Timing { timing(renderingSamples) }

    private static func append(_ value: Double, to samples: inout [Double]) {
        guard value.isFinite, value >= 0 else { return }
        if samples.count == sampleLimit { samples.removeFirst() }
        samples.append(value)
    }

    private func timing(_ samples: [Double]) -> Timing {
        let sorted = samples.sorted()
        func percentile(_ fraction: Double) -> Double? {
            guard !sorted.isEmpty else { return nil }
            return sorted[Int(ceil(Double(sorted.count) * fraction)) - 1]
        }
        return Timing(p50: percentile(0.50), p95: percentile(0.95))
    }

    private enum CodingKeys: String, CodingKey { case frames, entries, activeDrones, hiddenDrones, thermalLimit, thermalState, counters, simulation, rendering, blockedShots, fourDroneAutomatic, automaticFrames }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(frames, forKey: .frames)
        try container.encode(entries, forKey: .entries)
        try container.encode(activeDrones, forKey: .activeDrones)
        try container.encode(hiddenDrones, forKey: .hiddenDrones)
        try container.encode(thermalLimit, forKey: .thermalLimit)
        try container.encode(thermalState, forKey: .thermalState)
        try container.encode(counters, forKey: .counters)
        try container.encode(blockedShots, forKey: .blockedShots)
        try container.encode(fourDroneAutomatic, forKey: .fourDroneAutomatic)
        try container.encode(automaticFrames, forKey: .automaticFrames)
        try container.encode(simulation, forKey: .simulation)
        try container.encode(rendering, forKey: .rendering)
    }
}

