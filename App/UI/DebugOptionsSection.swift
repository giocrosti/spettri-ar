import SwiftUI

struct DebugOptionsSection: View {
    @ObservedObject private var preferences = GamePreferences.shared
    var body: some View {
        Section("Visualizzazioni diagnostiche") {
            Toggle("Mesh in partita", isOn: $preferences.debugOptions.mesh)
            Toggle("Normali", isOn: $preferences.debugOptions.normals)
            Toggle("Collisioni", isOn: $preferences.debugOptions.colliders)
            Toggle("Voxel", isOn: $preferences.debugOptions.voxels)
            Toggle("Spazio navigabile", isOn: $preferences.debugOptions.navigable)
            Toggle("Raggi di tiro", isOn: $preferences.debugOptions.shotRays)
            Toggle("Percorsi", isOn: $preferences.debugOptions.paths)
            Toggle("Impatti e arresti", isOn: $preferences.debugOptions.impacts)
            Toggle("Stati IA", isOn: $preferences.debugOptions.aiStates)
            Toggle("Distanza libera verificata", isOn: $preferences.debugOptions.obstacleDistance)
        }
        Section("Metriche sovrapposte") {
            Toggle("FPS", isOn: $preferences.debugOptions.fps)
            Toggle("Tempo frame", isOn: $preferences.debugOptions.frameTime)
            Toggle("Numero ancore", isOn: $preferences.debugOptions.anchorCount)
            Toggle("Numero triangoli", isOn: $preferences.debugOptions.triangleCount)
            Toggle("Stato termico", isOn: $preferences.debugOptions.thermal)
            Toggle("Tracking", isOn: $preferences.debugOptions.tracking)
        }
    }
}
