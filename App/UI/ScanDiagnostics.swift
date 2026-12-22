import SwiftUI

struct ScanDiagnostics: View {
    @ObservedObject var controller: ScanController
    @State private var exportURL: URL?
    @State private var exportError: String?
    var body: some View {
        NavigationStack {
            List {
                DebugOptionsSection()
                Section("Prestazioni") {
                    LabeledContent("FPS AR", value: controller.snapshot.fps.formatted(.number.precision(.fractionLength(1))))
                    LabeledContent("FPS acquisizione", value: "\(controller.snapshot.captureFPS)")
                    LabeledContent("FPS obiettivo", value: "\(controller.snapshot.preferredFPS)")
                    LabeledContent("Profilo", value: controller.snapshot.profile)
                    LabeledContent("Tempo frame", value: "\(controller.snapshot.frameTimeMS.formatted(.number.precision(.fractionLength(1)))) ms")
                    LabeledContent("Ancore", value: "\(controller.snapshot.anchorCount)")
                    LabeledContent("Triangoli", value: "\(controller.snapshot.triangleCount)")
                    LabeledContent("Stato termico", value: controller.snapshot.thermalState)
                    LabeledContent("Tracking", value: controller.snapshot.tracking)
                }
                Section("Capacità") {
                    ForEach(controller.snapshot.capabilities, id: \.self) { Text($0) }
                    if !controller.snapshot.hardwareSupported { Text("Hardware non supportato").foregroundStyle(.orange) }
                }
                Section("Ricostruzione") {
                    LabeledContent("Voxel liberi", value: "\(controller.snapshot.freeCells)")
                    LabeledContent("Voxel occupati", value: "\(controller.snapshot.occupiedCells)")
                    LabeledContent("Voxel sconosciuti", value: "\(max(0, controller.snapshot.totalCells - controller.snapshot.freeCells - controller.snapshot.occupiedCells))")
                    LabeledContent("Barriere virtuali", value: "\(controller.snapshot.barrierCount)")
                    LabeledContent("Geometria aggiornata", value: controller.snapshot.geometryFresh ? "Sì" : "In attesa")
                    if !controller.snapshot.unobservedSectors.isEmpty {
                        Text("Da esplorare: \(controller.snapshot.unobservedSectors.joined(separator: ", "))")
                    }
                }
                if let error = controller.snapshot.errorMessage { Section("Errore") { Text(error) } }
                Section("Esportazione") {
                    Button("Prepara diagnostica JSON") {
                        do { exportURL = try controller.exportDiagnostics(); exportError = nil }
                        catch { exportError = error.localizedDescription }
                    }
                    if let exportURL { ShareLink(item: exportURL) { Label("Condividi JSON", systemImage: "square.and.arrow.up") } }
                    if let exportError { Text(exportError).foregroundStyle(.red) }
                }
            }.navigationTitle("Diagnostica")
        }.presentationDetents([.medium, .large])
    }
}
