import SwiftUI
import VectorARCore

struct EquipmentScreen: View {
    @ObservedObject private var preferences = GamePreferences.shared
    @ObservedObject private var store = TuningStore.shared
    var body: some View {
        List {
            Text("Parti con \(preferences.selectedWeapon.label). In partita puoi passare all’altra arma.")
                .font(.subheadline)
            section(primary: false)
            section(primary: true)
        }.navigationTitle("Equipaggiamento")
    }

    private func section(primary: Bool) -> some View {
        Section(primary ? "Primaria" : "Secondaria") {
            ForEach(WeaponKind.allCases.filter { $0.primary == primary }, id: \.self) { kind in
                let spec = store.tuning.spec(kind)
                let selected = kind == (primary ? preferences.primary : preferences.secondary)
                Button { preferences.selectedWeapon = kind } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(kind.label).font(.headline)
                            Text("\(Int(spec.rpm.rounded())) colpi/min · \(spec.magazineCapacity)\(spec.chamber ? "+1" : "") colpi · \(Int(spec.damage)) danni")
                                .font(.caption.bold()).foregroundStyle(.cyan)
                            Text("Ricarica \(spec.tacticalReload, specifier: "%.1f") / \(spec.reloadDuration, specifier: "%.1f") s · Rinculo \(spec.recoil, specifier: "%.2f")°")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.cyan) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("equipment." + kind.rawValue)
            }
        }
    }
}
