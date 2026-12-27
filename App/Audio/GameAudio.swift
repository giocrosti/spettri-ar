import AVFoundation
import Darwin
import simd
import VectorARCore

@MainActor
final class GameAudio {
    private let preferences = GamePreferences.shared
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let weaponFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var buffers: [SoundCue: [AVAudioPCMBuffer]] = [:]
    /// L'ultima voce usata per ogni segnale: due volte di fila la stessa si nota.
    private var lastTake: [SoundCue: Int] = [:]
    private var weaponBuffers: [SoundCue: [AVAudioPCMBuffer]] = [:]
    private var engine: AVAudioEngine?
    private var environment: AVAudioEnvironmentNode?
    private var confirmation: AVAudioPlayerNode?
    private var ambient: AVAudioPlayerNode?
    private var tension: AVAudioPlayerNode?
    private var voices: [AVAudioPlayerNode] = []
    private var weaponVoices: [AVAudioPlayerNode] = []
    private var weaponPitch: [AVAudioUnitVarispeed] = []
    private var nextWeaponVoice = 0
    private var droneVoices: [AVAudioPlayerNode] = []
    private var droneAssignments: [Int: Int] = [:]
    private var nextVoice = 0
    private var sessionActive = false
    private var sessionCategory: AVAudioSession.Category?
    private var listener = SIMD3<Float>.zero
    private var forward = SIMD3<Float>(0, 0, -1)
    private var musicIntensity: Float = 0.1
    private var targetIntensity: Float = 0.1
    private var audioWasEnabled = true
    /// Coi fantasmi la musica la dirige `GhostScore`; coi droni cresce con le ondate.
    private var directed = false
    private var score: (tension: Float, combat: Float) = (0, 0)
    private var played: (tension: Float, combat: Float) = (0, 0)

    func startDirected() {
        directed = true
        start()
    }

    func setScore(tension: Float, combat: Float) { score = (tension, combat) }

    func start() {
        audioWasEnabled = preferences.audioEnabled
        guard audioWasEnabled else { pause(); return }
        if let engine {
            do {
                try configureSession()
                if !engine.isRunning { try engine.start() }
                wakeVoices()
                startMusic()
                for index in droneAssignments.values where !droneVoices[index].isPlaying {
                    droneVoices[index].play()
                }
            } catch {
                stop()
            }
            return
        }
        do {
            try configureSession()
            let newEngine = AVAudioEngine()
            let newEnvironment = AVAudioEnvironmentNode()
            newEnvironment.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            newEnvironment.distanceAttenuationParameters.referenceDistance = 1.5
            newEnvironment.distanceAttenuationParameters.maximumDistance = 15
            newEnvironment.distanceAttenuationParameters.rolloffFactor = 0.65
            newEngine.attach(newEnvironment)
            newEngine.connect(newEnvironment, to: newEngine.mainMixerNode, format: nil)
            let nodes = (0..<14).map { _ in AVAudioPlayerNode() }
            let droneNodes = (0..<4).map { _ in AVAudioPlayerNode() }
            for node in nodes + droneNodes {
                newEngine.attach(node)
                newEngine.connect(node, to: newEnvironment, format: format)
                node.renderingAlgorithm = preferences.spatialAudioEnabled ? .auto : .equalPowerPanning
            }
            let tick = AVAudioPlayerNode()
            newEngine.attach(tick)
            newEngine.connect(tick, to: newEngine.mainMixerNode, format: format)
            confirmation = tick
            let weaponNodes = (0..<10).map { _ in AVAudioPlayerNode() }
            let pitches = (0..<10).map { _ in AVAudioUnitVarispeed() }
            let weaponMixer = AVAudioMixerNode()
            // Le code delle raffiche si sommano: senza un limitatore gracchierebbero.
            let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
                componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
                componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
            newEngine.attach(weaponMixer)
            newEngine.attach(limiter)
            newEngine.connect(weaponMixer, to: limiter, format: weaponFormat)
            newEngine.connect(limiter, to: newEngine.mainMixerNode, format: weaponFormat)
            for (node, pitch) in zip(weaponNodes, pitches) {
                newEngine.attach(node)
                newEngine.attach(pitch)
                newEngine.connect(node, to: pitch, format: weaponFormat)
                newEngine.connect(pitch, to: weaponMixer, format: weaponFormat)
            }
            let background = AVAudioPlayerNode()
            let risingMusic = AVAudioPlayerNode()
            newEngine.attach(background)
            newEngine.attach(risingMusic)
            newEngine.connect(background, to: newEngine.mainMixerNode, format: format)
            newEngine.connect(risingMusic, to: newEngine.mainMixerNode, format: format)
            if buffers.isEmpty {
                for cue in SoundCue.allCases where !cue.usesWeaponChannel {
                    buffers[cue] = takes(of: cue, format: format)
                }
            }
            if weaponBuffers.isEmpty {
                for cue in SoundCue.allCases where cue.usesWeaponChannel {
                    weaponBuffers[cue] = takes(of: cue, format: weaponFormat)
                }
            }
            newEngine.prepare()
            try newEngine.start()
            engine = newEngine
            environment = newEnvironment
            voices = nodes
            weaponVoices = weaponNodes
            weaponPitch = pitches
            droneVoices = droneNodes
            ambient = background
            tension = risingMusic
            if let buffer = buffers[directed ? .ghostTension : .ambient]?.first {
                background.scheduleBuffer(buffer, at: nil, options: .loops)
            }
            if let buffer = buffers[directed ? .ghostFight : .musicTension]?.first {
                risingMusic.scheduleBuffer(buffer, at: nil, options: .loops)
            }
            wakeVoices()
            applyMusicVolume()
            startMusic()
        } catch {
            stop()
        }
    }

