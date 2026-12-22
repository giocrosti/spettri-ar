import RealityKit
import simd
import os

/// Bakes the local transforms of procedural, single-material primitives.
@MainActor
enum DroneMeshBatch {
    private static let logger = Logger(subsystem: "it.vectorar.game", category: "DroneMeshes")

    /// Each group uses a single material. Different groups share the new entity,
    /// but retain independent material assignments.
    static func merge(_ groups: [[ModelEntity]], in parent: Entity, name: String = "") {
        #if !targetEnvironment(simulator)
        let groups = groups.filter { !$0.isEmpty }
        let originals = groups.flatMap { $0 }
        guard originals.count > 1 else { return }
        guard let combined = build(groups, name: name) else {
            logger.warning("Could not batch drone mesh in \(parent.name, privacy: .public); retaining primitives")
            return
        }
        for original in originals { original.removeFromParent() }
        parent.addChild(combined)
        #endif
    }

    private static func build(_ groups: [[ModelEntity]], name: String) -> ModelEntity? {
        var buffer = Geometry()
        var materials: [any Material] = []
        for (index, group) in groups.enumerated() {
            guard let material = group.first?.model?.materials.first else { return nil }
            materials.append(material)
            for entity in group {
                guard buffer.append(entity, materialIndex: UInt32(index)) else { return nil }
            }
        }
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(buffer.positions)
        descriptor.normals = MeshBuffers.Normals(buffer.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(buffer.textureCoordinates)
        descriptor.primitives = .triangles(buffer.indices)
        descriptor.materials = .perFace(buffer.faceMaterials)
        guard let mesh = try? MeshResource.generate(from: [descriptor]),
              mesh.expectedMaterialCount == materials.count else { return nil }
        let combined = ModelEntity(mesh: mesh, materials: materials)
        combined.name = name
        return combined
    }

    private struct Geometry {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var textureCoordinates: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        var faceMaterials: [UInt32] = []

        @MainActor
        mutating func append(_ entity: ModelEntity, materialIndex: UInt32) -> Bool {
            guard let model = entity.model, model.materials.count == 1 else { return false }
            let contents = model.mesh.contents
            let transform = entity.transform.matrix
            for instance in contents.instances {
                guard let meshModel = contents.models[instance.model],
                      append(meshModel, transform: transform * instance.transform,
                             materialIndex: materialIndex) else { return false }
            }
            // Some procedural resources may have a single model without a separate instance.
            if contents.instances.isEmpty {
                guard contents.models.count == 1, let meshModel = contents.models.first else { return false }
                return append(meshModel, transform: transform, materialIndex: materialIndex)
            }
            return true
        }

        private mutating func append(_ model: MeshResource.Model, transform: simd_float4x4,
                                     materialIndex: UInt32) -> Bool {
            guard !model.parts.isEmpty else { return false }
            let linear = simd_float3x3(
                SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
            )
            let normalTransform = linear.inverse.transpose
            for part in model.parts {
                let vertices = part.positions.elements
                guard !vertices.isEmpty, part.materialIndex == 0,
                      let sourceNormals = part.normals?.elements,
                      sourceNormals.count == vertices.count,
                      let sourceIndices = part.triangleIndices?.elements,
                      !sourceIndices.isEmpty,
                      sourceIndices.count.isMultiple(of: 3),
                      sourceIndices.allSatisfy({ Int($0) < vertices.count }) else { return false }
                let sourceUV = part.textureCoordinates?.elements ?? Array(repeating: .zero, count: vertices.count)
                guard sourceUV.count == vertices.count else { return false }
                let offset = UInt32(positions.count)
                positions.append(contentsOf: vertices.map { point in
                    let result = transform * SIMD4(point, 1)
                    return SIMD3(result.x, result.y, result.z)
                })
                // Inverse transpose preserves the lit surface of scaled spheres.
                normals.append(contentsOf: sourceNormals.map { simd_normalize(normalTransform * $0) })
                textureCoordinates.append(contentsOf: sourceUV)
                indices.append(contentsOf: sourceIndices.map { $0 + offset })
                faceMaterials.append(contentsOf: repeatElement(materialIndex, count: sourceIndices.count / 3))
            }
            return true
        }
    }
}
