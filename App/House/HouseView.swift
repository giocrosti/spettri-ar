import ARKit
import RealityKit
import VectorARCore
import simd

/// La casa gia' mappata dentro la scena: muri invisibili che coprono i fantasmi e fermano i
/// colpi. Sostituisce la ricostruzione dal vivo, che scalda il telefono finche' iOS lo rallenta.
@MainActor
final class HouseView {
    /// Oltre questa distanza le mattonelle non si disegnano, e i fantasmi neppure.
    static let sight: Float = 12
    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private var covers: [(center: SIMD2<Float>, entity: ModelEntity)] = []

    init(view: ARView) {
        root.name = "house"
        view.scene.addAnchor(root)
    }

    func build(_ mesh: HouseMesh) async throws {
        for (index, tile) in mesh.tiles.enumerated() where !tile.indices.isEmpty {
            var descriptor = MeshDescriptor(name: "tile")
            descriptor.positions = MeshBuffers.Positions(tile.vertices)
            descriptor.primitives = .triangles(tile.indices.map { UInt32($0) })
            let cover = ModelEntity(mesh: try MeshResource.generate(from: [descriptor]), materials: [OcclusionMaterial()])
            let shape = try await ShapeResource.generateStaticMesh(positions: tile.vertices, faceIndices: tile.indices)
            // Il corpo solido resta anche quando la mattonella non si disegna: i muri lontani contano lo stesso.
            let solid = Entity()
            solid.components.set(CollisionComponent(shapes: [shape], mode: .default,
                                                    filter: CollisionFilter(group: .sceneUnderstanding, mask: .all)))
            root.addChild(cover)
            root.addChild(solid)
            covers.append((tile.center, cover))
            // Una casa intera in un colpo solo fermerebbe l'immagine.
            if index % 4 == 3 { await Task.yield() }
        }
    }

    func update(player: SIMD3<Float>) {
        let place = SIMD2<Float>(player.x, player.z)
        for cover in covers {
            let near = simd_distance(cover.center, place) < Self.sight + HouseMesh.tile
            if cover.entity.isEnabled != near { cover.entity.isEnabled = near }
        }
    }

    func remove() {
        root.removeFromParent()
        covers = []
    }

    /// La ricostruzione di ARKit, copiata in coordinate della stanza.
    static func chunks(_ anchors: [ARAnchor]) -> [(vertices: [SIMD3<Float>], indices: [UInt32])] {
        anchors.compactMap { anchor -> (vertices: [SIMD3<Float>], indices: [UInt32])? in
            guard let anchor = anchor as? ARMeshAnchor else { return nil }
            let source = anchor.geometry.vertices, faces = anchor.geometry.faces
            guard source.format == .float3, source.count > 0, faces.count > 0,
                  faces.indexCountPerPrimitive == 3, faces.bytesPerIndex == 4 || faces.bytesPerIndex == 2 else { return nil }
            let base = source.buffer.contents().advanced(by: source.offset)
            let transform = anchor.transform
            var vertices: [SIMD3<Float>] = []
            vertices.reserveCapacity(source.count)
            for index in 0..<source.count {
                // Tre Float impacchettati: leggere un SIMD3 ne prenderebbe quattro.
                let point = base.advanced(by: index * source.stride)
                let local = SIMD4<Float>(point.loadUnaligned(as: Float.self),
                                         point.loadUnaligned(fromByteOffset: 4, as: Float.self),
                                         point.loadUnaligned(fromByteOffset: 8, as: Float.self), 1)
                let world = transform * local
                vertices.append(SIMD3<Float>(world.x, world.y, world.z))
            }
            let raw = faces.buffer.contents()
            var indices: [UInt32] = []
            indices.reserveCapacity(faces.count * 3)
            for index in 0..<(faces.count * 3) {
                if faces.bytesPerIndex == 4 {
                    indices.append(raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))
                } else {
                    indices.append(UInt32(raw.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self)))
                }
            }
            return (vertices, indices)
        }
    }
}
