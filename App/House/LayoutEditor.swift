import SwiftUI
import VectorARCore

/// Ingressi e casse di una mappa: misure, tipo ed eliminazione. La stessa vista serve sul posto, dove il
/// vano acceso cambia sotto gli occhi, e dal menu, lontano da casa.
struct LayoutEditor: View {
    let layout: HouseRecord.Layout
    let selected: Int?
    var closed: Set<Int> = []
    let select: (Int?) -> Void
    let replace: (Int, GhostGate) -> Void
    let removeGate: (Int) -> Void
    let removeCrate: (Int) -> Void
    /// Porta un bordo alla quota del mirino; assente dove non c'e' un mirino.
    var aim: ((Int, Bool) -> Void)?
    private let ice = Color(red: 0.72, green: 0.90, blue: 1)

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                ForEach(Array(layout.gates.enumerated()), id: \.offset) { index, gate in
                    row(title: "\(index + 1) · \(gate.kind == .door ? tr("Porta", "Door") : tr("Finestra", "Window"))",
                        detail: closed.contains(index) ? tr("grigio: da qui non si arriva", "grey: no way in from here") : size(gate),
                        icon: gate.kind == .door ? "door.left.hand.open" : "window.vertical.open",
                        chosen: selected == index, id: "gate.\(index)",
                        tap: { select(selected == index ? nil : index) }, remove: { removeGate(index) })
                    if selected == index { shape(index, gate) }
                }
                ForEach(Array(layout.crates.enumerated()), id: \.offset) { index, _ in
                    row(title: tr("Cassa \(index + 1)", "Crate \(index + 1)"), detail: nil, icon: "shippingbox.fill", chosen: false, id: "crate.\(index)",
                        tap: nil, remove: { removeCrate(index) })
                }
                if layout.gates.isEmpty && layout.crates.isEmpty {
                    Text(tr("Nessun ingresso e nessuna cassa.", "No entrances and no crates.")).font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 20)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func size(_ gate: GhostGate) -> String {
        func centimetres(_ value: Float) -> Int { Int((value * 100).rounded()) }
        return "\(centimetres(gate.width)) × \(centimetres(gate.height)) cm"
    }

    private func row(title: String, detail: String?, icon: String, chosen: Bool, id: String,
                     tap: (() -> Void)?, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button { tap?() } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon).frame(width: 24).foregroundStyle(chosen ? .red : .white.opacity(0.8))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.subheadline.weight(.semibold))
                        if let detail { Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7)) }
                    }
                    Spacer(minLength: 0)
                    if tap != nil { Image(systemName: chosen ? "chevron.up" : "chevron.down").font(.caption) }
                }
                .padding(.horizontal, 11).frame(minHeight: 46)
                .background(.white.opacity(chosen ? 0.2 : 0.09), in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).allowsHitTesting(tap != nil)
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(detail ?? "")
            .accessibilityAddTraits(.isButton).accessibilityIdentifier(id)
            Button(action: remove) {
                Image(systemName: "trash").font(.subheadline.weight(.semibold)).frame(width: 46, height: 46)
                    .foregroundStyle(.red).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
            }.buttonStyle(.plain).accessibilityLabel(tr("Elimina \(title)", "Delete \(title)")).accessibilityIdentifier("\(id).delete")
        }
    }

    private func shape(_ index: Int, _ gate: GhostGate) -> some View {
        VStack(spacing: 8) {
            Picker(tr("Tipo di ingresso", "Entrance type"), selection: Binding(get: { gate.kind }, set: { replace(index, gate.changed(to: $0)) })) {
                Text(tr("Porta", "Door")).tag(GhostGate.Kind.door)
                Text(tr("Finestra", "Window")).tag(GhostGate.Kind.window)
            }.pickerStyle(.segmented)
            measure(tr("Altezza", "Height"), gate.height, id: "gate.height", aim: hook(index, top: true)) {
                replace(index, gate.shaped(bottom: gate.bottom, height: gate.height + $0))
            }
            if gate.kind == .window {
                measure(tr("Da terra", "Off the floor"), gate.bottom, id: "gate.bottom", aim: hook(index, top: false)) {
                    replace(index, gate.shaped(bottom: gate.bottom + $0, height: gate.height))
                }
            }
        }
        .padding(10).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
    }

    private func hook(_ index: Int, top: Bool) -> (() -> Void)? {
        guard let aim else { return nil }
        return { aim(index, top) }
    }

    private func measure(_ title: String, _ value: Float, id: String, aim: (() -> Void)?,
                         change: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            step("minus", tr("Riduci \(title)", "Decrease \(title)"), id: "\(id).less") { change(-0.05) }
            Text("\(Int((value * 100).rounded())) cm").font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: 60).accessibilityIdentifier(id)
            step("plus", tr("Aumenta \(title)", "Increase \(title)"), id: "\(id).more") { change(0.05) }
            if let aim {
                Button(action: aim) {
                    Image(systemName: "scope").frame(width: 40, height: 40).foregroundStyle(.black)
                        .background(ice, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityLabel(tr("\(title) dal mirino", "\(title) from the crosshair")).accessibilityIdentifier("\(id).aim")
            }
        }
    }

    private func step(_ icon: String, _ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.subheadline.weight(.bold)).frame(width: 40, height: 40)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled)
        .accessibilityLabel(title).accessibilityIdentifier(id)
    }
}
