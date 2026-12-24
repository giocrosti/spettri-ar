import SwiftUI
import UIKit
import VectorARCore
import simd

/// Le mappe salvate: a sinistra l'elenco, a destra la pianta di quella scelta. Ingressi e casse si
/// correggono anche da qui; per aggiungerne bisogna esserci, col telefono che si riconosce nella stanza.
struct MapsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var maps: [HouseInfo] = []
    @State private var chosen: UUID?
    @State private var plan: Plan?
    @State private var broken = false
    @State private var editing = false
    @State private var selected: Int?
    @State private var renaming = false
    @State private var name = ""
    @State private var confirmDelete = false
    private let ice = Color(red: 0.72, green: 0.90, blue: 1)

    private struct Plan {
        let id: UUID
        let sketch: MapSketch?
        let image: UIImage?
        var layout: HouseRecord.Layout
    }

    private var current: HouseInfo? { maps.first { $0.id == chosen } }
    private var ready: Plan? { plan.flatMap { $0.id == chosen ? $0 : nil } }

    var body: some View {
        ZStack {
            Theme.night.ignoresSafeArea()
            HStack(alignment: .top, spacing: 22) {
                left.frame(width: 320)
                if let current { detail(current) } else { empty }
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .foregroundStyle(.white)
        .navigationBarBackButtonHidden().toolbar(.hidden, for: .navigationBar).statusBarHidden()
        .onAppear(perform: refresh)
        // Giocando si possono aggiungere ingressi: tornando la pianta va riletta.
        .onDisappear { plan = nil }
        .task(id: chosen) { await open() }
        .alert(tr("Nome della mappa", "Map name"), isPresented: $renaming) {
            TextField(tr("Nome", "Name"), text: $name).accessibilityIdentifier("map.name.field")
            Button(tr("Annulla", "Cancel"), role: .cancel) {}
            Button(tr("Salva", "Save")) {
                if let chosen { HouseRecord.rename(chosen, to: name) }
                refresh()
            }
        }
        .confirmationDialog(tr("Eliminare “\(current?.name ?? "")” da questo iPhone? Non si può annullare.", "Delete “\(current?.name ?? "")” from this iPhone? This can’t be undone."), isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button(tr("Elimina", "Delete"), role: .destructive) {
                if let chosen { try? HouseRecord.delete(chosen) }
                chosen = nil
                refresh()
            }
            Button(tr("Annulla", "Cancel"), role: .cancel) {}
        }
    }

    private func refresh() {
        maps = HouseRecord.list()
        if current == nil { chosen = maps.first?.id }
    }

    /// Leggere decine di megabyte e ricavarne la pianta non e' lavoro da filo principale.
    private func open() async {
        broken = false
        editing = false
        selected = nil
        guard let id = chosen, plan?.id != id else { return }
        let made = await Task.detached(priority: .userInitiated) { () -> (sketch: MapSketch?, layout: HouseRecord.Layout)? in
            guard let saved = try? HouseRecord.read(id) else { return nil }
            let floor = FloorPlan(mesh: saved.mesh, floor: saved.record.floor, walls: saved.record.walls)
            return (MapSketch(plan: floor, longest: 300), HouseRecord.Layout(gates: saved.record.gates, crates: saved.record.crates))
        }.value
        guard chosen == id, !Task.isCancelled else { return }
        guard let made else { broken = true; return }
        plan = Plan(id: id, sketch: made.sketch, image: made.sketch.flatMap(MapFeed.draw), layout: made.layout)
    }

    // MARK: - Elenco

    private var left: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button { if editing { editing = false; selected = nil } else { dismiss() } } label: {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel(tr("Indietro", "Back")).accessibilityIdentifier("maps.back")
                Text(editing ? tr("Ingressi e casse", "Entrances and crates") : tr("Le mie mappe", "My maps")).font(.title2.weight(.bold))
            }
            if editing, let ready {
                LayoutEditor(layout: ready.layout, selected: selected, select: { selected = $0 },
                             replace: { index, gate in change { if $0.gates.indices.contains(index), gate.isValid { $0.gates[index] = gate } } },
                             removeGate: { index in
                                 selected = nil
                                 change { if $0.gates.indices.contains(index) { $0.gates.remove(at: index) } }
                             },
                             removeCrate: { index in change { if $0.crates.indices.contains(index) { $0.crates.remove(at: index) } } })
            } else {
                ScrollView {
                    VStack(spacing: 8) { ForEach(Array(maps.enumerated()), id: \.element.id) { index, map in row(map, index) } }
                }.scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func row(_ map: HouseInfo, _ index: Int) -> some View {
        Button { chosen = map.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(map.name).font(.headline).lineLimit(1)
                Text(summary(map)).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.white.opacity(map.id == chosen ? 0.2 : 0.07), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(map.id == chosen ? ice : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(map.name)
        .accessibilityValue(summary(map)).accessibilityAddTraits(.isButton).accessibilityIdentifier("map.\(index)")
    }

    private func summary(_ map: HouseInfo) -> String {
        "\(Int(map.area.rounded())) m² · \(map.gates) \(map.gates == 1 ? tr("ingresso", "entrance") : tr("ingressi", "entrances")) · \(map.crates) \(map.crates == 1 ? tr("cassa", "crate") : tr("casse", "crates"))"
    }

    private func change(_ edit: (inout HouseRecord.Layout) -> Void) {
        guard var next = ready else { return }
        edit(&next.layout)
        guard next.layout != plan?.layout else { return }
        plan = next
        HouseRecord.save(next.layout, id: next.id)
        // I conteggi dell'elenco escono da quel che si e' appena scritto.
        if let place = maps.firstIndex(where: { $0.id == next.id }) {
            maps[place].gates = next.layout.gates.count
            maps[place].crates = next.layout.crates.count
        }
    }

    // MARK: - Dettaglio

    private var empty: some View {
        Text(tr("Nessuna mappa salvata. Mappa una stanza o la casa, poi tocca Salva mappa.", "No saved maps. Map a room or your home, then tap Save map."))
            .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func detail(_ map: HouseInfo) -> some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.05))
                if broken {
                    Text(tr("Questa mappa non si legge più: eliminala e mappa di nuovo.", "This map can’t be read any more: delete it and map again.")).multilineTextAlignment(.center).padding()
                } else if let ready {
                    if let image = ready.image, let sketch = ready.sketch {
                        Image(uiImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
                            .overlay { Canvas { context, box in draw(ready.layout, sketch, context, box) } }
                            .padding(12)
                            .accessibilityElement().accessibilityLabel(tr("Pianta di \(map.name)", "Plan of \(map.name)")).accessibilityIdentifier("map.plan")
                    } else {
                        Text(tr("Pianta non disponibile.", "Plan not available.")).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView().controlSize(.large).tint(.white)
                }
            }
            if editing {
                Text(tr("Per aggiungere ingressi o casse gioca la mappa e tocca Ingresso o Cassa.", "To add entrances or crates, play the map and tap Entrance or Crate."))
                    .font(.footnote).foregroundStyle(.white.opacity(0.7))
            } else {
                HStack(spacing: 9) {
                    NavigationLink { GhostTrialScreen(virtual: false, saved: map) } label: { label(tr("Gioca", "Play"), "play.fill", main: true) }
                        .disabled(broken).accessibilityIdentifier("map.play")
                    Button { editing = true } label: { label(tr("Modifica", "Edit"), "slider.horizontal.3") }
                        .disabled(ready == nil).accessibilityIdentifier("map.edit")
                    Button { name = map.name; renaming = true } label: { label(tr("Rinomina", "Rename"), "pencil") }.accessibilityIdentifier("map.rename")
                    Button { confirmDelete = true } label: {
                        Image(systemName: "trash").font(.headline).foregroundStyle(.red).frame(width: 48, height: 46)
                            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }.accessibilityLabel(tr("Elimina la mappa", "Delete the map")).accessibilityIdentifier("map.delete")
                }.buttonStyle(.plain)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func label(_ title: String, _ icon: String, main: Bool = false) -> some View {
        Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(.white)
            .background(main ? Theme.red : .white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Ingressi come tratti rossi numerati, casse gialle: gli stessi numeri dell'elenco.
    private func draw(_ layout: HouseRecord.Layout, _ sketch: MapSketch, _ context: GraphicsContext, _ box: CGSize) {
        func point(_ place: SIMD3<Float>) -> CGPoint {
            let unit = sketch.place(place)
            return CGPoint(x: CGFloat(unit.x) * box.width, y: CGFloat(unit.y) * box.height)
        }
        for crate in layout.crates {
            let center = point(crate.position)
            context.fill(Path(CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(.yellow))
        }
        for (index, gate) in layout.gates.enumerated() {
            let side = SIMD3<Float>(gate.normal.z, 0, -gate.normal.x) * (gate.width / 2)
            var line = Path()
            line.move(to: point(gate.center - side))
            line.addLine(to: point(gate.center + side))
            let bright = selected == index
            context.stroke(line, with: .color(bright ? .red : Color(red: 0.72, green: 0.03, blue: 0.05)),
                           style: StrokeStyle(lineWidth: bright ? 8 : 5, lineCap: .round))
            // Il numero dentro la stanza: sul bordo della pianta verrebbe tagliato.
            let spot = point(gate.center + gate.normal * 0.35)
            context.draw(Text("\(index + 1)").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white), at: spot)
        }
    }
}