    /// Accese in anticipo e in silenzio: avviarle allo sparo costava tempo al fotogramma.
    private func wakeVoices() {
        for voice in weaponVoices + voices where !voice.isPlaying { voice.play() }
        if confirmation?.isPlaying == false { confirmation?.play() }
    }

    func updateListener(_ transform: simd_float4x4) {
        let p = transform.columns.3
        let z = transform.columns.2
        let y = transform.columns.1
        listener = SIMD3(p.x, p.y, p.z)
        forward = SIMD3(-z.x, -z.y, -z.z)
        environment?.listenerPosition = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        environment?.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: -z.x, y: -z.y, z: -z.z),
            up: AVAudio3DVector(x: y.x, y: y.y, z: y.z)
        )
        if !preferences.audioEnabled {
            if engine?.isRunning == true { pause() }
            audioWasEnabled = false
            return
        }
        let category: AVAudioSession.Category = preferences.audioInSilentMode ? .playback : .ambient
        if !audioWasEnabled || (engine != nil && sessionCategory != category) { start() }
        musicIntensity += (targetIntensity - musicIntensity) * 0.06
        applyMusicVolume()
    }

    func confirmHit(kill: Bool = false) {
        guard preferences.audioEnabled, engine?.isRunning == true,
              let tick = confirmation, let buffer = buffers[kill ? .banished : .confirmed]?.first else { return }
        tick.volume = Float(preferences.effectsVolume)
        tick.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !tick.isPlaying { tick.play() }
    }

    func play(_ cue: SoundCue, at position: SIMD3<Float>? = nil) {
        guard !cue.isLoop, preferences.audioEnabled, engine?.isRunning == true else { return }
        if cue.usesWeaponChannel {
            guard let buffer = weaponBuffers[cue]?.randomElement(), !weaponVoices.isEmpty else { return }
            let index = nextWeaponVoice
            nextWeaponVoice = (index + 1) % weaponVoices.count
            let node = weaponVoices[index]
            weaponPitch[index].rate = Float.random(in: 0.97...1.03)
            node.volume = Float(preferences.effectsVolume)
            restart(node, with: buffer)
            return
        }
        guard let takes = buffers[cue], !takes.isEmpty, !voices.isEmpty else { return }
        var take = Int.random(in: takes.indices)
        if take == lastTake[cue] { take = (take + 1) % takes.count }
        lastTake[cue] = take
        let buffer = takes[take]
        let node = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        let centered = listener + forward * 0.25
        let source = preferences.spatialAudioEnabled ? position ?? centered : centered
        node.position = AVAudio3DPoint(x: source.x, y: source.y, z: source.z)
        let algorithm: AVAudio3DMixingRenderingAlgorithm = preferences.spatialAudioEnabled
            && DevicePerformance.tuning(for: preferences.graphicsProfile).preferredFPS == 60 ? .auto : .equalPowerPanning
        if node.renderingAlgorithm != algorithm { node.renderingAlgorithm = algorithm }
        node.rate = cue.variants > 1 ? Float.random(in: 0.95...1.05) : 1
        node.volume = Float(preferences.effectsVolume)
        restart(node, with: buffer)
    }

    /// `stop()` aspetta il motore audio e tiene fermo il fotogramma: a ogni sparo si
    /// sentiva come uno scatto. Interrompere il suono in corso da' lo stesso risultato.
    private func restart(_ node: AVAudioPlayerNode, with buffer: AVAudioPCMBuffer) {
        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !node.isPlaying { node.play() }
    }

    /// Dedicated spatial source for each active drone. The loop stays on the
    /// same node as the drone moves, preserving its phase and direction.
    func updateDrone(id: Int, kind: DroneKind, at position: SIMD3<Float>) {
        guard preferences.audioEnabled, engine?.isRunning == true else { return }
        let index: Int
        if let assigned = droneAssignments[id] {
            index = assigned
        } else {
            guard let free = droneVoices.indices.first(where: { !droneAssignments.values.contains($0) }),
                  let buffer = buffers[.drone(kind)]?.first else { return }
            index = free
            droneAssignments[id] = free
            let node = droneVoices[free]
            node.stop()
            node.scheduleBuffer(buffer, at: nil, options: .loops)
        }
        let node = droneVoices[index]
        let source = preferences.spatialAudioEnabled ? position : listener + forward * 0.25
        node.position = AVAudio3DPoint(x: source.x, y: source.y, z: source.z)
        let algorithm: AVAudio3DMixingRenderingAlgorithm = preferences.spatialAudioEnabled
            && DevicePerformance.tuning(for: preferences.graphicsProfile).preferredFPS == 60 ? .auto : .equalPowerPanning
        if node.renderingAlgorithm != algorithm { node.renderingAlgorithm = algorithm }
        node.volume = Float(preferences.effectsVolume) * 0.55
        if !node.isPlaying { node.play() }
    }

    func removeDrone(id: Int) {
        guard let index = droneAssignments.removeValue(forKey: id) else { return }
        droneVoices[index].stop()
    }

    func removeAllDrones() {
        for node in droneVoices { node.stop() }
        droneAssignments.removeAll(keepingCapacity: true)
    }

    /// Add the synchronized rhythmic stem gradually as the waves grow.
    func setWave(_ wave: Int) {
        targetIntensity = 0.1 + 0.9 * Float(min(10, max(1, wave)) - 1) / 9
    }

    func pause() {
        confirmation?.stop()
        for voice in voices { voice.stop() }
        for voice in weaponVoices { voice.stop() }
        for index in droneAssignments.values { droneVoices[index].pause() }
        ambient?.pause()
        tension?.pause()
        engine?.pause()
    }

    func stop() {
        confirmation?.stop()
        confirmation = nil
        for voice in voices { voice.stop() }
        for voice in weaponVoices { voice.stop() }
        ambient?.stop()
        tension?.stop()
        removeAllDrones()
        engine?.stop()
        voices.removeAll()
        weaponVoices.removeAll()
        weaponPitch.removeAll()
        droneVoices.removeAll()
        ambient = nil
        tension = nil
        environment = nil
        engine = nil
        musicIntensity = 0.1
        targetIntensity = 0.1
        score = (0, 0)
        played = (0, 0)
        nextVoice = 0
        nextWeaponVoice = 0
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
        sessionCategory = nil
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category = preferences.audioInSilentMode ? .playback : .ambient
        if sessionCategory != category {
            try session.setCategory(category, mode: .default,
                                    options: category == .playback ? [.mixWithOthers] : [])
            sessionCategory = category
        }
        if !sessionActive {
            try session.setActive(true)
            sessionActive = true
        }
    }

    private func applyMusicVolume() {
        if directed {
            // Un gradino di volume si sentirebbe come un clic.
            played.tension += (score.tension - played.tension) * 0.15
            played.combat += (score.combat - played.combat) * 0.15
            let level = Float(preferences.musicVolume)
            ambient?.volume = level * played.tension
            tension?.volume = level * played.combat
            return
        }
        let volume = Float(preferences.ambientVolume)
        ambient?.volume = volume * 0.70
        tension?.volume = volume * musicIntensity * 0.75
    }

    private func startMusic() {
        let hostTime = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05)
        let time = AVAudioTime(hostTime: hostTime)
        if ambient?.isPlaying == false { ambient?.play(at: time) }
        if tension?.isPlaying == false { tension?.play(at: time) }
    }

    /// Le registrazioni numerate, o quella sola, o le voci sintetiche di riserva.
    private func takes(of cue: SoundCue, format: AVAudioFormat) -> [AVAudioPCMBuffer] {
        let numbered = (1...cue.variants).compactMap { loadBuffer("\(cue.rawValue)_\($0)", format: format) }
        if !numbered.isEmpty { return numbered }
        if let single = loadBuffer(cue.rawValue, format: format) { return [single] }
        return (0..<cue.variants).compactMap { makeBuffer(cue, format: format, variant: $0) }
    }

    private func loadBuffer(_ name: String, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Audio")
                ?? Bundle.main.url(forResource: name, withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              file.processingFormat.sampleRate == format.sampleRate,
              file.processingFormat.channelCount == format.channelCount,
              file.length > 0, file.length <= Int64(UInt32.max),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { return nil }
        do {
            try file.read(into: buffer)
            return buffer.frameLength > 0 ? buffer : nil
        } catch { return nil }
    }

    private func makeBuffer(_ cue: SoundCue, format: AVAudioFormat, variant: Int) -> AVAudioPCMBuffer? {
        let samples = SoundDesign.samples(for: cue, variant: variant)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for channelIndex in 0..<Int(format.channelCount) {
            for index in samples.indices { channels[channelIndex][index] = samples[index] }
        }
        return buffer
    }
}
