import Foundation

/// CPU wall time in milliseconds. One record per scene update, including
/// catch-up steps. The next update closes the interval of the preceding frame.
public struct FrameProfile: Encodable, Sendable {
    public struct Costs: Sendable {
        public var movement = 0.0, perception = 0.0, mask = 0.0, spawn = 0.0, hud = 0.0
        public var spawned = false
        public init() {}
    }

    private struct Sample: Sendable {
        let costs: Costs
        let interval: Double
    }

    public struct Distribution: Encodable, Sendable {
        public let count: Int
        public let p50: Double?
        public let p95: Double?
        public let maximum: Double?
        public let over50ms: Int
        init(_ times: [Double]) {
            let sorted = times.sorted()
            count = times.count
            p50 = sorted.isEmpty ? nil : sorted[(sorted.count - 1) / 2]
            p95 = sorted.isEmpty ? nil : sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
            maximum = sorted.last
            over50ms = times.filter { $0 > 50 }.count
        }
    }

    private struct Bucket: Sendable {
        var samples: [Sample] = []
        var cursor = 0
        mutating func add(_ sample: Sample) {
            if samples.count < 24000 { samples.append(sample) }
            else { samples[cursor] = sample; cursor = (cursor + 1) % samples.count }
        }
        var report: [String: Distribution] {
            ["interval": Distribution(samples.map { $0.interval }),
             "spawnInterval": Distribution(samples.filter { $0.costs.spawned }.map { $0.interval }),
             "perception": Distribution(samples.map { $0.costs.perception }),
             "movement": Distribution(samples.map { $0.costs.movement }),
             "coverMask": Distribution(samples.map { $0.costs.mask }),
             "spawn": Distribution(samples.map { $0.costs.spawn }),
             "hud": Distribution(samples.map { $0.costs.hud })]
        }
    }

    private var groups: [String: Bucket] = [:]
    public init() {}
    public mutating func record(_ costs: Costs, interval: Double, count: Int, thermal: String, wave: Int, fps: Int) {
        guard interval.isFinite, interval > 0 else { return }
        let key = "wave\(wave >= 3 ? "3plus" : "1-2").drones\(count).\(thermal).fps\(fps)"
        groups[key, default: Bucket()].add(Sample(costs: costs, interval: interval))
    }
    public func encode(to encoder: Encoder) throws {
        try groups.mapValues { $0.report }.encode(to: encoder)
    }
}
