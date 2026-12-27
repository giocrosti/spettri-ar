import XCTest
import simd
@testable import VectorARCore

final class DarknessTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let player = SIMD3<Float>(0, 1.5, 3)

    private func gate() throws -> GhostGate {
        try XCTUnwrap(GhostGate(kind: .door, first: [-0.45, 1.2, 0], second: [0.45, 1.2, 0], viewer: player, floor: 0))
    }

    private func step(_ match: inout GhostMatch) -> [GhostMatch.Event] {
        match.update(dt, player: player, sight: { _ in true }, reach: { _, _, range in range }, blocked: { _ in false })
    }

    func testRoomGetsDarkerWaveByWave() {
        for (wave, light) in [(1, Float(0.70)), (2, 0.60), (3, 0.50), (4, 0.40), (5, 0.12), (6, 0.12), (30, 0.12)] {
            XCTAssertEqual(Darkness.target(level: .hard, wave: wave, phase: .fighting), light)
            XCTAssertEqual(Darkness.target(level: .normal, wave: wave, phase: .fighting), light)
        }
        // Le pause prima del buio tengono la luce dell'ondata, quelle dopo lasciano arrivare alle casse.
        XCTAssertEqual(Darkness.target(level: .hard, wave: 3, phase: .pause), 0.50)
        XCTAssertEqual(Darkness.target(level: .hard, wave: 5, phase: .pause), 0.45)
        XCTAssertEqual(Darkness.target(level: .hard, wave: 0, phase: .pause), 1)
        XCTAssertEqual(Darkness.target(level: .hard, wave: 7, phase: .lost), 1)
        XCTAssertEqual(Darkness.target(level: .nightmare, wave: 2, phase: .fighting), 0.60)
        XCTAssertEqual(Darkness.target(level: .nightmare, wave: 3, phase: .fighting), 0.12)
    }

    /// Tremolio due volte, interruttore, torcia dopo un secondo e mezzo, e quattro secondi prima del primo fantasma.
    func testTheBlackoutHappensInOrder() throws {
        for level in GhostLevel.allCases {
            let last = Darkness.blackout(level) - 1
            var match = GhostMatch(level: level, gates: [try gate()], skipping: last, interval: 15)
            match.harmless = true
            var time: Float = 0
            var moments: [(event: Darkness.Event, time: Float)] = []
            var first: Float?
            while first == nil && time < 60 {
                for event in step(&match) { if case .light(let change) = event { moments.append((change, time)) } }
                time += dt
                if match.horde.living > 0 { first = time }
            }
            XCTAssertEqual(moments.map(\.event), [.flicker, .flicker, .blackout, .torch])
            guard moments.count == 4 else { return }
            XCTAssertLessThanOrEqual(moments[2].time - moments[0].time, Darkness.warning)
            XCTAssertEqual(moments[3].time - moments[2].time, 1.5, accuracy: 0.05)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(first) - moments[3].time, 3.95)
            XCTAssertEqual(match.darkness.light, 0.12, accuracy: 0.001)
            XCTAssertTrue(match.darkness.torch)
        }
    }

    /// Chi salta la pausa vede lo stesso l'avviso.
    func testSkippingThePauseKeepsTheWarning() throws {
        var match = GhostMatch(level: .hard, gates: [try gate()], skipping: 4)
        match.skipPause()
        var flickers = 0
        for _ in 0..<(60 * 4) { flickers += step(&match).filter { $0 == .light(.flicker) }.count }
        XCTAssertEqual(flickers, 2)
        XCTAssertEqual(match.wave, 5)
    }

    func testLightNeverJumpsExceptAtTheSwitch() throws {
        var match = GhostMatch(level: .hard, gates: [try gate()])
        match.harmless = true
        match.darkness.steady = true
        var before = match.darkness.light
        for _ in 0..<(60 * 30) {
            let events = step(&match)
            XCTAssertLessThan(abs(match.darkness.light - before), 0.02)
            XCTAssertFalse(events.contains(.light(.blackout)))
            before = match.darkness.light
        }
        XCTAssertEqual(before, 0.70, accuracy: 0.001)
        XCTAssertFalse(match.darkness.torch)
    }

    /// Mai piu' di tre lampi al secondo, e nessuno con "Riduci effetti".
    func testFlashesAreRareAndCanBeTurnedOff() {
        func flashes(steady: Bool) -> Int {
            var dark = Darkness()
            dark.steady = steady
            var count = 0
            for frame in 0..<600 {
                _ = dark.update(dt, level: .hard, wave: 7, phase: .fighting, countdown: 0)
                let before = dark.flash
                // Una minigun: venti colpi al secondo.
                if frame % 3 == 0 { dark.shot() }
                if dark.flash > before { count += 1 }
            }
            return count
        }
        XCTAssertLessThanOrEqual(flashes(steady: false), 30)
        XCTAssertGreaterThan(flashes(steady: false), 20)
        XCTAssertEqual(flashes(steady: true), 0)
    }

    func testTorchBeamHasTheAskedShape() {
        XCTAssertEqual(Darkness.beam(offset: 0, distance: 1), 1)
        XCTAssertEqual(Darkness.beam(offset: 0.22, distance: 2), 1)
        XCTAssertEqual(Darkness.beam(offset: 0.45, distance: 1), 0)
        XCTAssertEqual(Darkness.beam(offset: 0, distance: 5), 0.35, accuracy: 0.001)
        XCTAssertEqual(Darkness.beam(offset: 0, distance: 40), 0.35, accuracy: 0.001)
        var before: Float = 1
        for step in 0...50 {
            let next = Darkness.beam(offset: Float(step) / 100, distance: 1)
            XCTAssertLessThanOrEqual(next, before)
            before = next
        }
    }

    func testEveningAndDayLookAlike() {
        XCTAssertEqual(Darkness.corrected(0.4, ambient: 1000), 0.4, accuracy: 0.001)
        XCTAssertGreaterThan(Darkness.corrected(0.4, ambient: 300), 0.4)
        XCTAssertLessThan(Darkness.corrected(0.4, ambient: 2500), 0.4)
        XCTAssertLessThanOrEqual(Darkness.corrected(0.12, ambient: 1), 0.18)
        XCTAssertEqual(Darkness.corrected(1, ambient: 100), 1)
        XCTAssertEqual(Darkness.corrected(0.4, ambient: nil), 0.4)
    }

    /// L'ondata del buio e' piu' leggera, quella dopo torna ai numeri di sempre.
    func testTheFirstDarkWaveIsGentler() {
        for level in GhostLevel.allCases {
            let dark = Darkness.blackout(level)
            let before = WaveRules(level: level, wave: dark - 1), now = WaveRules(level: level, wave: dark), after = WaveRules(level: level, wave: dark + 1)
            XCTAssertLessThan(now.count, after.count)
            XCTAssertLessThan(now.tuning(.shroud).speed, before.tuning(.shroud).speed)
            XCTAssertGreaterThan(after.tuning(.shroud).speed, before.tuning(.shroud).speed)
        }
        // Tredici fantasmi meno un quarto.
        XCTAssertEqual(WaveRules(level: .hard, wave: 5).count, 10)
        XCTAssertEqual(WaveRules(level: .hard, wave: 6).count, 15)
    }

    // MARK: - Prezzi

    /// Se fallisce, un'arma e' tornata fuori portata per chi perde alla sesta.
    func testEveryWeaponIsAffordableByTheFifthWave() throws {
        let expected: [WeaponKind: Int] = [.m45: 2, .pdw57: 2, .smg9: 2, .sg12: 3, .ar556: 3, .ak762: 3, .lx1: 4,
                                           .mg5: 4, .sr8: 4, .lxc: 4, .gl40: 4, .tz9: 5, .vx6: 5]
        for kind in GhostShop.stock {
            XCTAssertEqual(try XCTUnwrap(GhostEconomy.wave(for: kind)), expected[kind], "\(kind)")
        }
        let purse = GhostEconomy.purse(waves: 5)
        XCTAssertEqual(purse, purse.sorted())
        XCTAssertGreaterThan(purse[4], GhostShop.price(.vx6))
    }

    /// La stima non deve allontanarsi da quello che si guadagna davvero giocando.
    func testThePurseMatchesARealMatch() throws {
        var match = GhostMatch(level: .hard, gates: [try gate()])
        match.harmless = true
        var time: Float = 0
        while match.phase != .pause || match.wave < 3, time < 60 * 10 {
            _ = step(&match)
            time += dt
            guard Int(time * 60) % 12 == 0, let ghost = match.horde.slots.compactMap({ $0 }).first(where: { $0.phase == .hunting }) else { continue }
            _ = match.shoot(origin: player, direction: simd_normalize(ghost.pose.world([0, 0.9, 0]) - player), cover: nil)
        }
        XCTAssertEqual(match.wave, 3)
        XCTAssertEqual(Float(match.money), Float(GhostEconomy.purse(waves: 3)[2]), accuracy: 400)
    }

    func testTastingAWeaponLastsAMinuteAndCostsNothing() throws {
        var match = GhostMatch.taste(.vx6, gates: [try gate()])
        XCTAssertEqual(match.arsenal.current.kind, .vx6)
        XCTAssertEqual(match.money, 0)
        var time: Float = 0
        var ended = false
        while !ended && time < 90 {
            for event in step(&match) {
                if event == .tasted { ended = true }
                if case .light = event { XCTFail("nella prova non fa buio") }
                XCTAssertNotEqual(event, .lost)
            }
            time += dt
        }
        XCTAssertEqual(time, GhostMatch.tasteTime, accuracy: 0.1)
        XCTAssertEqual(match.phase, .lost)
        XCTAssertEqual(match.health.value, 100)
    }

    // MARK: - Danno e colpi

    func testDamageComesFromTheRightSide() {
        var camera = matrix_identity_float4x4
        camera.columns.3 = [1, 1.5, 2, 1]
        // Si guarda verso z negativa.
        XCTAssertEqual(DamageCompass.angle(from: [1, 1, -3], camera: camera), 0, accuracy: 0.01)
        XCTAssertEqual(DamageCompass.angle(from: [4, 1, 2], camera: camera), .pi / 2, accuracy: 0.01)
        XCTAssertEqual(DamageCompass.angle(from: [-4, 1, 2], camera: camera), -.pi / 2, accuracy: 0.01)
        XCTAssertEqual(abs(DamageCompass.angle(from: [1, 1, 8], camera: camera)), .pi, accuracy: 0.01)
        // Anche col telefono puntato quasi a terra.
        let down = simd_float4x4(simd_quatf(angle: -1.4, axis: [1, 0, 0]))
        XCTAssertEqual(DamageCompass.angle(from: [0, 0, -3], camera: down), 0, accuracy: 0.01)
        XCTAssertTrue(DamageCompass.angle(from: .zero, camera: matrix_identity_float4x4).isFinite)
    }

    func testScreamsTellWhereTheyComeFrom() throws {
        var match = GhostMatch(level: .hard, gates: [try gate()], skipping: 6)
        match.harmless = true
        var origins: [SIMD3<Float>] = []
        for _ in 0..<(60 * 60) where origins.isEmpty {
            for event in step(&match) { if case .screamHit(let place) = event { origins.append(place) } }
        }
        let origin = try XCTUnwrap(origins.first)
        XCTAssertGreaterThan(simd_distance(origin, player), 0.5)
    }

    func testSurfacesSoundLikeWhatTheyAre() {
        let pane = FloorPlan.Wall(a: [-1, 0], b: [1, 0], glass: true), wall = FloorPlan.Wall(a: [-1, 3], b: [1, 3])
        func surface(_ point: SIMD3<Float>, _ normal: SIMD3<Float>, _ kind: FloorKind = .wall) -> HitSurface {
            HitSurface(at: point, normal: normal, floor: 0, kind: kind, panes: [pane, wall])
        }
        XCTAssertEqual(surface([0.3, 1.2, 0.05], [0, 0, 1]), .glass)
        XCTAssertEqual(surface([0.3, 1.2, 3], [0, 0, -1]), .wall)
        XCTAssertEqual(surface([2, 0, 1], [0, 1, 0], .free), .wood)
        XCTAssertEqual(surface([2, 0.6, 1], [1, 0, 0], .furniture), .wood)
        XCTAssertEqual(surface([0, 2.6, 1.5], [0, -1, 0], .free), .wall)
    }

    func testHolesAreFewAndFade() {
        var holes = BulletHoles()
        let slots = (0..<30).map { _ in holes.add() }
        XCTAssertEqual(Set(slots).count, 24)
        XCTAssertEqual(slots[24], slots[0])
        XCTAssertEqual(holes.visible, 24)
        for _ in 0..<(60 * 16) { holes.update(dt) }
        XCTAssertEqual(holes.opacity(0), 1)
        for _ in 0..<(60 * 3) { holes.update(dt) }
        XCTAssertLessThan(holes.opacity(0), 0.5)
        for _ in 0..<(60 * 2) { holes.update(dt) }
        XCTAssertEqual(holes.visible, 0)
        XCTAssertEqual(holes.opacity(0), 0)
    }

    func testGhostsWearDownShotByShot() {
        XCTAssertEqual(GhostWear(health: 100, full: 100).torn, 0)
        XCTAssertEqual(GhostWear(health: 100, full: 100).tone, 1)
        // Cinque colpi uguali: uno strappo in piu' ogni volta.
        XCTAssertEqual((1...4).map { GhostWear(health: 100 - 20.01 * Float($0), full: 100).torn }, [1, 2, 3, 4])
        XCTAssertEqual(GhostWear(health: 0, full: 100).torn, 4)
        XCTAssertEqual(GhostWear(health: 10, full: 0).torn, 0)
    }

    // MARK: - Musica e battito

    func testMusicWaitsForThreeGhostsAndStepsAsideForNewOnes() {
        var score = GhostScore()
        func play(_ seconds: Float, living: Int, red: Bool = false, fighting: Bool = true) {
            for _ in 0..<Int(seconds * 60) { score.update(dt, living: living, red: red, entered: false, fighting: fighting) }
        }
        play(5, living: 2)
        XCTAssertEqual(score.tension, 0)
        play(5, living: 3)
        XCTAssertEqual(score.tension, 1)
        XCTAssertEqual(score.combat, 0)
        play(5, living: 5)
        XCTAssertEqual(score.combat, 1)
        score.update(dt, living: 6, red: false, entered: true, fighting: true)
        play(1, living: 6)
        XCTAssertLessThan(score.tension, 0.35)
        play(5, living: 3, red: true)
        XCTAssertEqual(score.combat, 1)
        play(2, living: 6, fighting: false)
        XCTAssertEqual(score.tension, 0)
        XCTAssertEqual(score.combat, 0)
    }

    func testHeartBeatsFasterNearTheEnd() throws {
        XCTAssertNil(Heartbeat.interval(health: 30))
        XCTAssertNil(Heartbeat.interval(health: 0))
        XCTAssertLessThan(try XCTUnwrap(Heartbeat.interval(health: 5)), try XCTUnwrap(Heartbeat.interval(health: 25)))
        func beats(_ health: Float) -> Int {
            var heart = Heartbeat()
            return (0..<600).filter { _ in heart.update(dt, health: health) }.count
        }
        XCTAssertEqual(beats(80), 0)
        XCTAssertGreaterThan(beats(3), beats(28))
        XCTAssertGreaterThan(beats(28), 8)
    }
}
