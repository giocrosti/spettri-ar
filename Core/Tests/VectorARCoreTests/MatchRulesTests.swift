import Foundation
import XCTest
@testable import VectorARCore

final class MatchRulesTests: XCTestCase {
    func testAmmoCountsWholeShotsAndReloadProgressPauses() {
        let capacities: [WeaponKind: Int] = [.lx1: 20, .smg9: 30, .lxc: 6, .ak762: 30, .ar556: 30, .pdw57: 50, .p9: 17, .m45: 8]
        for (weapon, capacity) in capacities {
            var rules = MatchRules(configuration: MatchConfiguration(weapon: weapon))
            XCTAssertEqual(rules.magazineCapacity, capacity)
            XCTAssertEqual(rules.reloadProgress, 1)
            for remaining in (1...capacity).reversed() {
                rules.update(deltaTime: 5)
                if weapon == .lxc {
                    rules.beginCharge()
                    rules.update(deltaTime: weapon.configuration.chargeDuration)
                }
                XCTAssertEqual(rules.ammoRemaining, remaining)
                XCTAssertFalse(rules.needsReload)
                XCTAssertTrue(rules.fire())
                rules.resolveShot(.miss)
            }
            XCTAssertTrue(rules.needsReload)
            XCTAssertEqual(rules.ammoRemaining, 0)
            XCTAssertEqual(rules.reloadProgress, 0)
            let half = weapon.configuration.reloadDuration / 2
            rules.update(deltaTime: half)
            rules.update(deltaTime: 5, active: false)
            XCTAssertEqual(rules.reloadProgress, 0.5, accuracy: 1e-6)
            rules.update(deltaTime: half)
            XCTAssertEqual(rules.ammoRemaining, capacity)
            XCTAssertEqual(rules.reloadProgress, 1)
            XCTAssertFalse(rules.needsReload)
        }
    }

    func testImpactSurvivesSourceDestructionButUsesCurrentShield() throws {
        var rules = MatchRules(configuration: MatchConfiguration(mode: .survival))
        let source = try XCTUnwrap(rules.spawnDrone())
        try eliminate(source, in: &rules)
        rules.applyBonus(.disable)
        XCTAssertTrue(rules.attacksDisabled)
        XCTAssertTrue(rules.applyProjectileDamage(source.attackDamage))
        XCTAssertEqual(rules.playerHealth, 100 - source.attackDamage)
        rules.applyBonus(.shield)
        XCTAssertTrue(rules.applyProjectileDamage(110))
        XCTAssertEqual(rules.playerShield, 0)
        XCTAssertEqual(rules.playerHealth, 90 - source.attackDamage)
        XCTAssertTrue(rules.applyProjectileDamage(100))
        XCTAssertEqual(rules.endReason, .defeated)
        XCTAssertFalse(rules.applyProjectileDamage(1))
    }

    func testInvalidAndTrainingImpactsDoNoDamage() {
        var training = MatchRules()
        XCTAssertFalse(training.applyProjectileDamage(100))
        XCTAssertEqual(training.playerHealth, 100)
        var rules = MatchRules(configuration: MatchConfiguration(mode: .timeAttack))
        for damage: Float in [0, -1, .nan, .infinity] {
            XCTAssertFalse(rules.applyProjectileDamage(damage))
        }
        XCTAssertEqual(rules.playerHealth, 100)
    }

    func testTimeAttackDurationAndPausedClock() {
        for duration in [60, 120, 180] {
            var match = MatchRules(configuration: MatchConfiguration(mode: .timeAttack, timeLimit: duration))
            match.update(deltaTime: 50, active: false)
            match.update(deltaTime: .nan)
            match.update(deltaTime: -5)
            XCTAssertEqual(match.remainingTime, Float(duration))
            match.update(deltaTime: Float(duration) + 10)
            XCTAssertEqual(match.stats.elapsed, Float(duration))
            XCTAssertEqual(match.remainingTime, 0)
            XCTAssertEqual(match.endReason, .timeExpired)
            XCTAssertNil(match.spawnDrone())
            XCTAssertFalse(match.fire())
        }
    }

