import Foundation

public enum SoundCue: String, CaseIterable, Sendable {
    case pulse, flux, nova, arc, hit, blocked, destroyed, enemy, bonus, reload, ambient, charging, whistle, shield, heartbeat
    case confirmed, shieldImpact, shieldBreak
    case droneScout, droneSentinel, droneTitan, dronePhantom, musicTension
    case p9, m45, smg9, pdw57, ar556, ak762, lx1, lxc
    case sg12, mg5, gl40, tz9, vx6, sr8, explosion, spinup
    case emptyClick, slide, casing
    case ghostMoan, ghostAttack, ghostSlap, ghostDeath, ghostInhale, ghostScream

    public static func weapon(_ kind: WeaponKind) -> SoundCue {
        switch kind {
        case .p9: .p9
        case .m45: .m45
        case .smg9: .smg9
        case .pdw57: .pdw57
        case .ar556: .ar556
        case .ak762: .ak762
        case .lx1: .lx1
        case .lxc: .lxc
        case .sg12: .sg12
        case .mg5: .mg5
        case .gl40: .gl40
        case .tz9: .tz9
        case .vx6: .vx6
        case .sr8: .sr8
        }
    }

    public var usesWeaponChannel: Bool {
        switch self {
        case .p9, .m45, .smg9, .pdw57, .ar556, .ak762, .lx1, .lxc,
             .sg12, .mg5, .gl40, .tz9, .vx6, .sr8, .explosion, .spinup,
             .emptyClick, .slide, .casing, .reload, .charging: true
        default: false
        }
    }

    public static func drone(_ kind: DroneKind) -> SoundCue {
        switch kind {
        case .scout: .droneScout
        case .sentinel: .droneSentinel
        case .titan: .droneTitan
        case .phantom: .dronePhantom
        }
    }

    public var isLoop: Bool {
        switch self {
        case .ambient, .musicTension, .droneScout, .droneSentinel, .droneTitan, .dronePhantom: true
        default: false
        }
    }
}

/// Deterministic, original mono waveforms. The app builds AVAudio buffers from them.
public enum SoundDesign {
    public static func samples(for cue: SoundCue, sampleRate: Int = 44_100) -> [Float] {
        guard (8_000...96_000).contains(sampleRate) else { return [] }
        if cue.isLoop { return loop(for: cue, sampleRate: sampleRate) }
        if let shot = ballisticShot(for: cue, sampleRate: sampleRate) { return shot }
        if let voice = ghostVoice(for: cue, sampleRate: sampleRate) { return voice }

        let profile: (duration: Double, start: Double, end: Double, noise: Double, decay: Double, level: Double)
        switch cue {
        case .pulse: profile = (0.19, 920, 180, 0.10, 4, 0.60)
        case .flux: profile = (0.095, 740, 330, 0.22, 4.5, 0.48)
        case .nova: profile = (0.42, 350, 65, 0.28, 4, 0.72)
        case .arc: profile = (0.24, 380, 110, 0.52, 4, 0.52)
        case .p9, .m45, .smg9, .pdw57, .ar556, .ak762, .sg12, .mg5, .vx6, .sr8: return []
        case .gl40: profile = (0.28, 170, 55, 0.18, 4.5, 0.80)
        case .tz9: profile = (0.34, 320, 90, 0.60, 2, 0.60)
        case .explosion: profile = (1.2, 110, 30, 0.80, 4, 0.90)
        case .spinup: profile = (0.70, 40, 420, 0.25, -0.75, 0.28)
        case .ghostMoan, .ghostAttack, .ghostDeath, .ghostInhale, .ghostScream: return []
        case .ghostSlap: profile = (0.24, 210, 60, 0.74, 5, 0.92)
        case .lx1: profile = (0.15, 2900, 420, 0.05, 4, 0.62)
        case .lxc: profile = (0.36, 1850, 160, 0.19, 3.3, 0.74)
        case .emptyClick: profile = (0.075, 2100, 610, 0.44, 8, 0.29)
        case .slide: profile = (0.19, 1900, 210, 0.81, 3.5, 0.46)
        case .casing: profile = (0.13, 4100, 2330, 0.29, 5, 0.23)
        case .confirmed: profile = (0.064, 2200, 1550, 0.06, 3, 0.46)
        case .shieldImpact: profile = (0.22, 620, 1220, 0.12, 3, 0.69)
        case .shieldBreak: profile = (0.34, 1780, 110, 0.56, 3, 0.85)
        case .hit: profile = (0.13, 1350, 850, 0.09, 3.5, 0.52)
        case .blocked: profile = (0.12, 340, 90, 0.42, 4, 0.45)
        case .destroyed: profile = (0.48, 180, 42, 0.66, 4, 0.68)
        case .enemy: profile = (0.28, 500, 140, 0.22, 3, 0.55)
        case .bonus: profile = (0.35, 430, 1050, 0.02, 2, 0.40)
        case .reload: profile = (0.30, 190, 480, 0.12, 2.5, 0.36)
        case .charging: profile = (0.60, 220, 1300, 0.03, -0.75, 0.21)
        case .whistle: profile = (0.25, 2100, 370, 0.38, 2, 0.46)
        case .shield: profile = (0.37, 245, 42, 0.46, 3.2, 0.86)
        case .heartbeat: profile = (0.21, 94, 41, 0.03, 5, 0.65)
        case .ambient, .musicTension, .droneScout, .droneSentinel, .droneTitan, .dronePhantom: return []
        }
        let count = max(2, Int(profile.duration * Double(sampleRate)))
        var noiseSeed: UInt64 = 0x9E3779B97F4A7C15
        var output: [Float] = []
        output.reserveCapacity(count)
        for index in 0..<count {
            let t = Double(index) / Double(sampleRate)
            let progress = Double(index) / Double(count - 1)
            let phase = 2 * Double.pi * (profile.start * t + 0.5 * (profile.end - profile.start) * t * t / profile.duration)
            noiseSeed = noiseSeed &* 6_364_136_223_846_793_005 &+ 1
            let noise = Double((noiseSeed >> 40) & 0xFFFFFF) / Double(0xFFFFFF) * 2 - 1
            let tone = 0.75 * sin(phase) + 0.25 * sin(phase * 1.5)
            let envelope = min(1, t / 0.006) * exp(-profile.decay * progress) * min(1, (1 - progress) * 16)
            let value = profile.level * envelope * ((1 - profile.noise) * tone + profile.noise * noise)
            output.append(Float(min(1, max(-1, value))))
        }
        return output
    }

