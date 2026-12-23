import CoreHaptics
import UIKit
import VectorARCore

/// Decide cosa vibra; il lavoro sta in HapticWorker.
@MainActor
final class GameHaptics {
    private let worker = HapticWorker()
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)

    func play(_ cue: SoundCue) {
        guard GamePreferences.shared.hapticsEnabled else { stopAutomatic(); return }
        guard !cue.isLoop, ![.whistle, .shield, .heartbeat, .casing].contains(cue) else { return }
        guard supported else { fallback(cue); return }
        worker.play(cue)
    }

    /// Accende il motore e prepara lo sparo prima che serva.
    func prepare(_ weapon: WeaponKind) {
        guard supported, GamePreferences.shared.hapticsEnabled else { return }
        worker.prepare(.weapon(weapon))
    }

    func stop() { worker.stop() }
    func stopAutomatic() { worker.stopAutomatic() }

    private func fallback(_ cue: SoundCue) {
        switch cue {
        case .enemy, .destroyed, .nova, .m45, .ak762, .sg12, .mg5, .gl40, .sr8, .explosion: heavy.impactOccurred()
        case .hit: light.impactOccurred()
        case .arc, .pulse, .p9, .ar556, .smg9, .tz9, .vx6: medium.impactOccurred()
        default: light.impactOccurred()
        }
    }
}

/// Core Haptics parla con un altro processo: accendere il motore o far partire una
/// vibrazione dal fotogramma lo teneva fermo per millisecondi. Tutto lo stato vive
/// soltanto sulla coda.
private final class HapticWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "vibrazione", qos: .userInteractive)
    private var engine: CHHapticEngine?
    /// Un lettore per effetto, riusato.
    private var players: [SoundCue: any CHHapticAdvancedPatternPlayer] = [:]
    private var automaticPlayer: (any CHHapticAdvancedPatternPlayer)?

    func play(_ cue: SoundCue) {
        queue.async { [self] in
            let isContinuous = [.smg9, .pdw57, .ar556, .ak762, .mg5, .vx6, .charging, .spinup].contains(cue)
            if isContinuous || cue == .lxc { silence() }
            // Un'interruzione puo' aver spento il motore: si riaccende e si riprova una volta.
            for _ in 0..<2 {
                do {
                    let ready = try player(for: cue)
                    try ready.start(atTime: CHHapticTimeImmediate)
                    if isContinuous { automaticPlayer = ready }
                    return
                } catch {
                    engine = nil
                    players = [:]
                    automaticPlayer = nil
                }
            }
        }
    }

    func prepare(_ cue: SoundCue) {
        queue.async { [self] in _ = try? player(for: cue) }
    }

    func stopAutomatic() {
        queue.async { [self] in silence() }
    }

    func stop() {
        queue.async { [self] in
            silence()
            engine?.stop(completionHandler: nil)
            engine = nil
            players = [:]
        }
    }

    private func silence() {
        try? automaticPlayer?.stop(atTime: CHHapticTimeImmediate)
        automaticPlayer = nil
    }

    private func player(for cue: SoundCue) throws -> any CHHapticAdvancedPatternPlayer {
        if let ready = players[cue] { return ready }
        let running: CHHapticEngine
        if let engine {
            running = engine
        } else {
            running = try CHHapticEngine()
            running.playsHapticsOnly = true
            try running.start()
            engine = running
        }
        let created = try running.makeAdvancedPlayer(with: CHHapticPattern(events: events(for: cue), parameters: []))
        players[cue] = created
        return created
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
            blow(length: 0.09, sharpness: 0.62, tail: 0.75)
        case .m45:
            blow(length: 0.14, sharpness: 0.34, tail: 1)
        case .smg9:
            automaticEvents(.smg9, intensity: 0.85, sharpness: 0.60)
        case .pdw57:
            automaticEvents(.pdw57, intensity: 0.80, sharpness: 0.75)
        case .ar556:
            automaticEvents(.ar556, intensity: 1, sharpness: 0.62)
        case .ak762:
            automaticEvents(.ak762, intensity: 1, sharpness: 0.36)
        case .lx1:
            [transient(0.75, 0.95, at: 0), continuous(0.65, 0.90, at: 0, duration: 0.08)]
        case .lxc:
            [transient(1, 0.75, at: 0), continuous(0.9, 0.80, at: 0.008, duration: 0.22)]
        case .charging:
            [continuous(0.23, 0.79, at: 0, duration: 0.60)]
        case .sg12:
            // Il rinculo, poi i due scatti della pompa insieme al suono.
            blow(length: 0.24, sharpness: 0.30, tail: 1)
                + [transient(0.55, 0.65, at: 0.35), transient(0.70, 0.85, at: 0.49)]
        case .sr8:
            blow(length: 0.32, sharpness: 0.55, tail: 1)
        case .mg5:
            automaticEvents(.mg5, intensity: 1, sharpness: 0.36)
        case .vx6:
            automaticEvents(.vx6, intensity: 0.80, sharpness: 0.68)
        case .gl40:
            [transient(1, 0.10, at: 0), continuous(0.85, 0.08, at: 0, duration: 0.14)]
        case .tz9:
            [continuous(0.45, 0.90, at: 0, duration: 0.30),
             transient(0.95, 1, at: 0), transient(0.50, 0.90, at: 0.031), transient(0.80, 1, at: 0.052),
             transient(0.40, 0.85, at: 0.098), transient(0.70, 1, at: 0.121), transient(0.35, 0.90, at: 0.180),
             transient(0.55, 1, at: 0.206), transient(0.30, 0.90, at: 0.265)]
        case .explosion:
            [transient(1, 0.30, at: 0), transient(1, 0.10, at: 0.03),
             continuous(1, 0.15, at: 0, duration: 0.45), continuous(0.55, 0.05, at: 0.45, duration: 0.55)]
        case .spinup:
            [continuous(0.20, 0.30, at: 0, duration: 0.25), continuous(0.35, 0.50, at: 0.25, duration: 0.25),
             continuous(0.55, 0.70, at: 0.50, duration: 0.20)]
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
        // Il vuoto prima del colpo dopo fa sentire una raffica e non un ronzio.
        return [transient(intensity, sharpness, at: 0),
                continuous(intensity * 0.9, sharpness * 0.6, at: 0, duration: interval * 0.6)]
    }

    /// Un colpo secco, il rinculo che spinge e il carrello che torna.
    private func blow(length: TimeInterval, sharpness: Float, tail: Float) -> [CHHapticEvent] {
        [transient(1, sharpness, at: 0), transient(1, sharpness * 0.5, at: 0.012),
         continuous(tail, sharpness * 0.4, at: 0, duration: length),
         transient(0.6, 0.8, at: length + 0.015)]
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
}
