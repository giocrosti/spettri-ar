import SwiftUI
import VectorARCore

struct HomeView: View {
    private let graphite = Color(red: 0.035, green: 0.055, blue: 0.075)
    @State private var previewActive = true

    var body: some View {
        NavigationStack {
            ZStack {
                graphite.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(ProjectIdentity.displayName)
                                    .font(.system(size: 36, weight: .heavy, design: .monospaced))
                                    .tracking(2)
                                Text("Laser tag in realtà aumentata")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "scope").font(.system(size: 35, weight: .light)).foregroundStyle(.cyan)
                                .accessibilityHidden(true)
                        }

                        Group {
                            if previewActive { DronePreview() }
                            else { graphite }
                        }
                            .frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .overlay(alignment: .bottomLeading) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("SCOUT").font(.caption.monospaced().weight(.medium)).foregroundStyle(.cyan)
                                    Text("Drone da ricognizione").font(.caption2).foregroundStyle(.secondary)
                                }.padding(14)
                            }
                            .accessibilityLabel("Anteprima tridimensionale del drone Scout")

                        NavigationLink { ScannerScreen(configuration: MatchConfiguration(mode: .survival, weapon: GamePreferences.shared.selectedWeapon)) } label: {
                            HStack {
                                Image(systemName: "play.fill").font(.title2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Gioca").font(.title3.bold())
                                    Text("Sopravvivenza · Avvio rapido").font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.padding(18).foregroundStyle(graphite).background(.cyan, in: RoundedRectangle(cornerRadius: 15))
                        }.buttonStyle(.plain).accessibilityIdentifier("home.play")

                        VStack(spacing: 10) {
                            NavigationLink { SinglePlayerSetup() } label: { menuRow("Personalizza partita", icon: "slider.horizontal.3") }.accessibilityIdentifier("home.setup")
                            NavigationLink { EquipmentScreen() } label: { menuRow("Equipaggiamento", icon: "bolt.horizontal.circle") }.accessibilityIdentifier("home.equipment")
                            NavigationLink { MatchHistoryScreen() } label: { menuRow("Statistiche", icon: "chart.bar.xaxis") }
                            NavigationLink { SettingsScreen() } label: { menuRow("Impostazioni", icon: "slider.horizontal.3") }.accessibilityIdentifier("home.settings")
                        }.buttonStyle(.plain)

                        Label("Gioco offline", systemImage: "checkmark.shield")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: 520, alignment: .leading).padding(24)
                }.onAppear { previewActive = true }.onDisappear { previewActive = false }
            }.navigationBarHidden(true)
        }.preferredColorScheme(.dark)
    }

    private func menuRow(_ title: String, icon: String) -> some View {
        HStack(spacing: 15) {
            Image(systemName: icon).foregroundStyle(.cyan).font(.title3).frame(width: 28)
            Text(title).font(.headline).foregroundStyle(.white)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(15)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }
}