    private static func ballisticShot(for cue: SoundCue, sampleRate: Int) -> [Float]? {
        let profile: (duration: Double, bass: Double, body: Double, crack: Double)
        switch cue {
        case .p9: profile = (0.23, 135, 0.40, 0.77)
        case .m45: profile = (0.32, 90, 0.76, 0.59)
        case .smg9: profile = (0.17, 146, 0.35, 0.67)
        case .pdw57: profile = (0.18, 188, 0.23, 0.88)
        case .ar556: profile = (0.25, 115, 0.50, 0.95)
        case .ak762: profile = (0.30, 78, 0.82, 0.72)
        case .sg12: profile = (0.62, 62, 0.95, 0.70)
        case .mg5: profile = (0.28, 70, 0.90, 0.80)
        case .vx6: profile = (0.09, 160, 0.30, 0.90)
        case .sr8: profile = (0.80, 66, 0.90, 1.0)
        default: return nil
        }
        let (duration, bass, body, crack) = profile
        var seed: UInt64 = 0xD5A37F4A7C15
        var previousNoise = 0.0
        let count = Int(duration * Double(sampleRate))
        return (0..<count).map { index in
            let t = Double(index) / Double(sampleRate)
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            let noise = Double((seed >> 40) & 0xFFFFFF) / Double(0xFFFFFF) * 2 - 1
            let transient = (noise - previousNoise * 0.55) * crack * exp(-t * 95)
            previousNoise = noise
            let pressure = sin(2 * .pi * bass * t) * body * exp(-t * 46)
            let tail = noise * 0.11 * exp(-t * 15)
            let actionTime = max(0, t - 0.042)
            var action = t > 0.042 ? sin(2 * .pi * 1400 * actionTime) * 0.095 * exp(-actionTime * 180) : 0
            // La pompa: due scatti staccati dal boato, si devono sentire anche senza i campioni.
            if cue == .sg12 {
                for (start, pitch) in [(0.35, 900.0), (0.50, 1300.0)] where t > start {
                    action += sin(2 * .pi * pitch * (t - start)) * 0.30 * exp(-(t - start) * 90)
                }
            }
            let envelope = min(1, t / 0.0007) * min(1, (duration - t) / 0.025)
            return Float(tanh((transient + pressure + tail + action) * envelope))
        }
    }

