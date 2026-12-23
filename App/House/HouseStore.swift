import ARKit
import Foundation
import VectorARCore
import simd

/// La casa salvata: mappa di ARKit per ritrovarsi, mesh per muri e pavimento, ingressi e casse.
/// Resta sul telefono e fuori dai backup: e' la pianta di casa di qualcuno.
struct HouseRecord: Codable, Sendable {
    var floor: Float
    var area: Float
    var walls: [FloorPlan.Wall]
    var gates: [GhostGate]
    var crates: [GhostCrate]
    let mesh: Data
    let map: Data

    private static var directory: URL { URL.applicationSupportDirectory.appending(path: "Casa", directoryHint: .isDirectory) }
    /// Due file: ingressi e casse cambiano spesso, mappa e mesh pesano decine di megabyte.
    private static var file: URL { directory.appending(path: "casa.plist") }
    private static var layoutFile: URL { directory.appending(path: "disposizione.plist") }

    static var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    struct Layout: Codable, Sendable {
        var gates: [GhostGate]
        var crates: [GhostCrate]
    }

    func save() throws {
        do {
            var folder = Self.directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try Self.write(self, to: Self.file)
            try Self.write(Layout(gates: gates, crates: crates), to: Self.layoutFile)
        } catch { throw ScanStorageError.writeFailed }
    }

    static func save(_ layout: Layout) throws {
        guard exists else { return }
        try write(layout, to: layoutFile)
    }

    private static func write(_ value: some Encodable, to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(value).write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func read() throws -> (record: HouseRecord, mesh: HouseMesh) {
        guard let data = try? Data(contentsOf: file),
              var record = try? PropertyListDecoder().decode(HouseRecord.self, from: data),
              let mesh = HouseMesh(data: record.mesh), !mesh.isEmpty, record.floor.isFinite else { throw ScanStorageError.invalid }
        if let data = try? Data(contentsOf: layoutFile), let layout = try? PropertyListDecoder().decode(Layout.self, from: data) {
            record.gates = layout.gates
            record.crates = layout.crates
        }
        record.gates = record.gates.filter(\.isValid)
        record.crates = record.crates.filter { simd_length($0.position).isFinite && $0.yaw.isFinite }
        return (record, mesh)
    }

    static func delete() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do { try FileManager.default.removeItem(at: directory) } catch { throw ScanStorageError.deleteFailed }
    }
}
