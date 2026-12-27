import Combine
import Foundation
import VectorARCore

@MainActor
final class GamePreferences: ObservableObject {
    static let shared = GamePreferences()
    private let defaults: UserDefaults

    @Published var tapToFire: Bool { didSet { save(tapToFire, "tapToFire") } }
    @Published var leftHanded: Bool { didSet { save(leftHanded, "leftHanded") } }
    @Published var damageIndicatorsEnabled: Bool { didSet { save(damageIndicatorsEnabled, "damageIndicatorsEnabled") } }
    @Published var reduceEffects: Bool { didSet { save(reduceEffects, "reduceEffects") } }
    @Published var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    @Published var audioEnabled: Bool { didSet { save(audioEnabled, "audioEnabled") } }
    @Published var audioInSilentMode: Bool { didSet { save(audioInSilentMode, "audioInSilentMode") } }
    @Published var spatialAudioEnabled: Bool { didSet { save(spatialAudioEnabled, "spatialAudioEnabled") } }
    @Published var effectsVolume: Double { didSet { save(effectsVolume, "effectsVolume") } }
    @Published var musicVolume: Double { didSet { save(musicVolume, "musicVolume") } }
    @Published var ambientVolume: Double { didSet { save(ambientVolume, "ambientVolume") } }
    @Published var graphicsProfile: GraphicsProfile { didSet { save(graphicsProfile.rawValue, "graphicsProfile") } }
    @Published var automaticReload: Bool { didSet { save(automaticReload, "automaticReload") } }
    /// Le istruzioni si aprono da sole una volta; poi stanno dietro al pulsante del menu.
    @Published var guideSeen: Bool { didSet { save(guideSeen, "guideSeen") } }
    @Published private(set) var primary: WeaponKind
    @Published private(set) var secondary: WeaponKind
    @Published var selectedWeapon: WeaponKind {
        didSet {
            save(selectedWeapon.rawValue, "selectedWeapon")
            if selectedWeapon.primary { primary = selectedWeapon } else { secondary = selectedWeapon }
            save(primary.rawValue, "primary")
            save(secondary.rawValue, "secondary")
        }
    }
    @Published var debugOptions: GameDebugOptions {
        didSet { if let encoded = try? JSONEncoder().encode(debugOptions) { save(encoded, "debugOptions") } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tapToFire = defaults.bool(forKey: "VectorAR.tapToFire")
        leftHanded = defaults.object(forKey: "VectorAR.leftHanded") as? Bool ?? false
        damageIndicatorsEnabled = defaults.object(forKey: "VectorAR.damageIndicatorsEnabled") as? Bool ?? true
        reduceEffects = defaults.object(forKey: "VectorAR.reduceEffects") as? Bool ?? false
        hapticsEnabled = defaults.object(forKey: "VectorAR.hapticsEnabled") as? Bool ?? true
        audioEnabled = defaults.object(forKey: "VectorAR.audioEnabled") as? Bool ?? true
        audioInSilentMode = defaults.object(forKey: "VectorAR.audioInSilentMode") as? Bool ?? true
        spatialAudioEnabled = defaults.object(forKey: "VectorAR.spatialAudioEnabled") as? Bool ?? true
        effectsVolume = min(1, max(0, defaults.object(forKey: "VectorAR.effectsVolume") as? Double ?? 0.7))
        musicVolume = min(1, max(0, defaults.object(forKey: "VectorAR.musicVolume") as? Double ?? 0.5))
        ambientVolume = min(1, max(0, defaults.object(forKey: "VectorAR.ambientVolume") as? Double ?? 0.25))
        graphicsProfile = GraphicsProfile(rawValue: defaults.string(forKey: "VectorAR.graphicsProfile") ?? "") ?? .balanced
        automaticReload = defaults.object(forKey: "VectorAR.automaticReload") as? Bool ?? true
        guideSeen = defaults.bool(forKey: "VectorAR.guideSeen")
        let saved = WeaponKind.saved(defaults.string(forKey: "VectorAR.selectedWeapon") ?? "") ?? .lx1
        selectedWeapon = saved
        let first = WeaponKind.saved(defaults.string(forKey: "VectorAR.primary") ?? "")
        let second = WeaponKind.saved(defaults.string(forKey: "VectorAR.secondary") ?? "")
        primary = saved.primary ? saved : (first.flatMap { $0.primary ? $0 : nil } ?? .smg9)
        secondary = !saved.primary ? saved : (second.flatMap { !$0.primary ? $0 : nil } ?? .lx1)
        if let data = defaults.data(forKey: "VectorAR.debugOptions"),
           let saved = try? JSONDecoder().decode(GameDebugOptions.self, from: data) {
            debugOptions = saved
        } else { debugOptions = GameDebugOptions() }
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: "VectorAR.\(key)") }
}
