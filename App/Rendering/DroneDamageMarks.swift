import RealityKit
import UIKit
import simd

/// Persistent, reusable marks in the local coordinate system of the hull.
@MainActor
final class DroneDamageMarks {
    private struct Mark {
        let entity: Entity
        let hot: ModelEntity
        var cooling: Float = 0
    }

    private let hull: [BoundingBox]
    private let coolingDuration: Float
    private var marks: [Mark] = []
    private var next = 0

    init(model: Entity, radius: Float, coolingDuration: Float, originalHullBounds: [BoundingBox]? = nil) {
        self.coolingDuration = coolingDuration
        // The swept shot can arrive outside the cosmetic hull. Cache the bounds
        // of its visible solid parts before adding decals or other effects.
        hull = originalHullBounds ?? model.children.filter { $0 is ModelEntity && $0.name != "detail" }.map {
            $0.visualBounds(recursive: false, relativeTo: model)
        }
        let sootMesh = MeshResource.generateCylinder(height: 0.001, radius: radius)
        let hotMesh = MeshResource.generateCylinder(height: 0.001, radius: radius * 0.53)
        var soot = UnlitMaterial(color: UIColor(red: 0.10, green: 0.045, blue: 0.018, alpha: 1))
        soot.blending = .transparent(opacity: .init(floatLiteral: 0.8))
        var ember = UnlitMaterial(color: UIColor(red: 1, green: 0.25, blue: 0.035, alpha: 1))
        ember.blending = .transparent(opacity: .init(floatLiteral: 0.9))
        for _ in 0..<8 {
            let entity = Entity()
            let dark = ModelEntity(mesh: sootMesh, materials: [soot])
            let hot = ModelEntity(mesh: hotMesh, materials: [ember])
            hot.position.y = 0.001
            entity.addChild(dark)
            entity.addChild(hot)
            entity.isEnabled = false
            model.addChild(entity)
            marks.append(Mark(entity: entity, hot: hot))
        }
    }

    @discardableResult
    func add(at localPoint: SIMD3<Float>, laser: Bool) -> SIMD3<Float> {
        guard let surface = nearestSurface(to: localPoint) else { return localPoint }
        let index = next
        next = (next + 1) % marks.count
        marks[index].entity.position = surface.point + surface.normal * 0.002
        marks[index].entity.orientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: surface.normal)
        marks[index].entity.isEnabled = true
        marks[index].cooling = laser ? coolingDuration : 0
        marks[index].hot.components.set(OpacityComponent(opacity: 1))
        marks[index].hot.isEnabled = laser
        return surface.point
    }

    func update(deltaTime: Float) {
        for index in marks.indices where marks[index].cooling > 0 {
            marks[index].cooling = max(0, marks[index].cooling - max(0, deltaTime))
            marks[index].hot.components.set(OpacityComponent(opacity: marks[index].cooling / coolingDuration))
            marks[index].hot.isEnabled = marks[index].cooling > 0
        }
    }

    private func nearestSurface(to local: SIMD3<Float>) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        var best: (point: SIMD3<Float>, normal: SIMD3<Float>)?
        var distance = Float.infinity
        for box in hull {
            var point = simd_clamp(local, box.min, box.max)
            var normal = local - point
            if simd_length_squared(normal) < 0.000001 {
                // A contact may start inside a part. Select the nearest face.
                var faceDistance = Float.infinity
                for axis in 0..<3 {
                    for side in [-1, 1] as [Float] {
                        let face = side < 0 ? box.min[axis] : box.max[axis]
                        let separation = abs(local[axis] - face)
                        guard separation < faceDistance else { continue }
                        faceDistance = separation
                        point = local
                        point[axis] = face
                        normal = .zero
                        normal[axis] = side
                    }
                }
            }
            let separation = simd_distance(local, point)
            guard separation < distance, simd_length_squared(normal) > 0.000001 else { continue }
            best = (point, simd_normalize(normal))
            distance = separation
        }
        return best
    }
}
