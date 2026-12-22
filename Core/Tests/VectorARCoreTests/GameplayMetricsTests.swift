import XCTest
@testable import VectorARCore

final class GameplayMetricsTests: XCTestCase {
    func testFrameGroupsAndSpawnSpike() throws {
        var profile = FrameProfile()
        var costs = FrameProfile.Costs()
        for i in 1...100 {
            costs.spawned = i == 100
            profile.record(costs, interval: Double(i), count: 4, thermal: "fair", wave: 3, fps: 60)
        }
        profile.record(costs, interval: 1, count: 3, thermal: "nominal", wave: 2, fps: 60)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: [String: [String: Any]]]
        XCTAssertEqual(json?.count, 2)
        let group = json?["wave3plus.drones4.fair.fps60"]
        XCTAssertEqual(group?["interval"]?["p95"] as? Int, 95)
        XCTAssertEqual(group?["spawnInterval"]?["over50ms"] as? Int, 1)
    }

    func testEntryAndPopulationJSON() throws {
        var metrics = GameplayMetrics()
        metrics.population(active: 3, hidden: 1, limit: 3, thermal: "fair")
        metrics.recordEntry(stage: .live, kind: .titan, distance: 1.02, wait: 2.4, wave: 3)
        let data = try JSONSerialization.jsonObject(with: JSONEncoder().encode(metrics)) as? [String: Any]
        XCTAssertEqual(data?["activeDrones"] as? Int, 3)
        XCTAssertEqual(data?["hiddenDrones"] as? Int, 1)
        XCTAssertEqual(data?["thermalLimit"] as? Int, 3)
        XCTAssertEqual((data?["entries"] as? [[String:Any]])?.first?["stage"] as? String, "live")
    }

    func testBurstFramesAreSeparatedFromOrdinaryFrames() {
        var metrics = GameplayMetrics()
        metrics.recordSimulation(milliseconds: 100)
        metrics.recordSimulation(milliseconds: .nan, fourDronesFiring: true)
        for i in 1...100 { metrics.recordSimulation(milliseconds: Double(i), fourDronesFiring: true) }
        XCTAssertEqual(metrics.automaticFrames, 100)
        XCTAssertEqual(metrics.fourDroneAutomatic.p50, 50)
        XCTAssertEqual(metrics.fourDroneAutomatic.p95, 95)
        XCTAssertEqual(metrics.simulation.p95, 96)
    }

    func testNearestBlockGapAndHiddenPrecedence() throws {
        var metrics = GameplayMetrics()
        var probe = GameplayMetrics.ShotProbe()
        probe.observe(entry: 1, visible: true, surface: 2)
        probe.observe(entry: 2.2, visible: false, surface: 2)
        probe.observe(entry: .nan, visible: true, surface: 2)
        XCTAssertNil(probe.gap)
        XCTAssertFalse(probe.hidden)
        probe.observe(entry: 3, visible: true, surface: 2)
        probe.observe(entry: 2.125, visible: true, surface: 2)
        XCTAssertEqual(metrics.recordShot(.blocked, number: 1, probe: probe, before: [], after: []), .blocked)
        XCTAssertEqual(metrics.blockedShots.first?.gapMeters, 0.125)
        probe.observe(entry: 1, visible: false, surface: 2)
        XCTAssertEqual(metrics.recordShot(.blocked, number: 2, probe: probe, before: [], after: []), .hidden)
        XCTAssertEqual(metrics.recordShot(.miss, number: 3, probe: .init(), before: [], after: []), .miss)
        metrics.recordShot(.blocked, number: 4, probe: .init(), before: [], after: [])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(metrics))
        let data = try XCTUnwrap(json as? [String: Any])
        let blocks = try XCTUnwrap(data["blockedShots"] as? [[String: Any]])
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks.first?["gapMeters"] as? Double, 0.125)
        XCTAssertEqual(blocks.last?["shot"] as? Int, 4)
        XCTAssertNil(blocks.last?["gapMeters"])
        XCTAssertEqual((data["counters"] as? [String: Int])?["shot.blocked.surface"], 2)
        XCTAssertEqual(metrics.counters.values.reduce(0, +), 4)
    }

    func testShieldOnlyHullAndKillCountOncePerShot() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .timeAttack, weapon: .ak762))
        _ = try XCTUnwrap(match.spawnDrone())
        let sentinel = try XCTUnwrap(match.spawnDrone())
        var metrics = GameplayMetrics()
        for (index, expected) in [GameplayMetrics.Outcome.shield, .hit, .hit].enumerated() {
            let before = match.drones
            match.update(deltaTime: 1)
            XCTAssertTrue(match.fire())
            let impact = ShotImpact(targetID: sentinel.id, damage: index == 2 ? 150 : 10, distance: 2)
            let result = try XCTUnwrap(match.resolveShot(.hit, impacts: [impact, impact]))
            XCTAssertEqual(metrics.recordShot(result, number: index + 1, probe: .init(),
                                               before: before, after: match.drones), expected)
        }
        XCTAssertEqual(metrics.counters["shot.shield"], 1)
        XCTAssertEqual(metrics.counters["shot.hit"], 2)
        XCTAssertEqual(metrics.counters.values.reduce(0, +), match.stats.shots)
    }

    func testCountsAndPercentiles() {
        var metrics = GameplayMetrics()
        metrics.record("blocked")
        metrics.record("blocked")
        for value in 1...100 { metrics.recordSimulation(milliseconds: Double(value)) }
        metrics.recordRendering(milliseconds: 4)
        metrics.recordRendering(milliseconds: .nan)
        XCTAssertEqual(metrics.counters["blocked"], 2)
        XCTAssertEqual(metrics.simulation.p50, 50)
        XCTAssertEqual(metrics.simulation.p95, 95)
        XCTAssertEqual(metrics.rendering.p95, 4)
        XCTAssertNoThrow(try JSONEncoder().encode(metrics))
    }
}
