import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import VectorARCore

@MainActor
final class TuningStore: ObservableObject {
    static let shared = TuningStore()
    private static let key = "VectorAR.gameplayTuning"
    private let defaults: UserDefaults

    @Published private(set) var tuning: GameplayTuning

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(GameplayTuning.self, from: data) {
            tuning = saved.validated()
        } else {
            tuning = GameplayTuning()
        }
    }

    func replace(with value: GameplayTuning) {
        tuning = value.validated()
        if let data = try? JSONEncoder().encode(tuning) {
            defaults.set(data, forKey: Self.key)
        }
    }

    func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(tuning)
    }

    func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(GameplayTuning.self, from: data)
        replace(with: decoded)
    }
}

struct TuningPanel: View {
    @ObservedObject private var store = TuningStore.shared
    @State private var document: TuningDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            WeaponBalanceSection(tuning: store.tuning)
            Section("Movimento dei droni") {
                slider("Velocità", value: binding(\.droneSpeedMultiplier), in: GameplayTuning.movementMultiplierRange, step: 0.05, unit: "×")
                slider("Accelerazione", value: binding(\.droneAccelerationMultiplier), in: GameplayTuning.movementMultiplierRange, step: 0.05, unit: "×")
                integerSlider("Droni attivi massimi", value: binding(\.maxActiveDrones), in: GameplayTuning.activeDronesRange)
            }
            Section("Fuoco nemico") {
                slider("Cadenza", value: binding(\.enemyFireRateMultiplier), in: GameplayTuning.enemyFireRateRange, step: 0.05, unit: "×")
                slider("Velocità proiettili", value: binding(\.enemyProjectileSpeedMultiplier), in: GameplayTuning.projectileSpeedRange, step: 0.05, unit: "×")
                slider("Errore di mira (Normale)", value: binding(\.enemyAimErrorDegrees), in: GameplayTuning.enemyAimErrorRange, step: 0.5, unit: "°")
                integerSlider("Attaccanti simultanei massimi", value: binding(\.maxSimultaneousAttackers), in: GameplayTuning.activeDronesRange)
            }
            Section {
                slider("Cono di mira assistita", value: binding(\.aimAssistDegrees), in: GameplayTuning.aimAssistRange, step: 0.5, unit: "°")
            } header: {
                Text("Mira del giocatore")
            } footer: {
                Text("Imposta 0° per disattivare la mira assistita.")
            }
            ForEach(Array(Set(TuningControl.allCases.map { $0.spec.group })).sorted(), id: \.self) { group in
                Section(group) {
                    ForEach(TuningControl.allCases.filter { $0.spec.group == group }, id: \.self) { key in
                        slider(key.spec.title, value: controlBinding(key), in: key.spec.range, step: key.spec.step)
                    }
                }
            }
            ForEach(WeaponKind.allCases, id: \.self) { kind in
                Section(kind.label) {
                    slider("Danni", value: weaponBinding(\.damage, for: kind), in: WeaponTuning.damageRange, step: 1)
                    slider("Colpi al secondo", value: weaponBinding(\.shotsPerSecond, for: kind), in: WeaponTuning.fireRateRange, step: 0.1)
                    integerSlider("Colpi nel caricatore", value: weaponBinding(\.magazineCapacity, for: kind), in: WeaponTuning.magazineRange)
                    DisclosureGroup("Regolazioni avanzate") {
                        ForEach(WeaponControl.allCases.filter { $0.applies(to: kind) }, id: \.self) { key in
                            slider(key.spec.title, value: adjustment(key, kind), in: key.spec.range, step: key.spec.step)
                        }
                    }
                }
            }
            Section {
                Button("Importa taratura") { isImporting = true }
                Button("Esporta taratura") {
                    do {
                        document = TuningDocument(data: try store.exportJSON())
                        isExporting = true
                    } catch { errorMessage = error.localizedDescription }
                }
                Button("Ripristina valori iniziali", role: .destructive) {
                    store.replace(with: GameplayTuning())
                }
            } header: {
                Text("Profili JSON")
            } footer: {
                Text("Le modifiche vengono salvate automaticamente sul dispositivo.")
            }
        }
        .navigationTitle("Taratura")
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                try store.importJSON(Data(contentsOf: url))
            } catch { errorMessage = error.localizedDescription }
        }
        .fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: "VectorAR-Taratura") { result in
            if case .failure(let error) = result { errorMessage = error.localizedDescription }
        }
        .alert("Errore nella taratura", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func adjustment(_ key: WeaponControl, _ kind: WeaponKind) -> Binding<Float> {
        Binding(get: { store.tuning.spec(kind)[keyPath: key.spec.path] }, set: { value in
            var tuning = store.tuning
            tuning.adjust(key, value: value, for: kind)
            store.replace(with: tuning)
        })
    }

    private func controlBinding(_ key: TuningControl) -> Binding<Float> {
        Binding(get: { store.tuning[key] }, set: { value in
            var tuning = store.tuning
            tuning[key] = value
            store.replace(with: tuning)
        })
    }

    private func binding<Value>(_ path: WritableKeyPath<GameplayTuning, Value>) -> Binding<Value> {
        Binding(get: { store.tuning[keyPath: path] }, set: { value in
            var tuning = store.tuning
            tuning[keyPath: path] = value
            store.replace(with: tuning)
        })
    }

    private func weaponBinding<Value>(_ path: WritableKeyPath<WeaponTuning, Value>, for kind: WeaponKind) -> Binding<Value> {
        Binding(get: { store.tuning.weapon(kind)[keyPath: path] }, set: { value in
            var tuning = store.tuning
            var weapon = tuning.weapon(kind)
            weapon[keyPath: path] = value
            tuning.setWeapon(weapon, for: kind)
            store.replace(with: tuning)
        })
    }

    private func slider(_ label: String, value: Binding<Float>, in range: ClosedRange<Float>,
                        step: Float, unit: String = "") -> some View {
        VStack(alignment: .leading) {
            LabeledContent(label, value: value.wrappedValue.formatted(.number.precision(.fractionLength(0...3))) + unit)
            Slider(value: value, in: range, step: step).accessibilityLabel(label)
        }
    }

    private func integerSlider(_ label: String, value: Binding<Int>, in range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(label, value: value.wrappedValue.formatted())
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                .accessibilityLabel(label)
        }
    }
}

private struct TuningDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