    /// Voce soffiata: una corda vocale sintetica dentro due risonanze che si
    /// spostano, come una bocca che cambia forma sotto la stoffa.
    private static func ghostVoice(for cue: SoundCue, sampleRate: Int) -> [Float]? {
        let profile: (duration: Double, pitch: Double, fall: Double, low: Double, high: Double, breath: Double, level: Double)
        switch cue {
        case .ghostMoan: profile = (1.9, 118, 0.72, 320, 640, 0.35, 0.62)
        case .ghostAttack: profile = (0.75, 150, 1.65, 480, 1150, 0.55, 0.85)
        case .ghostDeath: profile = (1.6, 210, 0.32, 780, 260, 0.62, 0.80)
        // Il respiro strozzato avvisa, l'urlo acuto parte insieme all'onda.
        case .ghostInhale: profile = (0.9, 240, 1.9, 700, 1500, 0.86, 0.70)
        case .ghostScream: profile = (1.15, 520, 0.78, 1250, 2300, 0.42, 0.95)
        default: return nil
        }
        let count = Int(profile.duration * Double(sampleRate))
        var seed: UInt64 = 0x6057
        var phase = 0.0
        var first = (0.0, 0.0)
        var second = (0.0, 0.0)
        var raw: [Double] = []
        raw.reserveCapacity(count)
        for index in 0..<count {
            let t = Double(index) / Double(sampleRate)
            let progress = Double(index) / Double(max(1, count - 1))
            let vibrato = 1 + 0.025 * sin(2 * .pi * 5.2 * t)
            phase += profile.pitch * pow(profile.fall, progress) * vibrato / Double(sampleRate)
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            let noise = Double((seed >> 40) & 0xFFFFFF) / Double(0xFFFFFF) * 2 - 1
            let source = (2 * phase.truncatingRemainder(dividingBy: 1) - 1) * (1 - profile.breath) + noise * profile.breath
            let formant = profile.low + (profile.high - profile.low) * sin(.pi * progress)
            let value = resonate(source, formant, 0.985, sampleRate, &first)
                + 0.45 * resonate(source, formant * 2.6, 0.975, sampleRate, &second)
            let envelope = min(1, progress / 0.18) * min(1, (1 - progress) / 0.35)
            raw.append(value * envelope)
        }
        let peak = max(1e-9, raw.map(abs).max() ?? 1)
        return raw.map { Float(min(1, max(-1, $0 / peak * profile.level))) }
    }

    private static func resonate(_ input: Double, _ frequency: Double, _ radius: Double, _ sampleRate: Int,
                                 _ memory: inout (Double, Double)) -> Double {
        let limited = min(frequency, Double(sampleRate) * 0.45)
        let output = input * (1 - radius) + 2 * radius * cos(2 * .pi * limited / Double(sampleRate)) * memory.0
            - radius * radius * memory.1
        memory = (output, memory.0)
        return output
    }

    private static func loop(for cue: SoundCue, sampleRate: Int) -> [Float] {
        if cue == .ambient || cue == .musicTension {
            let notes: [Double] = [55, 65.5, 49, 73.5]
            return (0..<(sampleRate * 8)).map { index in
                let t = Double(index) / Double(sampleRate)
                // Both stems share an eight-second, 120 BPM transport.
                let step = (t * 2).truncatingRemainder(dividingBy: 1)
                let articulation = min(1, step * 23) * exp(-4 * step)
                let bass = notes[Int(t / 2) % notes.count]
                let tone = cue == .ambient
                    ? sin(2 * .pi * bass * t) + 0.35 * sin(4 * .pi * bass * t)
                    : sin(2 * .pi * bass * 4 * t) + 0.25 * sin(2 * .pi * bass * 6 * t)
                return Float(0.19 * articulation * tone)
            }
        }
        let carrier: Double
        switch cue {
        case .droneScout: carrier = 112
        case .droneSentinel: carrier = 84
        case .droneTitan: carrier = 48
        case .dronePhantom: carrier = 146
        default: return []
        }
        return (0..<(sampleRate * 2)).map { index in
            let t = Double(index) / Double(sampleRate)
            let modulation = 0.75 + 0.25 * sin(2 * .pi * 8 * t)
            let motor = sin(2 * .pi * carrier * t) + 0.30 * sin(4 * .pi * carrier * t)
            return Float(0.21 * modulation * motor)
        }
    }
}
