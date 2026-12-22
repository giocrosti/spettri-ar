import RealityKit
import simd

/// Temporary depth-only geometry supplements the native scene mesh at the
/// edge of a cover. Cells are independent so they never bridge a depth jump.
@MainActor
final class DroneCoverMask {
    private let patch = ModelEntity()
    private var storage: LowLevelMesh?
    private var points = [SIMD3<Float>]()
    private var indices = [UInt32]()

    func hide() { patch.isEnabled = false }

    private func prepare() throws -> LowLevelMesh {
        if let storage { return storage }
        var layout = LowLevelMesh.Descriptor()
        layout.vertexCapacity = 21 * 21 * 4
        layout.vertexAttributes = [.init(semantic: .position, format: .float3, offset: 0)]
        layout.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<SIMD3<Float>>.stride)]
        layout.indexCapacity = 21 * 21 * 6
        layout.indexType = .uint32
        let mesh = try LowLevelMesh(descriptor: layout)
        let resource = try MeshResource(from: mesh)
        patch.model = ModelComponent(mesh: resource, materials: [OcclusionMaterial()])
        storage = mesh
        return mesh
    }

    func update(depth: DepthCoverFrame?, center: SIMD3<Float>, radius: Float, parent: Entity) {
        guard let depth else {
            patch.isEnabled = false
            return
        }
        let p = depth.inverse * SIMD4<Float>(center, 1)
        let lens = depth.lens
        guard -p.z > radius, let uv = lens.pixel([p.x, p.y, p.z]) else {
            patch.isEnabled = false
            return
        }
        // World-locked between updates. The native mesh remains active at all times.
        let half = Int(ceil(min(Float(max(lens.size.x, lens.size.y)), max(lens.focal.x, lens.focal.y) * radius / (-p.z - radius))))
        let step = max(1, (half + 9) / 10)
        points.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
        let limit = -p.z - radius
        let xEnd = min(uv.x + half + 1, lens.size.x)
        let yEnd = min(uv.y + half + 1, lens.size.y)
        for y in stride(from: max(uv.y - half, 0), to: yEnd, by: step) {
            for x in stride(from: max(uv.x - half, 0), to: xEnd, by: step) {
                let x1 = min(xEnd, x + step), y1 = min(yEnd, y + step)
                let mx = (x + x1) / 2, my = (y + y1) / 2
                guard let z = depth.read(mx, my), z >= 0.2, z <= 5, z < limit else { continue }
                let axis = (SIMD2(Float(mx) + 0.5, Float(my) + 0.5) - lens.principal) / lens.focal
                let ray = SIMD3<Float>(axis.x, -axis.y, -1)
                guard let median = lens.distance(along: ray, read: depth.read),
                      median < limit * simd_length(ray) else { continue }
                let a = (SIMD2(Float(x), Float(y)) - lens.principal) / lens.focal * z
                let b = (SIMD2(Float(x1), Float(y1)) - lens.principal) / lens.focal * z
                let i = UInt32(points.count)
                points += [[a.x,-a.y,-z], [a.x,-b.y,-z], [b.x,-b.y,-z], [b.x,-a.y,-z]]
                indices += [i,i+1,i+2,i,i+2,i+3]
            }
        }
        guard !indices.isEmpty else { patch.isEnabled = false; return }
        guard let mesh = try? prepare() else { hide(); return }
        mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            points.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        mesh.withUnsafeMutableIndices { raw in
            indices.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        var low = points[0], high = points[0]
        for point in points { low = simd_min(low, point); high = simd_max(high, point) }
        let bounds = BoundingBox(min: low, max: high)
        mesh.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: indices.count,
            topology: .triangle, materialIndex: 0, bounds: bounds)])
        if patch.parent == nil { parent.addChild(patch) }
        patch.setTransformMatrix(depth.camera, relativeTo: nil)
        patch.isEnabled = true
    }
}