    func testTrainingCanBeStaticUnlimitedAndNonHostile() throws {
        var training = MatchRules(configuration: MatchConfiguration(trainingTarget: .staticTarget))
        let drone = try XCTUnwrap(training.spawnDrone())
        XCTAssertEqual(training.speedMultiplier, 0)
        XCTAssertNil(training.remainingTime)
        XCTAssertFalse(training.receiveAttack(from: drone.id))
        XCTAssertEqual(training.playerHealth, 100)
        training.update(deltaTime: 900)
        XCTAssertFalse(training.isFinished)

        var timed = MatchRules(configuration: MatchConfiguration(trainingTarget: .moving, unlimitedTraining: false, timeLimit: 120))
        XCTAssertEqual(timed.speedMultiplier, 1)
        timed.update(deltaTime: 120)
        XCTAssertEqual(timed.endReason, .timeExpired)
    }

    func testDifficultyAndDistinctDroneProfiles() throws {
        var easy = MatchRules(configuration: MatchConfiguration(difficulty: .easy))
        var expert = MatchRules(configuration: MatchConfiguration(difficulty: .expert))
        let easyDrone = try XCTUnwrap(easy.spawnDrone())
        let expertDrone = try XCTUnwrap(expert.spawnDrone())
        XCTAssertGreaterThan(expertDrone.health, easyDrone.health)
        XCTAssertGreaterThan(expertDrone.speed, easyDrone.speed)
        XCTAssertGreaterThan(expertDrone.attackDamage, easyDrone.attackDamage)
        XCTAssertGreaterThan(DroneKind.titan.configuration.radius, DroneKind.scout.configuration.radius)
        XCTAssertGreaterThan(DroneKind.titan.configuration.shield, DroneKind.sentinel.configuration.shield)
        XCTAssertGreaterThan(DroneKind.phantom.configuration.speed, DroneKind.sentinel.configuration.speed)
        XCTAssertLessThan(DroneKind.titan.configuration.speed, DroneKind.scout.configuration.speed)
    }

