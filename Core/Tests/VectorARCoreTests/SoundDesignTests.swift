import XCTest
import VectorARCore

final class SoundDesignTests: XCTestCase {
    func testEveryCueProducesBoundedOriginalWaveform() {
        for cue in SoundCue.allCases {
            let samples = SoundDesign.samples(for: cue, sampleRate: 8_000)
            XCTAssertGreaterThan(samples.count, 400)
            XCTAssertTrue(samples.allSatisfy { $0.isFinite && abs($0) <= 1 })
            XCTAssertTrue(samples.contains { abs($0) > 0.01 })
            XCTAssertEqual(samples.first, 0)
        }
    }

    /// Senza registrazioni le varianti si sintetizzano: devono essere davvero diverse.
    func testVoicesHaveDistinctVariants() {
        for cue in SoundCue.allCases where cue.rawValue.hasPrefix("ghost") || cue.rawValue.hasPrefix("crimson") || cue == .miniGiggle {
            guard cue.variants > 1 else { continue }
            let takes = (0..<cue.variants).map { SoundDesign.samples(for: cue, sampleRate: 8_000, variant: $0) }
            XCTAssertEqual(Set(takes).count, cue.variants, cue.rawValue)
            XCTAssertTrue(takes.allSatisfy { $0.first == 0 && $0.allSatisfy { $0.isFinite && abs($0) <= 1 } })
        }
        let voices: [SoundCue] = [.ghostMoan, .ghostAttack, .ghostDeath, .ghostInhale, .ghostScream, .crimsonMoan, .crimsonCast,
                                  .miniGiggle, .miniLand, .lampFlicker, .lampSwitch, .torchClick, .impactWall, .impactWood,
                                  .impactGlass, .ghostTension, .ghostFight]
        XCTAssertEqual(voices.reduce(0) { $0 + $1.variants }, 35)
        XCTAssertEqual(Set(HitSurface.allCases.map { SoundCue.impact($0) }).count, 3)
    }

    func testDeterministicDistinctWeaponCuesAndInvalidInput() {
        let pulse = SoundDesign.samples(for: .pulse, sampleRate: 8_000)
        XCTAssertEqual(pulse, SoundDesign.samples(for: .pulse, sampleRate: 8_000))
        XCTAssertNotEqual(pulse, SoundDesign.samples(for: .flux, sampleRate: 8_000))
        XCTAssertEqual(SoundCue.weapon(.lxc), .lxc)
        XCTAssertTrue(SoundDesign.samples(for: .hit, sampleRate: 0).isEmpty)
    }

    func testPhaseFourWeaponChannelHasDistinctFallbacks() {
        let cues = WeaponKind.allCases.map { SoundCue.weapon($0) }
        XCTAssertEqual(Set(cues).count, WeaponKind.allCases.count)
        XCTAssertTrue(cues.allSatisfy(\.usesWeaponChannel))
        let signatures = cues.map { SoundDesign.samples(for: $0, sampleRate: 8_000) }
        XCTAssertEqual(Set(signatures).count, WeaponKind.allCases.count)
        XCTAssertTrue(SoundCue.emptyClick.usesWeaponChannel)
        XCTAssertTrue(SoundCue.slide.usesWeaponChannel)
        XCTAssertTrue(SoundCue.casing.usesWeaponChannel)
        XCTAssertFalse(SoundCue.confirmed.usesWeaponChannel)
        XCTAssertFalse(SoundCue.shieldImpact.usesWeaponChannel)
    }

    func testDroneLoopsAndMusicStemsShareStableDurations() {
        let rate = 8_000
        let drones = DroneKind.allCases.map { SoundCue.drone($0) }
        XCTAssertEqual(Set(drones.map(\.rawValue)).count, 4)
        for cue in drones {
            XCTAssertTrue(cue.isLoop)
            XCTAssertEqual(SoundDesign.samples(for: cue, sampleRate: rate).count, rate * 2)
        }
        let base = SoundDesign.samples(for: .ambient, sampleRate: rate)
        let tension = SoundDesign.samples(for: .musicTension, sampleRate: rate)
        XCTAssertEqual(base.count, rate * 8)
        XCTAssertEqual(tension.count, base.count)
        XCTAssertNotEqual(base, tension)
        XCTAssertFalse(SoundCue.pulse.isLoop)
    }
}
