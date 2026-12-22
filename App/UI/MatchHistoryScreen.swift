import SwiftUI
import VectorARCore

struct MatchHistoryScreen: View {
    @ObservedObject private var history = MatchHistory.shared
    @State private var confirmClear = false
    var body: some View {
        List {
            if history.results.isEmpty {
                Text("Nessuna partita salvata.").foregroundStyle(.secondary)
            } else {
                Section("Record personali") {
                    LabeledContent("Miglior punteggio", value: "\(history.results.map(\.stats.score).max() ?? 0)")
                    LabeledContent("Serie migliore", value: "\(history.results.map(\.stats.bestStreak).max() ?? 0)")
                    LabeledContent("Sopravvivenza", value: "\(Int(history.results.filter { $0.configuration.mode == .survival }.map(\.stats.elapsed).max() ?? 0)) s")
                }
            }
            ForEach(Array(history.results.enumerated()), id: \.offset) { _, result in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(result.configuration.mode.label) · \(result.configuration.difficulty.label)").font(.headline)
                    Text("Punti \(result.stats.score) · Ondata \(result.wave) · Precisione \(Int(result.stats.precision * 100))%")
                    Text("\(result.configuration.weapon.label) · Colpi \(result.stats.shots) · Droni abbattuti \(result.stats.kills)").foregroundStyle(.secondary)
                    Text("Durata \(Int(result.stats.elapsed)) s · Serie migliore \(result.stats.bestStreak) · \(result.reason.label)").font(.caption).foregroundStyle(.secondary)
                }.font(.subheadline)
            }
            if !history.results.isEmpty {
                Button("Elimina cronologia", role: .destructive) { confirmClear = true }
            }
        }.navigationTitle("Cronologia")
            .confirmationDialog("Eliminare la cronologia delle partite?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Elimina", role: .destructive) { history.clear() }
            }
    }
}
