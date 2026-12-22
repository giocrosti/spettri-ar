import SwiftUI

struct ScanControls: View {
    @ObservedObject var controller: ScanController
    @State private var status: String?
    @State private var busy = false
    @State private var confirmReset = false
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Scansione") {
                    Toggle("Mostra mesh", isOn: $controller.showMesh)
                    Button("Reimposta scansione", role: .destructive) { confirmReset = true }
                }
                Section("Arena") {
                    Text("Semilato arena: \(controller.snapshot.arenaRadius, specifier: "%.1f") m")
                    Slider(value: Binding(get: { Double(controller.snapshot.arenaRadius) }, set: { controller.setArenaRadius(Float($0)) }), in: 1.5...10, step: 0.5) { Text("Semilato arena") }
                    Text("Estendi l’arena per scansionare stanze collegate entro i confini.").font(.footnote).foregroundStyle(.secondary)
                    Button("Aggiungi barriera davanti a me") { controller.addBarrierInView() }
                    Button("Rimuovi barriere", role: .destructive) { controller.clearBarriers() }
                }
                Section("Ambiente salvato") {
                    Text("Il file geometrico resta su questo dispositivo.").font(.footnote).foregroundStyle(.secondary)
                    Button("Salva ambiente") {
                        busy = true
                        Task {
                            do { try await controller.saveEnvironment(); status = "Ambiente salvato." }
                            catch { status = error.localizedDescription }
                            busy = false
                        }
                    }.disabled(busy || !controller.snapshot.canSaveEnvironment)
                    Button("Ripristina ambiente") {
                        busy = true
                        Task {
                            do { try await controller.loadEnvironment(); status = "Ripristino avviato. Inquadra l’ambiente salvato." }
                            catch { status = error.localizedDescription }
                            busy = false
                        }
                    }.disabled(busy || !controller.snapshot.hasSavedEnvironment)
                    Button("Elimina ambiente salvato", role: .destructive) { confirmDelete = true }
                        .disabled(busy || !controller.snapshot.hasSavedEnvironment)
                    if let status { Text(status).font(.footnote) }
                }
                Section("Stati della scansione") {
                    Text("Acquisito: superficie rilevata. Incompleto: area ancora da esplorare. Non utilizzabile: area non sicura. Spazio libero noto: volume osservato senza ostacoli.")
                    Text("La mesh di debug mostra la geometria rilevata; i suoi colori non rappresentano queste categorie.").font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Controlli")
                .confirmationDialog("Reimpostare la scansione corrente?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reimposta", role: .destructive) { controller.reset() }
                }
                .confirmationDialog("Eliminare l’ambiente salvato?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Elimina", role: .destructive) {
                        do { try controller.deleteEnvironment(); status = "Ambiente eliminato." }
                        catch { status = error.localizedDescription }
                    }
                }
        }.presentationDetents([.medium, .large])
    }
}
