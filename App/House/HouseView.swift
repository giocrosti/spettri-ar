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
    /// La scansione intera, che serve solo a mirare stipiti e pavimento: non copre e non ferma niente.
    static let survey = CollisionGroup(rawValue: 1 << 22)
    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private var covers: [(center: SIMD2<Float>, entity: ModelEntity)] = []

    init(view: ARView) {
        root.name = "house"
        view.scene.addAnchor(root)
    }

    /// `cover` e' quello che nasconde i fantasmi e ferma i colpi, `mesh` tutto quello che il LiDAR ha visto.
    func build(_ mesh: HouseMesh, cover: HouseMesh) async throws {
        for (index, tile) in cover.tiles.enumerated() where !tile.indices.isEmpty {
            var descriptor = MeshDescriptor(name: "tile")
            descriptor.positions = MeshBuffers.Positions(tile.vertices)
            // Ogni faccia anche girata: di spalle un muro deve coprire e fermare lo stesso.
            let faces = tile.indices + tile.indices.reversed()
            descriptor.primitives = .triangles(faces.map { UInt32($0) })
            let entity = ModelEntity(mesh: try MeshResource.generate(from: [descriptor]), materials: [OcclusionMaterial()])
            // Il corpo solido resta anche quando la mattonella non si disegna: i muri lontani contano lo stesso.
            root.addChild(entity)
            root.addChild(try await solid(tile, faces, CollisionFilter(group: .sceneUnderstanding, mask: .all)))
            covers.append((tile.center, entity))
            // Una casa intera in un colpo solo fermerebbe l'immagine.
            if index % 4 == 3 { await Task.yield() }
        }
        for (index, tile) in mesh.tiles.enumerated() where !tile.indices.isEmpty {
            root.addChild(try await solid(tile, tile.indices, CollisionFilter(group: Self.survey, mask: [])))
            if index % 4 == 3 { await Task.yield() }
        }
    }

    private func solid(_ tile: HouseMesh.Tile, _ faces: [UInt16], _ filter: CollisionFilter) async throws -> Entity {
        let shape = try await ShapeResource.generateStaticMesh(positions: tile.vertices, faceIndices: faces)
        let entity = Entity()
        entity.components.set(CollisionComponent(shapes: [shape], mode: .default, filter: filter))
        return entity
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
