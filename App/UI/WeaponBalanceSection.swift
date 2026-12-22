import SwiftUI
import VectorARCore

struct WeaponBalanceSection: View {
    let tuning: GameplayTuning

    var body: some View {
        Section("Colpi necessari · Normale, ondata 1") {
            ScrollView(.horizontal) {
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text("Arma").gridColumnAlignment(.leading)
                        ForEach(DroneKind.allCases, id: \.self) { Text($0.label) }
                    }.font(.caption.bold()).foregroundStyle(.cyan)
                    ForEach(WeaponKind.allCases, id: \.self) { weapon in
                        GridRow {
                            Text(weapon.label)
                            ForEach(DroneKind.allCases, id: \.self) { drone in
                                Text("\(tuning.hitsToKill(drone, with: weapon))")
                            }
                        }
                    }
                }.font(.caption.monospacedDigit())
            }
            Text("Danno pieno, scudo incluso, senza bonus o boss.").font(.caption)
        }
    }
}
