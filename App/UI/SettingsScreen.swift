import SwiftUI
import VectorARCore

struct SettingsScreen: View {
    @ObservedObject private var preferences = GamePreferences.shared
    var body: some View {
        Form {
            Section("Accessibilità") {
                Toggle("Tocca la metà destra per sparare", isOn: $preferences.tapToFire)
                Toggle("Ricarica automatica", isOn: $preferences.automaticReload)
            Toggle("Comandi per mancini", isOn: $preferences.leftHanded)
                Toggle("Indicatori danno droni", isOn: $preferences.damageIndicatorsEnabled)
                Toggle("Riduci effetti", isOn: $preferences.reduceEffects)
                Toggle("Feedback aptico", isOn: $preferences.hapticsEnabled)
            }
            Section("Audio") {
                Toggle("Audio", isOn: $preferences.audioEnabled)
                Toggle("Audio anche in modalità silenziosa", isOn: $preferences.audioInSilentMode)
                Toggle("Audio spaziale", isOn: $preferences.spatialAudioEnabled)
                LabeledContent("Volume effetti", value: "\(Int(preferences.effectsVolume * 100))%")
                Slider(value: $preferences.effectsVolume, in: 0...1).accessibilityLabel("Volume effetti")
                LabeledContent("Volume musica", value: "\(Int(preferences.ambientVolume * 100))%")
                Slider(value: $preferences.ambientVolume, in: 0...1).accessibilityLabel("Volume musica")
            }
            DebugOptionsSection()
            Section("Debug") {
                NavigationLink("Taratura") { TuningPanel() }
            }
            Section("Grafica") {
                Picker("Profilo", selection: $preferences.graphicsProfile) {
                    ForEach(GraphicsProfile.allCases) { profile in Text(profile.label).tag(profile) }
                }
            }
            Section {
                NavigationLink("Crediti") { CreditsScreen() }.accessibilityIdentifier("settings.credits")
            }
        }.navigationTitle("Impostazioni")
    }
}
