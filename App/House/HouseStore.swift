import ARKit
import Foundation
import VectorARCore
import simd

/// Quel che serve per mostrare una mappa nell'elenco senza aprirne i megabyte.
struct HouseInfo: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var area: Float
    var saved: Date
    var used: Date
    /// Contati dalla disposizione, che cambia per conto suo.
    var gates = 0
    var crates = 0

    private enum CodingKeys: String, CodingKey { case id, name, area, saved, used }
}

/// Una casa salvata: mappa di ARKit per ritrovarsi, mesh per muri e pavimento, ingressi e casse.
/// Resta sul telefono e fuori dai backup: e' la pianta di casa di qualcuno.
struct HouseRecord: Codable, Sendable {
    var floor: Float
    var area: Float
    var walls: [FloorPlan.Wall]
    var gates: [GhostGate]
    var crates: [GhostCrate]
    let mesh: Data
    let map: Data

    struct Layout: Codable, Equatable, Sendable {
        var gates: [GhostGate] = []
        var crates: [GhostCrate] = []

        /// Un salvataggio rovinato non deve portare in partita numeri senza senso.
        var sound: Layout {
            Layout(gates: gates.filter(\.isValid), crates: crates.filter { simd_length($0.position).isFinite && $0.yaw.isFinite })
        }
    }

    static let nameLimit = 28

    /// Ogni mappa ha la sua cartella con tre file: ingressi, casse e nome cambiano spesso, mappa e mesh pesano decine di megabyte.
    private static var root: URL { URL.applicationSupportDirectory.appending(path: "Mappe", directoryHint: .isDirectory) }
    /// Dove stava l'unica casa salvabile fino alla 0.9.0.
    private static var legacy: URL { URL.applicationSupportDirectory.appending(path: "Casa", directoryHint: .isDirectory) }
    private static func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private static func file(_ id: UUID) -> URL { folder(id).appending(path: "casa.plist") }
    private static func layoutFile(_ id: UUID) -> URL { folder(id).appending(path: "disposizione.plist") }
    private static func infoFile(_ id: UUID) -> URL { folder(id).appending(path: "scheda.plist") }

    /// Le scritture leggere vanno in fila: due tocchi ravvicinati devono finire sul disco nell'ordine in cui sono arrivati.
    private static let queue = DispatchQueue(label: "it.spettriar.mappe", qos: .userInitiated)

    // MARK: - Elenco

    /// Le mappe salvate, dall'ultima usata. Aspetta le scritture in corso.
    static func list() -> [HouseInfo] {
        queue.sync { () -> [HouseInfo] in
            adoptLegacy()
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            return names.compactMap { UUID(uuidString: $0).flatMap(card) }.sorted { $0.used > $1.used }
        }
    }

    private static func card(_ id: UUID) -> HouseInfo? {
        guard FileManager.default.fileExists(atPath: file(id).path) else { return nil }
        var result: HouseInfo
        if let data = try? Data(contentsOf: infoFile(id)), let known = try? PropertyListDecoder().decode(HouseInfo.self, from: data) {
            result = known
        } else {
            // Una casa della 0.9.0, o una scheda rovinata: si ricostruisce, una volta sola.
            let record = (try? Data(contentsOf: file(id))).flatMap { try? PropertyListDecoder().decode(HouseRecord.self, from: $0) }
            result = HouseInfo(id: id, name: tr("Casa", "Home"), area: record?.area ?? 0, saved: .now, used: .now)
            try? write(result, to: infoFile(id))
        }
        let layout = arrangement(id)
        result.gates = layout?.gates.count ?? 0
        result.crates = layout?.crates.count ?? 0
        return result
    }

    private static func arrangement(_ id: UUID) -> Layout? {
        (try? Data(contentsOf: layoutFile(id))).flatMap { try? PropertyListDecoder().decode(Layout.self, from: $0) }?.sound
    }

    private static func adoptLegacy() {
        guard FileManager.default.fileExists(atPath: legacy.appending(path: "casa.plist").path) else { return }
        // Si sposta soltanto: se qualcosa va storto la casa resta dov'era e si riprova la volta dopo.
        guard (try? prepareRoot()) != nil else { return }
        try? FileManager.default.moveItem(at: legacy, to: folder(UUID()))
    }

    private static func prepareRoot() throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Un nome libero da proporre.
    static func freeName() -> String {
        let taken = Set(list().map(\.name))
        guard taken.contains(tr("Casa", "Home")) else { return tr("Casa", "Home") }
        return (2...).lazy.map { tr("Mappa \($0)", "Map \($0)") }.first { !taken.contains($0) } ?? tr("Mappa", "Map")
    }

