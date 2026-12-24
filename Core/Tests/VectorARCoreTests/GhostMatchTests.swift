import XCTest
import simd
@testable import VectorARCore

final class GhostMatchTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let player = SIMD3<Float>(0, 1.5, 3)

    private func gates() throws -> [GhostGate] {
        [try XCTUnwrap(GhostGate(kind: .door, first: [-0.45, 1.2, 0], second: [0.45, 1.2, 0], viewer: player, floor: 0)),
         try XCTUnwrap(GhostGate(kind: .window, first: [-3, 1.4, 2.5], second: [-3, 1.4, 3.5], viewer: player, floor: 0))]
    }

    private func step(_ match: inout GhostMatch, player: SIMD3<Float>? = nil) -> [GhostMatch.Event] {
        match.update(dt, player: player ?? self.player, sight: { _ in true }, reach: { _, _, range in range },
                     blocked: { _ in false })
    }

    private func screamer() throws -> Ghost {
        var ghost = Ghost(gate: try gates()[0], tuning: WaveRules(level: .hard, wave: 4).tuning(.screamer))
        for _ in 0..<600 where ghost.phase == .emerging { _ = ghost.update(dt, player: player) { _ in false } }
        return ghost
    }

    func testWavesGrowAndScreamersArriveLater() {
        for level in GhostLevel.allCases {
            var before = WaveRules(level: level, wave: 1)
            XCTAssertFalse(before.lineup.contains(.screamer))
            for wave in 2...25 {
                let rules = WaveRules(level: level, wave: wave)
                XCTAssertGreaterThanOrEqual(rules.count, before.count)
                XCTAssertGreaterThanOrEqual(rules.crowd, before.crowd)
                XCTAssertGreaterThan(rules.tuning(.shroud).health, before.tuning(.shroud).health)
                XCTAssertLessThanOrEqual(rules.crowd, GhostHorde.crowd)
                XCTAssertEqual(rules.lineup.count, rules.count)
                before = rules
            }
            XCTAssertTrue(before.lineup.contains(.screamer))
            XCTAssertLessThan(before.lineup.filter { $0 == .screamer }.count, before.count / 2)
        }
        // All'inizio bastano due colpi di pistola.
        let pistol = WeaponKind.p9.configuration.damage
        XCTAssertLessThanOrEqual(WaveRules(level: .hard, wave: 1).tuning(.shroud).health, pistol * 2)
        XCTAssertGreaterThan(WaveRules(level: .normal, wave: 1).tuning(.shroud).health, pistol)
    }

    func testHordeUsesEveryGateAndRespectsTheCrowd() throws {
        let rules = WaveRules(level: .nightmare, wave: 6)
        var horde = GhostHorde(gates: try gates(), rules: rules)
        var used: Set<Float> = []
        var slappers: Set<Int> = []
        var screams = 0
        var closest = Float.infinity
        // I fantasmini stanno piu' vicini, ma piccoli come sono non si toccano.
        for frame in 0..<(60 * 60) {
            for (slot, event) in horde.update(dt, player: player, blocked: { _ in false }) {
                if case .slap = event { slappers.insert(slot) }
                if event == .scream { screams += 1 }
            }
            let present = horde.slots.compactMap { $0 }.filter(\.alive)
            for ghost in present { used.insert(ghost.gate.center.x) }
            XCTAssertLessThanOrEqual(present.filter { $0.kind != .mini }.count, rules.crowd)
            XCTAssertLessThanOrEqual(present.filter { $0.kind == .mini }.count, GhostHorde.minis)
            XCTAssertLessThanOrEqual(present.filter { $0.kind == .shroud && $0.attacking }.count, rules.attackers)
            XCTAssertLessThanOrEqual(present.filter { $0.kind == .screamer && $0.attacking }.count, rules.screamersAtOnce)
            guard frame > 60 * 20 else { continue }
            let grown = present.filter { $0.kind != .mini }
            for (index, ghost) in grown.enumerated() {
                for other in grown.dropFirst(index + 1) {
                    closest = min(closest, simd_distance(ghost.pose.position, other.pose.position))
                }
            }
        }
        XCTAssertEqual(used.count, 2)
        XCTAssertGreaterThanOrEqual(slappers.count, 3)
        XCTAssertGreaterThan(closest, 0.25)
    }

    /// Con la stanza piena e pochi colpi, i posti che si liberano vanno a turno a tutti gli ingressi.
    func testEveryGateGetsItsTurnWhenTheRoomIsFull() throws {
        let doors = try gates() + [try XCTUnwrap(GhostGate(kind: .door, first: [3, 1.2, 2.5], second: [3, 1.2, 3.5], viewer: player, floor: 0))]
        for wave in [1, 4] {
            var horde = GhostHorde(gates: doors, rules: WaveRules(level: .hard, wave: wave), first: wave - 1)
            var entries = [0, 0, 0]
            var seen = horde.serials
            for frame in 0..<(60 * 240) where !horde.finished {
                _ = horde.update(dt, player: player) { _ in false }
                for slot in horde.slots.indices where horde.serials[slot] != seen[slot] {
                    seen[slot] = horde.serials[slot]
                    guard let ghost = horde.slots[slot], let door = doors.firstIndex(of: ghost.gate) else { continue }
                    entries[door] += 1
                }
                // Uno ogni quattro secondi: a ogni caduta tutti gli ingressi sono gia' pronti.
                if frame % 240 == 239, let slot = horde.slots.indices.first(where: { horde.slots[$0].map { $0.alive && $0.phase != .emerging } ?? false }) {
                    _ = horde.hit(slot, damage: 1_000, head: false)
                }
            }
            XCTAssertTrue(horde.finished)
            XCTAssertLessThanOrEqual((entries.max() ?? 9) - (entries.min() ?? 0), 1, "\(entries)")
        }
    }

    func testNextWaveUsesTheGatesOpenedInThePause() throws {
        let doors = try gates()
        var match = GhostMatch(level: .hard, gates: [doors[0]])
        match.open([])
        XCTAssertEqual(match.gates, [doors[0]])
        match.open([doors[1]])
        for _ in 0..<(60 * 6) { _ = step(&match) }
        XCTAssertEqual(match.wave, 1)
        XCTAssertTrue(match.horde.slots.compactMap { $0 }.allSatisfy { $0.gate == doors[1] })
        XCTAssertGreaterThan(match.horde.living, 0)
    }

    func testClearingAHordeReusesSlotsAndEnds() throws {
        let rules = WaveRules(level: .hard, wave: 6)
        var horde = GhostHorde(gates: try gates(), rules: rules)
        var fallen = 0
        for _ in 0..<(60 * 240) where !horde.finished {
            _ = horde.update(dt, player: player) { _ in false }
            for slot in horde.slots.indices where horde.slots[slot]?.phase == .hunting {
                if horde.hit(slot, damage: 1_000, head: false) { fallen += 1 }
            }
        }
        XCTAssertTrue(horde.finished)
        XCTAssertEqual(fallen, rules.count)
        XCTAssertEqual(horde.serials.reduce(0, +), rules.count)
    }

    func testScreamerKeepsItsDistanceAndScreams() throws {
        var ghost = try screamer()
        XCTAssertEqual(ghost.phase, .hunting)
        var events: [GhostEvent] = []
        for _ in 0..<(60 * 12) { events += ghost.update(dt, player: player) { _ in false } }
        XCTAssertGreaterThanOrEqual(events.filter { $0 == .scream }.count, 2)
        XCTAssertFalse(events.contains { if case .slap = $0 { true } else { false } })
        let place = ghost.pose.position
        XCTAssertGreaterThan(hypot(place.x - player.x, place.z - player.z), 1.8)
    }

    func testScreamerWithoutSightComesCloser() throws {
        var ghost = try screamer()
        var events: [GhostEvent] = []
        for _ in 0..<300 { events += ghost.update(dt, player: player, sight: false) { _ in false } }
        XCTAssertFalse(events.contains(.windup))
        let place = ghost.pose.position
        XCTAssertLessThan(hypot(place.x - player.x, place.z - player.z), 2)
    }

    func testScreamHitsWhoStaysAndMissesWhoMovesOrHides() throws {
        func outcome(_ at: SIMD3<Float>, reach: Float) throws -> ScreamWave.Outcome {
            var scream = try XCTUnwrap(ScreamWave(id: 0, origin: [0, 1.5, 0], target: player, speed: 3.5, reach: reach))
            for _ in 0..<600 {
                let result = scream.update(dt, player: at)
                if result != .flying { return result }
            }
            return .flying
        }
        XCTAssertEqual(try outcome(player, reach: 7), .hit)
        XCTAssertEqual(try outcome(player + [0.45, 0, 0], reach: 7), .spent)
        XCTAssertEqual(try outcome(player, reach: 1.5), .spent)
        XCTAssertNil(ScreamWave(id: 0, origin: player, target: player, speed: 3, reach: 7))
    }

    /// Chi non puo' arrivare riparte da un altro ingresso invece di tenere aperta l'ondata.
    func testAnUnreachableGhostTriesAnotherGate() throws {
        let doors = try gates()
        XCTAssertGreaterThan(doors.count, 1)
        var horde = GhostHorde(gates: doors, rules: WaveRules(level: .normal, wave: 1))
        // Tutto muro tranne la soglia di partenza: da nessun ingresso si arriva.
        let wall: (SIMD2<Float>) -> Bool = { simd_distance($0, [3, 3]) < 40 && simd_distance($0, [0, 3]) > 0.6 }
        var lost = 0
        for _ in 0..<(60 * 25) {
            for (slot, event) in horde.update(dt, player: player, wall: wall, blocked: wall) where event == .lost {
                lost += 1
                XCTAssertEqual(horde.slots[slot]?.phase, .emerging)
                XCTAssertGreaterThan(horde.serials[slot], 1)
            }
        }
        XCTAssertGreaterThan(lost, 0)
        XCTAssertGreaterThan(horde.living, 0)
    }

    func testAMatchPaysHealsAndMovesOn() throws {
        var match = GhostMatch(level: .normal, gates: try gates())
        match.harmless = true
        var cleared = false
        for _ in 0..<(60 * 180) where !cleared {
            for event in step(&match) {
                if case .waveCleared(let wave, _) = event { XCTAssertEqual(wave, 1); cleared = true }
            }
            if let ghost = match.horde.slots.compactMap({ $0 }).first(where: { $0.phase == .hunting }) {
                let aim = simd_normalize(ghost.pose.world([0, 0.95, 0]) - player)
                XCTAssertTrue(match.shoot(origin: player, direction: aim, cover: 0.2).isEmpty)
                _ = match.shoot(origin: player, direction: aim, cover: nil)
            }
        }
        XCTAssertTrue(cleared)
        XCTAssertEqual(match.kills, 4)
        // Quattro uccisioni in due colpi, piu' il premio dell'ondata.
        XCTAssertGreaterThanOrEqual(match.money, 100 + 4 * 80 + 125)
        XCTAssertEqual(match.phase, .pause)
        match.skipPause()
        for _ in 0..<60 { _ = step(&match) }
        XCTAssertEqual(match.wave, 2)
    }

    /// Fermo e senza sparare si deve perdere, e prima ai livelli piu' alti.
    func testStandingStillLosesSoonerOnHarderLevels() throws {
        let times = try GhostLevel.allCases.map { level in
            var match = GhostMatch(level: level, gates: try gates())
            var time: Float = 0
            while match.phase != .lost && time < 120 { _ = step(&match); time += dt }
            return time
        }
        XCTAssertLessThan(times[0], 60)
        XCTAssertLessThan(times[1], times[0])
        XCTAssertLessThan(times[2], times[1])
    }

    func testPistolIsPreciseAimedAndNeverRunsDry() {
        var gun = Firearm()
        var widest: Float = 0
        for _ in 0..<300 {
            XCTAssertEqual(gun.deviation(aiming: true), .zero)
            widest = max(widest, simd_length(gun.deviation(aiming: false)))
        }
        XCTAssertLessThanOrEqual(widest, gun.hipCone)
        XCTAssertGreaterThan(widest, gun.hipCone * 0.8)
        var fired = 0
        for frame in 0..<(60 * 60) {
            if gun.update(dt, held: frame % 20 < 10) == .fired { fired += 1 }
            if gun.ammo == 0 { gun.reload() }
        }
        XCTAssertGreaterThan(fired, gun.spec.magazineCapacity * 4)
        XCTAssertNil(gun.reserve)
    }

    func testHoldingFiresAutomaticsAtTheirCadenceOnly() {
        var rifle = Firearm(.ar556)
        var pistol = Firearm()
        var shots = (rifle: 0, pistol: 0)
        for _ in 0..<60 {
            if rifle.update(dt, held: true) == .fired { shots.rifle += 1 }
            if pistol.update(dt, held: true) == .fired { shots.pistol += 1 }
        }
        XCTAssertEqual(shots.pistol, 1)
        XCTAssertEqual(Float(shots.rifle), rifle.spec.shotsPerSecond, accuracy: 1.5)
    }

    func testReserveRunsOutAndRefills() {
        var gun = Firearm(.m45)
        for _ in 0..<(60 * 200) {
            _ = gun.update(dt, held: false)
            _ = gun.update(dt, held: true)
            if gun.ammo == 0 { gun.reload() }
        }
        XCTAssertEqual(gun.ammo, 0)
        XCTAssertEqual(gun.reserve, 0)
        XCTAssertFalse(gun.reload())
        gun.refill()
        XCTAssertTrue(gun.full)
    }

    func testChargeWeaponNeedsToBeHeld() {
        var gun = Firearm(.lxc)
        for _ in 0..<10 { XCTAssertNil(gun.update(dt, held: true)) }
        XCTAssertGreaterThan(gun.charge, 0)
        XCTAssertNil(gun.update(dt, held: false))
        XCTAssertEqual(gun.charge, 0)
        var fired = false
        for _ in 0..<90 where !fired { fired = gun.update(dt, held: true) == .fired }
        XCTAssertTrue(fired)
    }

    func testBuyingWeaponsAndAmmunition() {
        var arsenal = Arsenal()
        var money = 700
        XCTAssertEqual(arsenal.buy(.m45, money: &money), .tooExpensive)
        XCTAssertEqual(money, 700)
        money = 10_000
        XCTAssertEqual(arsenal.buy(.m45, money: &money), .bought)
        XCTAssertEqual(money, 9_250)
        XCTAssertEqual(arsenal.current.kind, .m45)
        XCTAssertEqual(arsenal.buy(.m45, money: &money), .full)
        XCTAssertEqual(arsenal.buy(.ar556, money: &money), .bought)
        XCTAssertEqual(money, 6_550)
        // Terza arma: bisogna dire quale lasciare, e la pistola di partenza non si lascia.
        XCTAssertEqual(arsenal.buy(.ak762, money: &money), .needsRoom)
        XCTAssertEqual(arsenal.buy(.ak762, dropping: .p9, money: &money), .needsRoom)
        XCTAssertEqual(arsenal.buy(.ak762, dropping: .smg9, money: &money), .needsRoom)
        XCTAssertEqual(money, 6_550)
        XCTAssertEqual(arsenal.upgrade(.ar556, with: .quickMagazine, money: &money), .bought)
        XCTAssertEqual(money, 6_550 - 1_350)
        // Torna il 30% dell'arma e del suo pezzo, e vale gia' per pagare la nuova.
        XCTAssertEqual(arsenal.buy(.ak762, dropping: .ar556, money: &money), .bought)
        XCTAssertEqual(money, 6_550 - 1_350 + (2_700 + 1_350) * 3 / 10 - 3_300)
        XCTAssertEqual(arsenal.weapons.map(\.kind), [.p9, .m45, .ak762])
        money = GhostShop.price(.lx1) - GhostShop.refund(.m45, upgrades: []) - 1
        XCTAssertEqual(arsenal.buy(.lx1, dropping: .m45, money: &money), .tooExpensive)
        money += 1
        XCTAssertEqual(arsenal.buy(.lx1, dropping: .m45, money: &money), .bought)
        XCTAssertEqual(money, 0)
        XCTAssertEqual(arsenal.weapons.map(\.kind), [.p9, .lx1, .ak762])
        money = 10_000
        for _ in 0..<60 { _ = arsenal.update(dt, held: false) }
        XCTAssertEqual(arsenal.switching, 0)
        XCTAssertEqual(arsenal.update(dt, held: true), .fired)
        XCTAssertEqual(arsenal.buy(.lx1, money: &money), .refilled)
        XCTAssertTrue(GhostShop.stock.allSatisfy { GhostShop.price($0) > GhostShop.refillPrice($0) })
        XCTAssertEqual(GhostShop.stock.map { GhostShop.price($0) }, GhostShop.stock.map { GhostShop.price($0) }.sorted())
        XCTAssertEqual(Set(GhostShop.stock + [.p9]), Set(WeaponKind.allCases))
    }

    func testReloadIsThirtyPercentFasterThanTheCatalogue() {
        for kind in WeaponKind.allCases {
            let gun = Firearm(kind)
            XCTAssertEqual(gun.spec.reloadDuration, kind.configuration.reloadDuration * 0.7, accuracy: 1e-5)
            XCTAssertEqual(gun.spec.tacticalReload, kind.configuration.tacticalReload * 0.7, accuracy: 1e-5)
        }
    }

    func testEveryUpgradeChangesSomethingAndStaysOnItsWeapon() {
        for kind in WeaponKind.allCases {
            for upgrade in WeaponUpgrade.available(kind) {
                var gun = Firearm(kind)
                let before = gun
                XCTAssertTrue(gun.install(upgrade))
                XCTAssertFalse(gun.install(upgrade))
                XCTAssertTrue(gun.spec != before.spec || gun.headBonus > before.headBonus, "\(kind) \(upgrade)")
                XCTAssertGreaterThanOrEqual(gun.spec.magazineCapacity, before.spec.magazineCapacity)
                XCTAssertLessThanOrEqual(gun.spec.reloadDuration, before.spec.reloadDuration)
            }
            XCTAssertEqual(WeaponTrait.sheet(kind).count, 6)
            XCTAssertTrue(WeaponTrait.sheet(kind, upgrades: Set(WeaponUpgrade.allCases)).allSatisfy { (0...1).contains($0.level) })
        }
        XCTAssertFalse(WeaponUpgrade.stock.fits(.lx1))
        var arsenal = Arsenal()
        var money = 100
        XCTAssertEqual(arsenal.upgrade(.p9, with: .rounds, money: &money), .tooExpensive)
        money = 20_000
        // Un AK con tutti i pezzi costa quanto due volte e mezzo prima.
        XCTAssertEqual(WeaponUpgrade.available(.ak762).reduce(3_300) { $0 + GhostShop.price($1, on: .ak762) }, 12_700)
        XCTAssertEqual(arsenal.upgrade(.ar556, with: .rounds, money: &money), .full)
        XCTAssertEqual(money, 20_000)
        XCTAssertEqual(arsenal.upgrade(.p9, with: .extendedMagazine, money: &money), .bought)
        XCTAssertEqual(money, 20_000 - GhostShop.price(.extendedMagazine, on: .p9))
        XCTAssertEqual(arsenal.current.ammo, 24)
        XCTAssertNil(arsenal.current.reserve)
        XCTAssertEqual(arsenal.buy(.ar556, money: &money), .bought)
        XCTAssertTrue(arsenal.current.upgrades.isEmpty)
        XCTAssertTrue(arsenal.equip(.p9))
        XCTAssertFalse(arsenal.equip(.p9))
        XCTAssertFalse(arsenal.equip(.lxc))
        XCTAssertEqual(arsenal.current.upgrades, [.extendedMagazine])
    }

    /// Niente salti: ne' la mano ne' il caricatore devono teletrasportarsi mentre si vedono.
    func testReloadMotionIsContinuous() {
        for kind in WeaponKind.allCases {
            let idle = ReloadMotion(kind, progress: nil)
            XCTAssertEqual(idle.magazine, .zero)
            XCTAssertEqual(idle.hand != nil, kind.twoHanded)
            XCTAssertEqual(ReloadMotion(kind, progress: 0).hand?.reach, idle.hand?.reach)
            XCTAssertEqual(simd_length(ReloadMotion(kind, progress: 1).magazine ?? [9, 9, 9]), 0, accuracy: 1e-5)
            var previous = ReloadMotion(kind, progress: 0)
            for step in 1...1000 {
                let next = ReloadMotion(kind, progress: Float(step) / 1000)
                if let a = previous.magazine, let b = next.magazine { XCTAssertLessThan(simd_distance(a, b), 0.01) }
                if let a = previous.hand, let b = next.hand {
                    XCTAssertLessThan(simd_distance(a.offset, b.offset), 0.01, "\(kind) \(step)")
                    XCTAssertLessThan(abs(a.reach - b.reach), 0.03)
                }
                // Finche' la mano tiene il caricatore, si muovono insieme.
                if let hand = next.hand, let magazine = next.magazine, hand.from == .clasp, hand.to == .clasp, hand.reach == 1 {
                    XCTAssertEqual(hand.offset, magazine)
                }
                previous = next
            }
        }
    }
}
