import SwiftUI
import UIKit
import VectorARCore

/// Solo quel che cambia qualcosa contro i fantasmi: le opzioni dei droni qui non facevano niente.
struct SettingsScreen: View {
    @ObservedObject private var preferences = GamePreferences.shared

    var body: some View {
        Form {
            #if SVILUPPO
            Section {
                NavigationLink { DevelopmentScreen() } label: { Label("Sviluppo", systemImage: "hammer.fill") }
                    .accessibilityIdentifier("settings.development")
            } footer: {
                Text("Solo nelle versioni di prova: in quella per l’App Store non c’è.")
            }
            #endif
            Section(tr("Gioco", "Game")) {
                Toggle(tr("Ricarica automatica", "Automatic reload"), isOn: $preferences.automaticReload)
                Toggle(tr("Riduci effetti", "Reduce effects"), isOn: $preferences.reduceEffects)
                Toggle(tr("Vibrazione", "Vibration"), isOn: $preferences.hapticsEnabled)
                Picker(tr("Grafica", "Graphics"), selection: $preferences.graphicsProfile) {
                    ForEach(GraphicsProfile.allCases) { profile in Text(profile.label).tag(profile) }
                }.tint(Theme.bone)
            }
            Section(tr("Audio", "Sound")) {
                Toggle(tr("Audio", "Sound"), isOn: $preferences.audioEnabled)
                Toggle(tr("Audio anche in modalità silenziosa", "Sound even in silent mode"), isOn: $preferences.audioInSilentMode)
                Toggle(tr("Audio spaziale", "Spatial audio"), isOn: $preferences.spatialAudioEnabled)
                LabeledContent(tr("Volume", "Volume"), value: "\(Int(preferences.effectsVolume * 100))%")
                Slider(value: $preferences.effectsVolume, in: 0...1).accessibilityLabel(tr("Volume", "Volume"))
                LabeledContent(tr("Musica", "Music"), value: "\(Int(preferences.musicVolume * 100))%")
                Slider(value: $preferences.musicVolume, in: 0...1).accessibilityLabel(tr("Musica", "Music")).accessibilityIdentifier("settings.music")
            }
            Section {
                // Il rosso degli interruttori qui sembrerebbe un avviso.
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: { LabeledContent(tr("Lingua", "Language"), value: tr("Italiano", "English")) }.tint(.primary)
            }
            Section(tr("Informazioni", "About")) {
                NavigationLink(LegalPage.privacy.title) { LegalScreen(page: .privacy) }.accessibilityIdentifier("settings.privacy")
                NavigationLink(LegalPage.terms.title) { LegalScreen(page: .terms) }.accessibilityIdentifier("settings.terms")
                NavigationLink(tr("Crediti", "Credits")) { CreditsScreen() }.accessibilityIdentifier("settings.credits")
                if let contact = LegalPage.contact { Link(tr("Segnala un problema", "Report a problem"), destination: contact).tint(.primary) }
                LabeledContent(tr("Versione", "Version"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
        }.tint(Theme.red).navigationTitle(tr("Impostazioni", "Settings"))
    }
}
