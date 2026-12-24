#if SVILUPPO
import SwiftUI
import VectorARCore

/// Per provare il negozio senza giocare cento partite. Fuori dalle versioni di prova non esiste.
struct DevelopmentScreen: View {
    @ObservedObject private var store = ProfileStore.shared
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Anime") {
                LabeledContent("Ne hai", value: store.profile.souls.grouped).accessibilityIdentifier("dev.souls")
                ForEach([500, 5_000, 50_000], id: \.self) { amount in
                    Button("Aggiungi \(amount.grouped)") { store.change { $0.give(amount) } }.accessibilityIdentifier("dev.give.\(amount)")
                }
                Button("Togli tutte le anime") { store.change { $0.give(-$0.souls) } }
            }
            Section("Sblocchi") {
                Button("Sblocca tutto") { store.change { $0.unlockEverything() } }.accessibilityIdentifier("dev.unlock")
                Button("Azzera tutto", role: .destructive) { confirmReset = true }.accessibilityIdentifier("dev.reset")
            }
        }
        .navigationTitle("Sviluppo")
        .confirmationDialog("Azzerare anime, sblocchi, record e obiettivi? Le mappe restano.", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Azzera", role: .destructive) { store.reset() }
            Button("Annulla", role: .cancel) {}
        }
    }
}
#endif
