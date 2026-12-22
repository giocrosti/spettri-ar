import CoreHaptics
import UIKit
import VectorARCore

@MainActor
final class GameHaptics {
    private var engine: CHHapticEngine?
    private var patterns: [SoundCue: CHHapticPattern] = [:]
    private var automaticPlayer: (any CHHapticAdvancedPatternPlayer)?
    /// Un lettore per effetto, riusato: crearne uno a ogni sparo costava quanto un fotogramma.
    private var players: [SoundCue: any CHHapticAdvancedPatternPlayer] = [:]
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)

    func play(_ cue: SoundCue) {
        guard GamePreferences.shared.hapticsEnabled else { stopAutomatic(); return }
        guard !cue.isLoop, ![.whistle, .shield, .heartbeat, .casing].contains(cue) else { return }
        let isContinuous = [.smg9, .pdw57, .ar556, .ak762, .charging].contains(cue)
        if isContinuous || cue == .lxc { stopAutomatic() }
        do {
            guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
                fallback(cue)
                return
            }
            if engine == nil {
                let newEngine = try CHHapticEngine()
                newEngine.playsHapticsOnly = true
                try newEngine.start()
                players = [:]
                engine = newEngine
            }
            guard let engine else { return }
            let pattern: CHHapticPattern
            if let cached = patterns[cue] {
                pattern = cached
            } else {
                pattern = try CHHapticPattern(events: events(for: cue), parameters: [])
                patterns[cue] = pattern
            }
            let player = try players[cue] ?? engine.makeAdvancedPlayer(with: pattern)
            players[cue] = player
            try player.start(atTime: CHHapticTimeImmediate)
            if isContinuous { automaticPlayer = player }
        } catch {
            // An interruption may have stopped the engine. Recreate it on the next cue.
            engine = nil
            players = [:]
            automaticPlayer = nil
            fallback(cue)
        }
    }

    func stop() {
        stopAutomatic()
        engine?.stop(completionHandler: nil)
        engine = nil
        players = [:]
    }

    func stopAutomatic() {
        try? automaticPlayer?.stop(atTime: CHHapticTimeImmediate)
        automaticPlayer = nil
    }

    private func events(for cue: SoundCue) -> [CHHapticEvent] {
        switch cue {
        case .pulse:
            [transient(0.72, 0.92, at: 0)]
        case .flux:
            [transient(0.44, 1, at: 0)]
        case .nova:
            [transient(0.95, 0.45, at: 0), continuous(0.72, 0.16, at: 0.012, duration: 0.12)]
        case .arc:
            [transient(0.78, 0.85, at: 0), transient(0.52, 0.75, at: 0.025), transient(0.35, 0.5, at: 0.05)]
        case .p9:
            [transient(0.63, 0.82, at: 0)]
        case .m45:
            [transient(0.93, 0.39, at: 0), continuous(0.54, 0.30, at: 0.008, duration: 0.055)]
        case .smg9:
            automaticEvents(.smg9, intensity: 0.53, sharpness: 0.66)
        case .pdw57:
            automaticEvents(.pdw57, intensity: 0.43, sharpness: 0.91)
        case .ar556:
            automaticEvents(.ar556, intensity: 0.76, sharpness: 0.76)
        case .ak762:
            automaticEvents(.ak762, intensity: 0.95, sharpness: 0.42)
        case .lx1:
            [continuous(0.32, 0.97, at: 0, duration: 0.065)]
        case .lxc:
            [transient(0.66, 0.88, at: 0), continuous(0.58, 0.94, at: 0.008, duration: 0.16)]
        case .charging:
            [continuous(0.23, 0.79, at: 0, duration: 0.60)]
        case .emptyClick:
            [transient(0.24, 0.92, at: 0)]
        case .slide:
            [transient(0.29, 0.68, at: 0), transient(0.43, 0.8, at: 0.10)]
        case .casing:
            []
        case .hit:
            [transient(0.36, 0.74, at: 0)]
        case .destroyed:
            [transient(0.95, 0.45, at: 0),
             transient(0.7, 0.38, at: 0.14)]
        case .enemy:
            [transient(1, 0.14, at: 0), transient(0.9, 0.23, at: 0.085)]
        case .blocked:
            [transient(0.30, 0.36, at: 0)]
        case .bonus:
            [transient(0.38, 0.6, at: 0), transient(0.53, 0.84, at: 0.08)]
        case .reload:
            [transient(0.34, 0.72, at: 0), transient(0.56, 0.4, at: 0.16)]
        default:
            []
        }
    }

    private func automaticEvents(_ weapon: WeaponKind, intensity: Float, sharpness: Float) -> [CHHapticEvent] {
        let interval = 1 / Double(weapon.configuration.shotsPerSecond)
        return [transient(intensity, sharpness, at: 0),
                continuous(intensity * 0.52, sharpness, at: 0.005, duration: interval - 0.005)]
    }

    private func transient(_ intensity: Float, _ sharpness: Float, at time: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: parameters(intensity, sharpness), relativeTime: time)
    }

    private func continuous(_ intensity: Float, _ sharpness: Float, at time: TimeInterval,
                            duration: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: parameters(intensity, sharpness),
                      relativeTime: time, duration: duration)
    }

    private func parameters(_ intensity: Float, _ sharpness: Float) -> [CHHapticEventParameter] {
        [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
         CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)]
    }

    private func fallback(_ cue: SoundCue) {
        switch cue {
        case .enemy, .destroyed, .nova, .m45, .ak762: heavy.impactOccurred()
        case .hit: light.impactOccurred()
        case .arc, .pulse, .p9, .ar556, .smg9: medium.impactOccurred()
        default: light.impactOccurred()
        }
    }
}