    func testShotScoringComboAccuracyAndSingleResolution() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .timeAttack))
        let target = try XCTUnwrap(match.spawnDrone())
        XCTAssertTrue(match.fire())
        XCTAssertFalse(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: target.id, distance: 2), .hit)
        XCTAssertNil(match.resolveShot(.hit, targetID: target.id, distance: 2))
        XCTAssertEqual(match.stats.score, 10)
        match.update(deltaTime: 0.5)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: target.id, distance: 2), .hit)
        match.update(deltaTime: 0.5)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: target.id, distance: 2), .destroyed)
        XCTAssertEqual(match.stats.score, 145)
        XCTAssertEqual(match.stats.kills, 1)
        XCTAssertEqual(match.stats.precision, 1)
        XCTAssertEqual(match.stats.bestStreak, 3)

        match.update(deltaTime: 0.5)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.blocked, targetID: target.id, distance: 2), .blocked)
        XCTAssertEqual(match.stats.combo, 0)
        XCTAssertEqual(match.stats.bestStreak, 3)
        XCTAssertEqual(match.stats.precision, 3.0 / 4.0, accuracy: 0.0001)
    }

    func testRepositionPreservesDroneAndWaveQuota() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        let target = try XCTUnwrap(match.spawnDrone())
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: target.id, distance: 1), .hit)
        let damaged = try XCTUnwrap(match.drone(id: target.id))
        match.discardDrone(id: target.id)
        XCTAssertEqual(match.nextDroneKind, target.kind)
        XCTAssertEqual(match.spawnDrone(), damaged)
        XCTAssertEqual(match.stats.kills, 0)
        XCTAssertEqual(match.wave, 1)

        XCTAssertNotNil(match.spawnDrone())
        XCTAssertNil(match.nextDroneKind)
        XCTAssertNil(match.spawnDrone())
    }

    func testPickupsHealResupplyAndShield() {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        match.applyProjectileDamage(35)
        match.collect(.health)
        XCTAssertEqual(match.playerHealth, 90)
        match.fire()
        match.resolveShot(.miss)
        match.collect(.ammo)
        XCTAssertEqual(match.ammoRemaining, match.magazineCapacity)
        match.collect(.bonus)
        XCTAssertEqual(match.playerShield, 100)
    }

    func testProgressiveSurvivalWavesAndPeriodicBoss() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival, weapon: .lxc))
        var kinds: Set<DroneKind> = []
        var counts: [Int] = []
        var bossFound = false
        for wave in 1...5 {
            var count = 0
            while match.wave == wave && count < 24 {
                let drone = try XCTUnwrap(match.spawnDrone())
                kinds.insert(drone.kind)
                if drone.isBoss {
                    XCTAssertEqual(wave, 5)
                    XCTAssertEqual(drone.kind, .titan)
                    XCTAssertGreaterThan(drone.maxHealth, drone.kind.configuration.health)
                    XCTAssertGreaterThan(drone.maxShield, drone.kind.configuration.shield)
                    bossFound = true
                }
                try eliminate(drone, in: &match)
                count += 1
            }
            XCTAssertEqual(match.wave, wave + 1)
            XCTAssertNil(match.nextDroneKind)
            XCTAssertEqual(match.intermission, 4.5)
            match.update(deltaTime: 4)
            XCTAssertNil(match.nextDroneKind)
            match.update(deltaTime: 0.5)
            XCTAssertNotNil(match.nextDroneKind)
            counts.append(count)
        }
        XCTAssertEqual(counts, [3, 4, 5, 6, 7])
        XCTAssertEqual(kinds, Set(DroneKind.allCases))
        XCTAssertTrue(bossFound)
        XCTAssertEqual(match.stats.kills, counts.reduce(0, +))
    }

    func testWeaponEnergyCooldownAndReloadStopWhilePaused() {
        var match = MatchRules()
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.ammoRemaining, 19)
        XCTAssertEqual(match.cooldownRemaining, 0.25)
        XCTAssertEqual(match.resolveShot(.miss), .miss)
        match.update(deltaTime: 2, active: false)
        XCTAssertEqual(match.cooldownRemaining, 0.25)
        XCTAssertFalse(match.fire())
        match.update(deltaTime: 0.25)
        XCTAssertTrue(match.canFire)
        match.reload()
        let duration = match.reloadRemaining
        XCTAssertGreaterThan(duration, 0)
        XCTAssertFalse(match.canFire)
        match.update(deltaTime: duration, active: false)
        XCTAssertEqual(match.ammoRemaining, 19)
        match.update(deltaTime: duration)
        XCTAssertEqual(match.weaponEnergy, 100)
        XCTAssertTrue(match.canFire)
    }

    func testAutomaticCadenceCarriesFractionalSteps() {
        var match = MatchRules(configuration: MatchConfiguration(weapon: .smg9))
        var shots: [Int] = []
        for tick in 0..<120 {
            if match.fire() {
                shots.append(tick)
                match.resolveShot(.miss)
            }
            match.update(deltaTime: 1.0 / 60)
        }
        XCTAssertEqual(shots.count, 27)
        for (a, b) in zip(shots, shots.dropFirst()) { XCTAssertTrue((4...5).contains(b - a)) }
    }

    func testLaserHeatAndRecovery() {
        var match = MatchRules(configuration: .init(weapon: .lx1))
        for _ in 0..<20 {
            if match.fire() { match.resolveShot(.miss) }
            if match.isOverheated { break }
            match.update(deltaTime: 0.25)
        }
        XCTAssertTrue(match.isOverheated)
        match.update(deltaTime: 3)
        XCTAssertTrue(match.canFire)
    }

    func testLXChargeAndAutomaticReload() {
        var match = MatchRules(configuration: MatchConfiguration(weapon: .lxc))
        XCTAssertFalse(match.canFire)
        XCTAssertTrue(match.canBeginCharge)
        match.beginCharge()
        match.update(deltaTime: 0.30)
        XCTAssertEqual(match.charge, 50, accuracy: 0.0001)
        match.update(deltaTime: 2, active: false)
        XCTAssertEqual(match.charge, 50, accuracy: 0.0001)
        match.cancelCharge()
        XCTAssertFalse(match.isCharging)
        XCTAssertEqual(match.charge, 0)
        for _ in 0..<6 {
            match.beginCharge()
            match.update(deltaTime: 0.7)
            XCTAssertTrue(match.fire())
            XCTAssertEqual(match.charge, 0)
            XCTAssertEqual(match.resolveShot(.miss), .miss)
            match.update(deltaTime: 1)
        }
        XCTAssertEqual(match.ammoRemaining, 0)
        XCTAssertGreaterThan(match.reloadRemaining, 0)
        match.update(deltaTime: 1)
        XCTAssertEqual(match.weaponEnergy, 100)
    }

    func testRifleRangeAndShieldAbsorption() throws {
        var match = MatchRules(configuration: MatchConfiguration(weapon: .ak762))
        let scout = try XCTUnwrap(match.spawnDrone())
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: scout.id, distance: 41), .miss)
        XCTAssertEqual(match.drone(id: scout.id)?.health, scout.health)
        try eliminate(scout, in: &match)
        let sentinel = try XCTUnwrap(match.spawnDrone())
        match.update(deltaTime: 5)
        XCTAssertTrue(match.fire())
        let ray = ShotImpact(targetID: sentinel.id, damage: 14, distance: 1)
        XCTAssertEqual(match.resolveShot(.hit, impacts: [ray, ray]), .hit)
        XCTAssertEqual(match.drone(id: sentinel.id)?.shield, 2)
        XCTAssertEqual(match.drone(id: sentinel.id)?.health, 90)
    }

    func testWeaponProfilesAndCustomTuning() throws {
        for kind in WeaponKind.allCases {
            let profile = kind.configuration
            XCTAssertEqual(profile.damage, GameplayTuning().weapon(kind).damage)
            XCTAssertEqual(profile.shotsPerSecond, GameplayTuning().weapon(kind).shotsPerSecond)
            XCTAssertEqual(profile.magazineCapacity, GameplayTuning().weapon(kind).magazineCapacity)
            if kind != .lx1 { XCTAssertEqual(profile.heatPerShot, 0) }
        }
        XCTAssertEqual(WeaponKind.lxc.configuration.penetration, 2)
        XCTAssertEqual(WeaponKind.ak762.configuration.damageMultiplier(at: 4), 1)
        XCTAssertLessThan(WeaponKind.ak762.configuration.damageMultiplier(at: 30), 1)
        XCTAssertEqual(WeaponKind.ak762.configuration.damageMultiplier(at: 41), 0)
        var tuning = GameplayTuning()
        tuning.setWeapon(WeaponTuning(damage: 40, shotsPerSecond: 10, magazineCapacity: 3), for: .lx1)
        tuning.maxActiveDrones = 1
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival), tuning: tuning)
        let scout = try XCTUnwrap(match.spawnDrone())
        XCTAssertEqual(match.maxActiveDrones, 1)
        XCTAssertEqual(match.magazineCapacity, 3)
        XCTAssertEqual(match.weaponDamage, 40)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.ammoRemaining, 2)
        XCTAssertEqual(match.cooldownRemaining, 0.1, accuracy: 0.0001)
        XCTAssertEqual(match.resolveShot(.hit, targetID: scout.id, distance: 5), .hit)
        XCTAssertEqual(match.drone(id: scout.id)?.health, 20)
    }

    func testMultiTargetImpactsCountOneShotAndOneHit() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival, weapon: .ak762))
        let first = try XCTUnwrap(match.spawnDrone())
        let second = try XCTUnwrap(match.spawnDrone())
        let firstRay = ShotImpact(targetID: first.id, damage: 14, distance: 2)
        let secondRay = ShotImpact(targetID: second.id, damage: 14, distance: 3)
        XCTAssertTrue(match.fire())
        let impacts = Array(repeating: firstRay, count: 5) + [secondRay, secondRay]
        XCTAssertEqual(match.resolveShot(.hit, impacts: impacts), .destroyed)
        XCTAssertNil(match.drone(id: first.id))
        XCTAssertEqual(match.drone(id: second.id)?.health, 32)
        XCTAssertEqual(match.stats.shots, 1)
        XCTAssertEqual(match.stats.hits, 1)
        XCTAssertEqual(match.stats.combo, 1)
        XCTAssertEqual(match.stats.kills, 1)
        XCTAssertEqual(match.stats.score, 110)
        XCTAssertNil(match.resolveShot(.hit, impacts: impacts))
    }

    func testChargedLaserDamagesMultipleTargetsAndIgnoresInvalidImpacts() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival, weapon: .lxc))
        let first = try XCTUnwrap(match.spawnDrone())
        let second = try XCTUnwrap(match.spawnDrone())
        match.beginCharge()
        for _ in 0..<42 { match.update(deltaTime: 1.0 / 60) }
        XCTAssertEqual(match.charge, 100)
        XCTAssertTrue(match.fire())
        let impacts = [ShotImpact(targetID: first.id, damage: 90, distance: 2),
                       ShotImpact(targetID: second.id, damage: 70, distance: 3),
                       ShotImpact(targetID: second.id, damage: .nan, distance: 2),
                       ShotImpact(targetID: first.id, damage: 100, distance: 31)]
        XCTAssertEqual(match.resolveShot(.hit, impacts: impacts), .destroyed)
        XCTAssertTrue(match.drones.isEmpty)
        XCTAssertEqual(match.stats.shots, 1)
        XCTAssertEqual(match.stats.hits, 1)
        XCTAssertEqual(match.stats.kills, 2)
        XCTAssertEqual(match.stats.score, 210)
        XCTAssertEqual(match.stats.precision, 1)
    }

    func testBonusesShieldRechargeSlowDisableAndScoreMultiplier() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival))
        let drone = try XCTUnwrap(match.spawnDrone())
        match.applyBonus(.shield)
        XCTAssertTrue(match.receiveAttack(from: drone.id))
        XCTAssertEqual(match.playerHealth, 100)
        XCTAssertEqual(match.playerShield, 100 - drone.attackDamage)
        match.applyBonus(.slow)
        XCTAssertEqual(match.speedMultiplier, 0.5)
        match.applyBonus(.disable)
        XCTAssertEqual(match.speedMultiplier, 0)
        XCTAssertFalse(match.receiveAttack(from: drone.id))
        match.update(deltaTime: 4, active: false)
        XCTAssertTrue(match.attacksDisabled)
        match.update(deltaTime: 4)
        XCTAssertFalse(match.attacksDisabled)
        XCTAssertEqual(match.speedMultiplier, 0.5)
        match.update(deltaTime: 4)
        XCTAssertEqual(match.speedMultiplier, 1)
        XCTAssertEqual(match.playerShield, 0)
        XCTAssertTrue(match.receiveAttack(from: drone.id))
        XCTAssertLessThan(match.playerHealth, 100)
        match.applyBonus(.scoreMultiplier)
        XCTAssertTrue(match.fire())
        XCTAssertEqual(match.resolveShot(.hit, targetID: drone.id, distance: 1), .hit)
        XCTAssertEqual(match.stats.score, 20)
        XCTAssertLessThan(match.weaponEnergy, 100)
        match.applyBonus(.energyRecharge)
        XCTAssertEqual(match.weaponEnergy, 100)
        XCTAssertEqual(match.heat, 0)
    }

    func testEarnedBonusesAndCodableResult() throws {
        var match = MatchRules(configuration: MatchConfiguration(weapon: .lxc))
        for _ in 0..<3 {
            let drone = try XCTUnwrap(match.spawnDrone())
            try eliminate(drone, in: &match)
        }
        XCTAssertEqual(match.availableBonus, .shield)
        XCTAssertTrue(match.activateBonus())
        XCTAssertNil(match.availableBonus)
        XCTAssertFalse(match.activateBonus())
        match.finish()
        let result = match.result
        let data = try JSONEncoder().encode(result)
        XCTAssertEqual(try JSONDecoder().decode(MatchResult.self, from: data), result)
    }

    func testDefeatAndCanceledShotDoNotChangeCompletedStatistics() throws {
        var match = MatchRules(configuration: MatchConfiguration(mode: .survival, difficulty: .expert))
        let drone = try XCTUnwrap(match.spawnDrone())
        XCTAssertTrue(match.fire())
        match.cancelShot()
        XCTAssertEqual(match.stats.shots, 0)
        XCTAssertNil(match.resolveShot(.hit, targetID: drone.id, distance: 1))
        for _ in 0..<20 { match.receiveAttack(from: drone.id) }
        XCTAssertEqual(match.playerHealth, 0)
        XCTAssertEqual(match.endReason, .defeated)
        XCTAssertFalse(match.receiveAttack(from: drone.id))
        XCTAssertFalse(match.fire())
    }

    private func eliminate(_ drone: MatchDrone, in match: inout MatchRules) throws {
        for _ in 0..<30 {
            match.update(deltaTime: 5)
            if match.configuration.weapon == .lxc {
                match.beginCharge()
                match.update(deltaTime: 0.7)
            }
            XCTAssertTrue(match.fire())
            let resolution = match.resolveShot(.hit, targetID: drone.id, distance: 1)
            if resolution == .destroyed { return }
            XCTAssertEqual(resolution, .hit)
        }
        XCTFail("Il bersaglio non è stato eliminato")
    }
}
