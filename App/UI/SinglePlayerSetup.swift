import SwiftUI
import VectorARCore

struct SinglePlayerSetup: View {
    @State private var config: MatchConfiguration = {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-StaticShotTest") {
            return MatchConfiguration(mode: .training, weapon: .lx1, trainingTarget: .staticTarget)
        }
        if ProcessInfo.processInfo.arguments.contains("-MovingShotTest") {
            return MatchConfiguration(mode: .training, weapon: .lx1, trainingTarget: .moving)
        }
        #endif
        return MatchConfiguration(weapon: GamePreferences.shared.selectedWeapon)
    }()
    var body: some View {
        Form {
            Section("Partita") {
                Picker("Modalità", selection: $config.mode) {
                    ForEach(GameMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Difficoltà", selection: $config.difficulty) {
                    ForEach(Difficulty.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if config.mode == .training {
                    Picker("Bersaglio", selection: $config.trainingTarget) {
                        ForEach(TrainingTarget.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Senza limite di tempo", isOn: $config.unlimitedTraining)
                }
                if config.mode == .timeAttack || (config.mode == .training && !config.unlimitedTraining) {
                    Picker("Durata", selection: $config.timeLimit) {
                        ForEach([60, 120, 180], id: \.self) { Text("\($0) secondi").tag($0) }
                    }
                }
            }
            Section("Equipaggiamento") {
                Picker("Arma", selection: $config.weapon) {
                    ForEach(WeaponKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section {
                NavigationLink("Gioca subito") { ScannerScreen(configuration: config) }
                    .accessibilityIdentifier("setup.play")
                NavigationLink("Prepara l’arena manualmente") { ScannerScreen(configuration: config, quickPlay: false) }
                    .accessibilityIdentifier("setup.scan")
                NavigationLink("Stanza virtuale") { ScannerScreen(configuration: config, virtual: true) }
                    .accessibilityIdentifier("setup.virtual")
            } footer: {
                Text("Stanza virtuale senza fotocamera. Trascina un dito per mirare e due per spostarti.")
            }
        }.navigationTitle("Partita singola")
    }
}