    private static func tidy(_ name: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nameLimit)
        return clean.isEmpty ? tr("Casa", "Home") : String(clean)
    }

    // MARK: - Scrittura

    /// Senza `id` nasce una mappa nuova; con `id` si aggiorna quella, che tiene il suo nome.
    func save(id: UUID?, name: String) throws -> HouseInfo {
        try Self.queue.sync { () throws -> HouseInfo in
            do {
                try Self.prepareRoot()
                let known = id.flatMap(Self.card)
                let place = id ?? UUID()
                try FileManager.default.createDirectory(at: Self.folder(place), withIntermediateDirectories: true)
                let info = HouseInfo(id: place, name: known?.name ?? Self.tidy(name), area: area, saved: .now, used: .now,
                                     gates: gates.count, crates: crates.count)
                try Self.write(Layout(gates: gates, crates: crates), to: Self.layoutFile(place))
                try Self.write(info, to: Self.infoFile(place))
                // Per ultimo il file grande: senza, la cartella non conta come mappa.
                try Self.write(self, to: Self.file(place))
                return info
            } catch {
                if id == nil { Self.sweep() }
                throw ScanStorageError.writeFailed
            }
        }
    }

    /// Toglie le cartelle rimaste a meta', per esempio a memoria piena.
    private static func sweep() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] {
            guard let id = UUID(uuidString: name), !FileManager.default.fileExists(atPath: file(id).path) else { continue }
            try? FileManager.default.removeItem(at: folder(id))
        }
    }

    static func save(_ layout: Layout, id: UUID) {
        queue.async {
            guard FileManager.default.fileExists(atPath: file(id).path) else { return }
            try? write(layout, to: layoutFile(id))
        }
    }

    static func rename(_ id: UUID, to name: String) { change(id) { $0.name = tidy(name) } }
    static func touch(_ id: UUID) { change(id) { $0.used = .now } }

    private static func change(_ id: UUID, _ edit: @escaping @Sendable (inout HouseInfo) -> Void) {
        queue.async {
            guard var info = card(id) else { return }
            edit(&info)
            try? write(info, to: infoFile(id))
        }
    }

    private static func write(_ value: some Encodable, to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(value).write(to: url, options: [.atomic, .completeFileProtection])
    }

    // MARK: - Lettura

    static func read(_ id: UUID) throws -> (record: HouseRecord, mesh: HouseMesh) {
        try queue.sync { () throws -> (record: HouseRecord, mesh: HouseMesh) in
            guard let data = try? Data(contentsOf: file(id)),
                  var record = try? PropertyListDecoder().decode(HouseRecord.self, from: data),
                  let mesh = HouseMesh(data: record.mesh), !mesh.isEmpty, record.floor.isFinite else { throw ScanStorageError.invalid }
            let layout = arrangement(id) ?? Layout(gates: record.gates, crates: record.crates).sound
            record.gates = layout.gates
            record.crates = layout.crates
            return (record, mesh)
        }
    }

    static func delete(_ id: UUID) throws {
        try queue.sync { () throws -> Void in
            guard FileManager.default.fileExists(atPath: folder(id).path) else { return }
            do { try FileManager.default.removeItem(at: folder(id)) } catch { throw ScanStorageError.deleteFailed }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Due mappe finte: senza LiDAR il simulatore non ne puo' salvare di vere, e l'elenco va provato lo stesso.
    @MainActor static func makeSamples() {
        for info in list() { try? delete(info.id) }
        let floor = VirtualRoom.floorY
        let mesh = HouseMesh(chunks: VirtualRoom.chunks)
        let gates = [GhostGate(kind: .door, first: [-0.5, floor + 1.2, -2.6], second: [0.5, floor + 1.2, -2.6], viewer: [0, 0, 1.6], floor: floor),
                     GhostGate(kind: .window, first: [-2.9, floor + 1.5, 0.5], second: [-2.9, floor + 1.5, -0.5], viewer: [0, 0, 1.6], floor: floor)]
        let record = HouseRecord(floor: floor, area: FloorPlan(mesh: mesh, floor: floor).freeArea, walls: [], gates: gates.compactMap { $0 },
                                 crates: [GhostCrate(position: [1.15, floor, 0.9], yaw: -0.9)], mesh: mesh.encoded(), map: Data())
        for name in [tr("Casa al mare", "Beach house"), tr("Casa", "Home")] { _ = try? record.save(id: nil, name: name) }
    }
    #endif
}
