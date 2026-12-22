import ARKit
import Metal
import simd
import VectorARCore

/// A value copy of one retained anchor, built by the mesh worker.
/// No ARKit or Metal references escape the conversion.
struct WorldMesh: Sendable {
    let vertices: [SIMD3<Float>]
    let triangleIndices: [UInt32]
    let surfaces: Set<String>
    let collider: CollisionMesh

    init?(_ anchor: ARMeshAnchor) {
        let geometry = anchor.geometry
        let source = geometry.vertices
        let faces = geometry.faces
        guard source.format == .float3, source.count > 0,
              faces.indexCountPerPrimitive == 3, faces.count > 0,
              faces.bytesPerIndex == 4 || faces.bytesPerIndex == 2 else { return nil }

        let transform = anchor.transform
        let base = source.buffer.contents().advanced(by: source.offset)
        // ARKit stores a packed float3. SIMD3<Float> would read a fourth float.
        vertices = (0..<source.count).map { index in
            let point = base.advanced(by: index * source.stride)
            let local = SIMD4<Float>(
                point.loadUnaligned(as: Float.self),
                point.loadUnaligned(fromByteOffset: 4, as: Float.self),
                point.loadUnaligned(fromByteOffset: 8, as: Float.self), 1
            )
            let world = transform * local
            return SIMD3(world.x, world.y, world.z)
        }

        let indices = faces.buffer.contents()
        triangleIndices = (0..<(3 * faces.count)).map { index in
            if faces.bytesPerIndex == 4 {
                return indices.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self)
            }
            return UInt32(indices.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self))
        }
        let worldVertices = vertices
        let worldIndices = triangleIndices
        var triangles: [CollisionTriangle] = []
        triangles.reserveCapacity(faces.count)
        for index in stride(from: 0, to: worldIndices.count, by: 3) {
            let a = Int(worldIndices[index])
            let b = Int(worldIndices[index + 1])
            let c = Int(worldIndices[index + 2])
            guard worldVertices.indices.contains(a), worldVertices.indices.contains(b), worldVertices.indices.contains(c) else { continue }
            triangles.append(CollisionTriangle(worldVertices[a], worldVertices[b], worldVertices[c]))
        }
        collider = CollisionMesh(triangles: triangles)

        var names: Set<String> = []
        if let classes = geometry.classification, classes.format == .uchar {
            let bytes = classes.buffer.contents().advanced(by: classes.offset)
            var seen: Set<UInt8> = []
            for index in 0..<classes.count {
                let raw = bytes.load(fromByteOffset: index * classes.stride, as: UInt8.self)
                guard seen.insert(raw).inserted,
                      let kind = ARMeshClassification(rawValue: Int(raw)) else { continue }
                switch kind {
                case .floor: names.insert("Pavimento")
                case .wall: names.insert("Parete")
                case .table: names.insert("Tavolo")
                case .seat: names.insert("Seduta")
                case .door: names.insert("Porta")
                case .window: names.insert("Finestra")
                case .ceiling: names.insert("Soffitto")
                default: break
                }
            }
        }
        surfaces = names
    }
}
