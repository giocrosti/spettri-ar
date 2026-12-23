import Foundation
import RealityKit
import UIKit
import VectorARCore
import simd
import os

/// Una mano guantata. Tutte le forme hanno gli stessi vertici, quindi passare dall'una
/// all'altra e' una media: niente scheletro, e fuori dalla ricarica non si calcola nulla.
@MainActor
final class HandModel {
    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
    }

    private struct Source {
        let indices: [UInt32]
        let parts: [Range<Int>]
        let shapes: [[Vertex]]
    }

    private static let logger = Logger(subsystem: "it.vectorar.game", category: "Hands")
    private static var source: Source?
    private static var places: [String: [String: [Float]]]?

    private struct Sheet {
        let mesh: LowLevelMesh
        let span: Range<Int>
    }

    let entity = Entity()
    private let sheets: [Sheet]
    private let indices: [UInt32]
    private let parts: [Range<Int>]
    private let shapes: [[Vertex]]
    private var vertices: [Vertex]
    private var shown: ReloadMotion.Hand?

    init?(left: Bool) {
        guard let source = Self.load() else { return nil }
        var indices = source.indices
        var shapes = source.shapes
        if left {
            // La sinistra e' la destra allo specchio: anche il verso delle facce va girato.
            for index in stride(from: 0, to: indices.count, by: 3) { indices.swapAt(index + 1, index + 2) }
            shapes = shapes.map { shape in
                shape.map { Vertex(position: $0.position * [-1, 1, 1], normal: $0.normal * [-1, 1, 1]) }
            }
        }
        self.indices = indices
        self.shapes = shapes
        parts = source.parts
        vertices = shapes[0]

        // Una mesh per materiale: i vertici di ogni parte sono contigui nel file.
        var sheets: [Sheet] = []
        for (range, material) in zip(parts, Self.materials) {
            let slice = indices[range]
            guard let low = slice.min(), let high = slice.max() else { continue }
            let span = Int(low)..<(Int(high) + 1)
            guard let mesh = try? Self.makeMesh(vertices: span.count, indices: slice.map { $0 - low }),
                  let resource = try? MeshResource(from: mesh) else { return nil }
            // Largo quanto serve a ogni forma: ricalcolarlo a ogni piega non cambierebbe niente.
            var bounds = BoundingBox()
            for shape in shapes { for vertex in shape[span] { bounds.formUnion(vertex.position) } }
            mesh.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: slice.count, topology: .triangle,
                                                     materialIndex: 0, bounds: bounds)])
            let piece = ModelEntity()
            // Il disegno di controllo della CI salta questo nome e prende i triangoli veri.
            piece.name = "ghostSurface"
            piece.model = ModelComponent(mesh: resource, materials: [material])
            entity.addChild(piece)
            sheets.append(Sheet(mesh: mesh, span: span))
        }
        self.sheets = sheets
        upload()
    }

    private static func makeMesh(vertices: Int, indices: [UInt32]) throws -> LowLevelMesh {
        var layout = LowLevelMesh.Descriptor()
        layout.vertexCapacity = vertices
        layout.vertexAttributes = [.init(semantic: .position, format: .float3, offset: 0),
                                   .init(semantic: .normal, format: .float3, offset: 16)]
        layout.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        layout.indexCapacity = indices.count
        layout.indexType = .uint32
        let mesh = try LowLevelMesh(descriptor: layout)
        mesh.withUnsafeMutableIndices { raw in indices.withUnsafeBytes { raw.copyMemory(from: $0) } }
        return mesh
    }

    /// Guanto, placche, manica, dettagli: l'ordine di `PARTS` in generate_hands.py.
    private static let materials: [any Material] = {
        func material(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ roughness: Float, _ metallic: Float) -> any Material {
            var result = PhysicallyBasedMaterial()
            result.baseColor = .init(tint: UIColor(red: red, green: green, blue: blue, alpha: 1))
            result.roughness = .init(floatLiteral: roughness)
            result.metallic = .init(floatLiteral: metallic)
            return result
        }
        return [material(0.256, 0.249, 0.244, 0.72, 0), material(0.36, 0.38, 0.40, 0.42, 0.35),
                material(0.326, 0.367, 0.422, 0.92, 0), material(0.674, 0.828, 0.903, 0.45, 0)]
    }()

    func show(_ hand: ReloadMotion.Hand) {
        guard shown?.from != hand.from || shown?.to != hand.to || shown?.blend != hand.blend else { return }
        shown = hand
        let a = shapes[hand.from.rawValue]
        let b = shapes[hand.to.rawValue]
        if hand.blend == 0 || hand.from == hand.to {
            vertices = a
        } else {
            for index in vertices.indices {
                vertices[index].position = a[index].position + (b[index].position - a[index].position) * hand.blend
                vertices[index].normal = a[index].normal + (b[index].normal - a[index].normal) * hand.blend
            }
        }
        upload()
    }

    private func upload() {
        for sheet in sheets {
            sheet.mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
                vertices[sheet.span].withUnsafeBytes { raw.copyMemory(from: $0) }
            }
        }
    }

    /// Posa della mano sull'arma. `spot` e' "right", "support" o "magazine".
    static func place(_ kind: WeaponKind, _ spot: String) -> Transform? {
        if places == nil, let data = file("hands", "json") {
            places = try? JSONDecoder().decode([String: [String: [Float]]].self, from: data)
        }
        guard let m = places?[kind.rawValue]?[spot], m.count == 16 else { return nil }
        return Transform(matrix: simd_float4x4(columns: (SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]),
                                                         SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15]))))
    }

    private static func file(_ name: String, _ type: String) -> Data? {
        guard let url = Bundle.main.url(forResource: name, withExtension: type, subdirectory: "Weapons")
                ?? Bundle.main.url(forResource: name, withExtension: type), let data = try? Data(contentsOf: url) else {
            logger.error("Missing resource: \(name, privacy: .public)")
            return nil
        }
        return data
    }

    private static func load() -> Source? {
        if let source { return source }
        #if targetEnvironment(simulator)
        let name = "hand_simulator"
        #else
        let name = "hand"
        #endif
        guard let data = file(name, "bin") else { return nil }
        let result = data.withUnsafeBytes { raw -> Source? in
            var offset = 0
            func word() -> Int {
                defer { offset += 4 }
                return Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
            }
            func number() -> Float {
                defer { offset += 4 }
                return raw.loadUnaligned(fromByteOffset: offset, as: Float.self)
            }
            guard raw.count > 16 else { return nil }
            let vertexCount = word(), indexCount = word(), partCount = word(), shapeCount = word()
            guard shapeCount == ReloadMotion.Shape.allCases.count, partCount == 4,
                  raw.count == 16 + partCount * 8 + indexCount * 4 + shapeCount * vertexCount * 24 else { return nil }
            let parts = (0..<partCount).map { _ -> Range<Int> in
                let start = word(), count = word()
                return start..<(start + count)
            }
            let indices = (0..<indexCount).map { _ in UInt32(word()) }
            let shapes = (0..<shapeCount).map { _ in
                (0..<vertexCount).map { _ -> Vertex in
                    let x = number(), y = number(), z = number()
                    let nx = number(), ny = number(), nz = number()
                    return Vertex(position: [x, y, z], normal: [nx, ny, nz])
                }
            }
            return Source(indices: indices, parts: parts, shapes: shapes)
        }
        if result == nil { logger.error("Invalid hand mesh") }
        source = result
        return result
    }

    #if targetEnvironment(simulator)
    var projectedFaces: [(points: [SIMD3<Float>], light: Float)] {
        guard entity.scene != nil, entity.isEnabledInHierarchy else { return [] }
        let pose = entity.transformMatrix(relativeTo: nil)
        let world = vertices.map { vertex -> SIMD3<Float> in
            let p = pose * SIMD4<Float>(vertex.position, 1)
            return [p.x, p.y, p.z]
        }
        let tones: [Float] = [0.25, 0.38, 0.45, 0.85]
        var faces: [(points: [SIMD3<Float>], light: Float)] = []
        for (part, range) in parts.enumerated() {
            for index in stride(from: range.lowerBound, to: range.upperBound, by: 3) {
                let points = (0..<3).map { world[Int(indices[index + $0])] }
                let normal = simd_cross(points[1] - points[0], points[2] - points[0])
                let length = simd_length(normal)
                guard length > 0 else { continue }
                faces.append((points, tones[part] * (0.75 + 0.35 * normal.y / length)))
            }
        }
        return faces
    }
    #endif
}
