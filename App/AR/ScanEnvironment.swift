import ARKit
import Foundation
import simd

struct ScanBarrier: Codable, Sendable {
    static let size = SIMD3<Float>(1.2, 2, 0.08)
    let position: SIMD3<Float>
    let yaw: Float

    init?(camera: simd_float4x4) {
        let back = camera.columns.2
        let direction = SIMD3<Float>(-back.x, 0, -back.z)
        guard simd_length_squared(direction) > 0.01 else { return nil }
        let center = camera.columns.3
        position = SIMD3(center.x, center.y - 0.45, center.z) + simd_normalize(direction)
        yaw = atan2(back.x, back.z)
    }
}

enum ScanStorageError: LocalizedError {
    case unavailable, invalid, writeFailed, deleteFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Attendi una mappatura stabile prima di continuare."
        case .invalid: "Mappa non disponibile o incompatibile. Esegui una nuova scansione."
        case .writeFailed: "Impossibile salvare la mappa sull’iPhone."
        case .deleteFailed: "Impossibile eliminare la mappa dall’iPhone."
        }
    }
}

/// One private map, separate from the shareable diagnostics. No image or snapshot anchor.
struct ScanEnvironment: Codable, Sendable {
    let radius: Float
    let barriers: [ScanBarrier]
    let mapData: Data

    private static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Scan", directoryHint: .isDirectory)
    }

    private static var file: URL { directory.appending(path: "environment.plist") }
    static var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    @MainActor static func capture(session: ARSession) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            session.getCurrentWorldMap { map, _ in
                guard let map else {
                    continuation.resume(throwing: ScanStorageError.unavailable)
                    return
                }
                // Keep only ARKit's spatial reference. Anchors and geometry must be detected again.
                map.anchors = []
                do {
                    let data = try NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true)
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: ScanStorageError.writeFailed)
                }
            }
        }
    }

    func save() throws {
        do {
            var folder = Self.directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(self).write(to: Self.file, options: [.atomic, .completeFileProtection])
        } catch { throw ScanStorageError.writeFailed }
    }

    static func read() throws -> ScanEnvironment {
        guard let data = try? Data(contentsOf: file),
              let saved = try? PropertyListDecoder().decode(Self.self, from: data),
              (1.5...10).contains(saved.radius),
              saved.barriers.allSatisfy({ $0.yaw.isFinite && simd_length($0.position).isFinite })
        else { throw ScanStorageError.invalid }
        return saved
    }

    static func delete() throws {
        guard exists else { return }
        do { try FileManager.default.removeItem(at: file) }
        catch { throw ScanStorageError.deleteFailed }
    }
}
