import XCTest
import simd
import VectorARCore

final class BallisticsTests: XCTestCase {
    func testMissingTriggerUsesRealRadiusAndNeverCrossesSurface() throws {
        let entry = try XCTUnwrap(ArenaCollision.raySphere(origin: .zero, direction: [0, 0, -1],
            center: [0, 0, -3], radius: 0.2, maxDistance: 30))
        XCTAssertEqual(entry, 2.8, accuracy: 0.0001)
        XCTAssertTrue(Ballistics.precedesSurface(entry: entry, surface: nil))
        XCTAssertTrue(Ballistics.precedesSurface(entry: entry, surface: 3))
        XCTAssertFalse(Ballistics.precedesSurface(entry: entry, surface: 2.79))
        XCTAssertFalse(Ballistics.precedesSurface(entry: entry, surface: entry))
        XCTAssertFalse(Ballistics.precedesSurface(entry: .nan, surface: nil))
        XCTAssertNil(ArenaCollision.raySphere(origin: .zero, direction: [0, 0, -1],
            center: [0.21, 0, -3], radius: 0.2, maxDistance: 30))
    }

    let forward = SIMD3<Float>(0, 0, -1)

    func testAssistanceIncreasesInADSAndFallsOffAfterEightMeters() {
        var tuning = GameplayTuning()
        tuning.aimAssistDegrees = 6
        tuning.assistRange = 8
        tuning.adsAssistMultiplier = 1.25
        tuning.autoAssistMultiplier = 0.7
        let offset = SIMD3<Float>(0.35, 0, -3)
        XCTAssertNil(Ballistics.assistAngle(to: offset, forward: forward, tuning: tuning, weapon: .lx1, aiming: false))
        XCTAssertNotNil(Ballistics.assistAngle(to: offset, forward: forward, tuning: tuning, weapon: .lx1, aiming: true))
        XCTAssertNil(Ballistics.assistAngle(to: offset, forward: forward, tuning: tuning, weapon: .smg9, aiming: true))
        XCTAssertNil(Ballistics.assistAngle(to: offset * 4, forward: forward, tuning: tuning, weapon: .lx1, aiming: true))
        tuning.aimAssistDegrees = 0
        XCTAssertNil(Ballistics.assistAngle(to: offset, forward: forward, tuning: tuning, weapon: .lx1, aiming: true))
    }

    func testCoverStopsExpandedHitboxAndToleranceButAllowsExposedTarget() {
        var probe = GameplayMetrics.ShotProbe()
        let target = Ballistics.Target(id: 1, center: [0,0,-3], radius: 0.2)
        for cast in [[Int: Float](), [1: Float(2.7)]] {
            for surface: Float in [2.65, 2.75, 2.85] {
                let contact = Ballistics.contact(origin: .zero, direction: forward, range: 30,
                    targets: [target], castDistances: cast, surface: surface, tuning: GameplayTuning(),
                    solidCover: true, probe: &probe)
                XCTAssertEqual(contact.targetID, surface > 2.8 ? 1 : nil)
            }
        }
    }

    func testSweepUsesScaledRadiusAndSurfaceTolerance() throws {
        var tuning = GameplayTuning()
        tuning.hitboxScale = 1.25
        tuning.bulletRadius = 0.05
        tuning.meshTolerance = 0.015
        let target = Ballistics.Target(id: 1, center: [0.27, 0, -3], radius: 0.2)
        var probe = GameplayMetrics.ShotProbe()
        let hit = Ballistics.contact(origin: .zero, direction: forward, range: 30,
            targets: [target], castDistances: [:], surface: nil, tuning: tuning, probe: &probe)
        let entry = try XCTUnwrap(hit.distance)
        XCTAssertEqual(hit.targetID, target.id)
        XCTAssertEqual(hit.registration, "sphere")
        for (surface, expected) in [(entry - 0.01, target.id as Int?), (entry - 0.02, nil)] {
            let contact = Ballistics.contact(origin: .zero, direction: forward, range: 30,
                targets: [target], castDistances: [:], surface: surface, tuning: tuning, probe: &probe)
            XCTAssertEqual(contact.targetID, expected)
        }
    }

    func testNearestContactIncludesMissingTriggerAndRejectsOcclusion() {
        var tuning = GameplayTuning()
        tuning.hitboxScale = 1
        tuning.bulletRadius = 0.02
        tuning.meshTolerance = 0.01
        let near = Ballistics.Target(id: 1, center: [0, 0, -2], radius: 0.2)
        let far = Ballistics.Target(id: 2, center: [0, 0, -4], radius: 0.2)
        var probe = GameplayMetrics.ShotProbe()
        let hit = Ballistics.contact(origin: .zero, direction: forward, range: 30,
            targets: [far, near], castDistances: [far.id: 3.78], surface: nil, tuning: tuning, probe: &probe)
        XCTAssertEqual(hit.targetID, near.id)
        let blocked = Ballistics.contact(origin: .zero, direction: forward, range: 30,
            targets: [far, near], castDistances: [far.id: 3.78, near.id: 1.78],
            surface: 1.7, tuning: tuning, probe: &probe)
        XCTAssertNil(blocked.targetID)
        XCTAssertEqual(blocked.distance, 1.7)
        XCTAssertEqual(blocked.registration, "surface")
    }

    func testDispersionBuildsAtActualAutomaticCadence() {
        for kind in WeaponKind.allCases where kind.primary {
            let gun = kind.configuration
            var pattern = Ballistics.Pattern()
            XCTAssertEqual(pattern.shot(spec: gun, aiming: false, limit: 10), .zero)
            pattern.update(dt: 1 / gun.shotsPerSecond, spec: gun)
            XCTAssertNotEqual(pattern.shot(spec: gun, aiming: false, limit: 10), .zero)
            XCTAssertGreaterThan(pattern.spread, gun.growth)
            pattern.update(dt: gun.spreadRecovery, spec: gun)
            XCTAssertEqual(pattern.spread, 0)
        }
    }

    func testSeededRecoilSpreadAndRecovery() {
        let spec = WeaponKind.ak762.configuration
        var first = Ballistics.Pattern(seed: 47)
        var second = first
        XCTAssertEqual(first.shot(spec: spec, aiming: false, limit: 10), .zero)
        XCTAssertEqual(second.shot(spec: spec, aiming: false, limit: 10), .zero)
        XCTAssertGreaterThan(first.offset.y, 0)
        let spread = first.shot(spec: spec, aiming: false, limit: 10)
        XCTAssertEqual(second.shot(spec: spec, aiming: false, limit: 10), spread)
        XCTAssertNotEqual(spread, .zero)
        first.update(dt: 0.5, spec: spec)
        XCTAssertEqual(first.offset, .zero)
        XCTAssertEqual(first.spread, 0)
    }
}
