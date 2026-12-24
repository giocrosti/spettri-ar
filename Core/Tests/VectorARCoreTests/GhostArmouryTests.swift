import XCTest
import simd
@testable import VectorARCore

/// Armi nuove, fantasma rosso e fantasmini.
final class GhostArmouryTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let player = SIMD3<Float>(0, 1.5, 4)
    private let clear: (SIMD3<Float>, SIMD3<Float>, Float) -> Float = { _, _, range in range }

    private func gate() throws -> GhostGate {
        try XCTUnwrap(GhostGate(kind: .door, first: [-0.45, 1.2, 0], second: [0.45, 1.2, 0], viewer: player, floor: 0))
    }

    /// Una partita con almeno `count` fantasmi in piedi e l'arma chiesta in mano.
    private func match(_ kind: WeaponKind, wave: Int = 6, count: Int = 3) throws -> GhostMatch {
        var match = GhostMatch(level: .hard, gates: [try gate()], money: 50_000, skipping: wave - 1)
        match.harmless = true
        XCTAssertEqual(match.buy(kind), .bought)
        for _ in 0..<(60 * 60) {
            _ = step(&match)
            if match.horde.slots.compactMap({ $0 }).filter({ $0.alive && $0.phase != .emerging }).count >= count { return match }
        }
        XCTFail("pochi fantasmi")
        return match
    }

    private func step(_ match: inout GhostMatch) -> [GhostMatch.Event] {
        match.update(dt, player: player, sight: { _ in true }, reach: clear, blocked: { _ in false })
    }

    private func standing(_ match: GhostMatch) -> [(slot: Int, ghost: Ghost)] {
        match.horde.slots.enumerated().compactMap { index, ghost in
            ghost.flatMap { $0.alive && $0.phase != .emerging ? (index, $0) : nil }
        }
    }

    func testShotgunPaysOncePerGhostAndFadesWithDistance() throws {
        var match = try match(.sg12)
        let target = try XCTUnwrap(standing(match).first)
        let chest = target.ghost.pose.world([0, 0.95, 0])
        let aim = simd_normalize(chest - player)
        let before = match.money
        let health = target.ghost.health
        let kinds = match.horde.slots.map { $0?.kind }
        let hits = match.volley(origin: chest - aim * 2, rays: [(direction: SIMD3<Float>, cover: Float?)](repeating: (aim, nil), count: 8))
        XCTAssertGreaterThan(hits.count, 1)
        let paid = match.money - before
        // Dieci euro per fantasma toccato, non per pallino; il resto viene solo da chi e' caduto.
        let falls = hits.filter(\.killed).map { hit -> Int in
            let bonus = hit.head ? 40 : 0
            return switch kinds[hit.slot] {
            case .screamer: 85 + bonus
            case .crimson: 200 + bonus
            default: 60 + bonus
            }
        }
        XCTAssertGreaterThan(hits.count, Set(hits.map(\.slot)).count)
        XCTAssertEqual(paid, Set(hits.map(\.slot)).count * 10 + falls.reduce(0, +))
        XCTAssertLessThan(match.horde.slots[target.slot]?.health ?? 0, health)

        var gun = Firearm(.sg12)
        let hip = gun.pattern(aiming: false), aimed = gun.pattern(aiming: true)
        XCTAssertEqual(hip.count, 8)
        XCTAssertEqual(aimed.first, .zero)
        XCTAssertLessThanOrEqual(aimed.map(simd_length).max() ?? 9, gun.spec.aimedSpread + 0.001)
        XCTAssertGreaterThan(hip.map(simd_length).max() ?? 0, aimed.map(simd_length).max() ?? 9)
        XCTAssertGreaterThan(gun.spec.damageMultiplier(at: 2), gun.spec.damageMultiplier(at: 8) * 1.5)
    }

    /// Il raggio passa tutti quelli in fila, ma un muro lo ferma.
    func testHeavyLaserGoesThroughEveryoneButNotWalls() {
        let spec = WeaponKind.lxc.spec(with: [])
        XCTAssertGreaterThanOrEqual(spec.penetration, GhostHorde.capacity)
        XCTAssertEqual(spec.damage, 160)
        XCTAssertLessThan(spec.chargeDuration, WeaponKind.lxc.configuration.chargeDuration)
    }

    func testBeamHitsTheWholeLine() throws {
        var match = try match(.lxc)
        // Dalla porta escono in fila: si spara lungo la fila.
        let line = standing(match).map { $0.ghost.pose.world([0, 0.9, 0]) }
        let far = try XCTUnwrap(line.max { simd_distance($0, player) < simd_distance($1, player) })
        let aim = simd_normalize(far - player)
        let expected = match.horde.intersections(origin: player, direction: aim, range: 30, girth: 0.12).count
        XCTAssertGreaterThan(expected, 0)
        XCTAssertTrue(match.shoot(origin: player, direction: aim, cover: 0.1).isEmpty)
        XCTAssertEqual(match.shoot(origin: player, direction: aim, cover: nil).count, expected)
    }

    func testArcJumpsToNeighboursOnlyOnce() throws {
        var match = try match(.tz9)
        let target = try XCTUnwrap(standing(match).min { simd_distance($0.ghost.pose.position, player) < simd_distance($1.ghost.pose.position, player) })
        let chest = target.ghost.pose.world([0, 0.95, 0])
        let first = try XCTUnwrap(match.shoot(origin: player, direction: simd_normalize(chest - player), cover: nil).first)
        var walled = match
        XCTAssertTrue(walled.arc(from: first, clear: { _, _ in false }).isEmpty)
        let jumps = match.arc(from: first)
        XCTAssertLessThanOrEqual(jumps.count, 3)
        XCTAssertTrue(jumps.allSatisfy(\.chained))
        XCTAssertEqual(Set(jumps.map(\.slot) + [first.slot]).count, jumps.count + 1)
    }

    func testGrenadeExplodesOnGhostsAndWallsAndHitsTheGroup() throws {
        var match = try match(.gl40)
        let target = try XCTUnwrap(standing(match).first)
        let chest = target.ghost.pose.world([0, 0.95, 0])
        match.launch(origin: chest - [0, 0, -1.2], direction: [0, 0, -1])
        XCTAssertEqual(match.grenades.count, 1)
        var blasts: [[GhostMatch.Hit]] = []
        for _ in 0..<120 {
            for event in step(&match) { if case .blast(_, let hits) = event { blasts.append(hits) } }
        }
        XCTAssertEqual(blasts.count, 1)
        XCTAssertTrue(match.grenades.isEmpty)
        XCTAssertTrue(blasts.first?.contains { $0.slot == target.slot } == true)

        var grenade = Grenade(id: 0, origin: [0, 1.5, 0], direction: [0, 0, -1])
        var place: SIMD3<Float>?
        var frames = 0
        while place == nil && frames < 600 {
            // Una parete a tre metri.
            place = grenade.update(dt, reach: { origin, direction, length in
                direction.z < 0 ? min(length, (origin.z + 3) / -direction.z) : length
            }, touch: { _, _, _ in nil })
            frames += 1
        }
        XCTAssertEqual(try XCTUnwrap(place).z, -2.92, accuracy: 0.05)
        XCTAssertLessThan(frames, 20)
    }

    func testMinigunNeedsToSpinUp() {
        var gun = Firearm(.vx6)
        var first: Int?
        var shots = 0
        for frame in 0..<120 where gun.update(dt, held: true) == .fired {
            first = first ?? frame
            shots += 1
        }
        XCTAssertEqual(Float(first ?? 0) * dt, 0.7, accuracy: 0.05)
        XCTAssertEqual(Float(shots), 1.3 * 20, accuracy: 2)
        for _ in 0..<90 { _ = gun.update(dt, held: false) }
        XCTAssertEqual(gun.spin, 0)
    }

    func testCrimsonsArriveLateAndFew() {
        for (level, first) in [(GhostLevel.normal, 8), (.hard, 6), (.nightmare, 4)] {
            for wave in 1...20 {
                let rules = WaveRules(level: level, wave: wave)
                let reds = rules.lineup.filter { $0 == .crimson }.count
                XCTAssertEqual(reds > 0, wave >= first)
                XCTAssertEqual(reds, rules.crimsons)
                XCTAssertEqual(rules.lineup.count, rules.count)
                XCTAssertEqual(rules.tuning(.crimson).health, rules.tuning(.shroud).health * 3, accuracy: 0.01)
                XCTAssertEqual(rules.tuning(.mini).health, rules.tuning(.shroud).health)
                XCTAssertEqual(rules.tuning(.mini).slapDamage, rules.tuning(.shroud).slapDamage / 3, accuracy: 0.01)
            }
        }
    }

    /// Il rosso lancia due fantasmini a circa un metro dal giocatore, mai piu' di quattro vivi.
    func testCrimsonThrowsTwoMinisNearThePlayer() throws {
        var match = GhostMatch(level: .hard, gates: [try gate()], skipping: 5)
        match.harmless = true
        var landings: [SIMD3<Float>] = []
        var casts = 0
        var slaps = 0
        for _ in 0..<(60 * 150) {
            let before = match.horde.slots
            for event in step(&match) {
                guard case .ghost(let slot, let event) = event else { continue }
                if event == .cast { casts += 1 }
                if event == .emerged, let old = before[slot], old.kind == .mini { landings.append(match.horde.slots[slot]!.pose.position) }
                if case .slap = event, match.horde.slots[slot]?.kind == .mini { slaps += 1 }
            }
            let minis = match.horde.slots.enumerated().filter { $0.element?.alive == true && $0.element?.kind == .mini }
            XCTAssertLessThanOrEqual(minis.count, GhostHorde.minis)
            XCTAssertTrue(minis.allSatisfy { $0.offset >= GhostHorde.big })
            // Si toglie di mezzo tutto tranne il rosso, o non resterebbe che aspettare.
            for slot in match.horde.slots.indices where match.horde.slots[slot]?.kind == .shroud && match.horde.slots[slot]?.phase == .hunting {
                match.arsenal = Arsenal()
                let chest = match.horde.slots[slot]!.pose.world([0, 0.9, 0])
                _ = match.shoot(origin: chest + [0, 0, 0.6], direction: [0, 0, -1], cover: nil)
            }
        }
        XCTAssertGreaterThan(casts, 0)
        XCTAssertGreaterThanOrEqual(landings.count, casts)
        XCTAssertGreaterThan(slaps, 0)
        for place in landings {
            XCTAssertEqual(hypot(place.x - player.x, place.z - player.z), 1, accuracy: 0.45)
        }
    }

    func testCrimsonKeepsThrowingWhenItIsCloseEnoughToSlap() throws {
        var red = Ghost(gate: try gate(), tuning: WaveRules(level: .hard, wave: 6).tuning(.crimson))
        var slaps = 0
        for _ in 0..<(60 * 15) {
            for event in red.update(dt, player: player, blocked: { _ in false }) { if case .slap = event { slaps += 1 } }
        }
        XCTAssertGreaterThan(slaps, 0)
        XCTAssertLessThan(hypot(red.pose.position.x - player.x, red.pose.position.z - player.z), 1.1)
        var casts = 0
        for _ in 0..<(60 * 20) {
            casts += red.update(dt, player: player, mayCast: true, blocked: { _ in false }).filter { $0 == .cast }.count
        }
        XCTAssertGreaterThanOrEqual(casts, 2)
    }

    func testMiniIsSmallButHittable() throws {
        let tuning = WaveRules(level: .hard, wave: 6).tuning(.mini)
        var mini = Ghost(thrown: [0, 1.5, 0], landing: [0, 0, 3], gate: try gate(), tuning: tuning)
        XCTAssertNotNil(mini.landing)
        var peak: Float = 0
        for _ in 0..<120 where mini.landing != nil {
            _ = mini.update(dt, player: player) { _ in false }
            peak = max(peak, mini.pose.position.y)
        }
        XCTAssertNil(mini.landing)
        XCTAssertGreaterThan(peak, 1.5)
        XCTAssertLessThan(mini.pose.position.y, 0.1)
        XCTAssertEqual(mini.pose.position.z, 3, accuracy: 0.05)
        XCTAssertLessThan(mini.pose.world(GhostCloth.headCenter).y, 0.6)
        let head = mini.pose.world(GhostCloth.headCenter)
        XCTAssertEqual(mini.intersection(origin: player, direction: simd_normalize(head - player), range: 10)?.head, true)
        XCTAssertNil(mini.intersection(origin: player, direction: simd_normalize(mini.pose.position + [0, 1.2, 0] - player), range: 10))
        XCTAssertEqual(mini.pose.enlarged.position, mini.pose.position / 0.3)
    }
}
