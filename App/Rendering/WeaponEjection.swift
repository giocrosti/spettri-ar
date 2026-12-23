import RealityKit
import UIKit
import VectorARCore
import simd

/// Cosmetic debris in world coordinates. Only scene geometry participates in
/// collisions; casings and magazines never become gameplay colliders.
@MainActor
final class WeaponEjection {
    var onBounce: ((SIMD3<Float>) -> Void)?

    private weak var view: ARView?
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private let casings: [FallingPiece]
    private let magazine = FallingPiece()
    private var nextCasing = 0

    init(view: ARView) {
        self.view = view
        let cylinder = MeshResource.generateCylinder(height: 1, radius: 1)
        let brass = SimpleMaterial(color: UIColor(red: 0.72, green: 0.51, blue: 0.20, alpha: 1),
                                   roughness: 0.32, isMetallic: true)
        let recess = SimpleMaterial(color: UIColor(white: 0.14, alpha: 1),
                                    roughness: 0.55, isMetallic: true)
        casings = (0..<20).map { _ in
            let piece = FallingPiece()
            let body = ModelEntity(mesh: cylinder, materials: [brass])
            body.scale.y = 0.96
            let rim = ModelEntity(mesh: cylinder, materials: [brass])
            rim.scale = [1.08, 0.07, 1.08]
            rim.position.y = -0.46
            let mouth = ModelEntity(mesh: cylinder, materials: [recess])
            mouth.scale = [0.76, 0.012, 0.76]
            mouth.position.y = 0.481
            piece.entity.addChild(body)
            piece.entity.addChild(rim)
            piece.entity.addChild(mouth)
            return piece
        }
        anchor.name = "weaponEjection"
        for casing in casings { anchor.addChild(casing.entity) }
        anchor.addChild(magazine.entity)
        view.scene.addAnchor(anchor)
    }

    func eject(at point: SIMD3<Float>, direction: SIMD3<Float>, kind: WeaponKind) {
        guard kind.configuration.round == .hitscan,
              simd_length_squared(direction) > 0.001 else { return }
        let dimensions: SIMD2<Float>
        switch kind {
        case .p9, .smg9: dimensions = [0.005, 0.019]
        case .m45: dimensions = [0.006, 0.023]
        case .pdw57: dimensions = [0.004, 0.029]
        case .ar556: dimensions = [0.0048, 0.045]
        case .ak762: dimensions = [0.0057, 0.039]
        case .sg12: dimensions = [0.0095, 0.060]
        case .mg5, .vx6: dimensions = [0.0058, 0.051]
        case .sr8: dimensions = [0.0068, 0.062]
        case .lx1, .lxc, .gl40, .tz9: return
        }
        let radius = dimensions.x
        let length = dimensions.y
        let offset = (0..<casings.count).first { !casings[(nextCasing + $0) % casings.count].active } ?? 0
        let index = (nextCasing + offset) % casings.count
        nextCasing = (index + 1) % casings.count
        let axis = simd_normalize(direction)
        let rotation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: axis)
        casings[index].launch(
            pose: Transform(scale: [radius, length, radius], rotation: rotation, translation: point),
            velocity: axis * Float.random(in: 1.4...2.0) + SIMD3(0, 0.2, 0),
            radius: radius * 1.08, lifetime: 3.2, restitution: 0.38)
    }

    func dropMagazine(_ source: Entity, worldTransform: simd_float4x4) {
        magazine.hide()
        for child in Array(magazine.entity.children) { child.removeFromParent() }
        let clone = source.clone(recursive: true)
        clone.transform = Transform()
        clone.isEnabled = true
        let bounds = clone.visualBounds(relativeTo: clone)
        guard simd_length_squared(bounds.extents) > 0.000001 else { return }
        // Move the pivot to the visual center without changing the dropped model's pose.
        clone.position = -bounds.center
        magazine.entity.addChild(clone)
        var pose = Transform(matrix: worldTransform)
        let center = worldTransform * SIMD4<Float>(bounds.center, 1)
        pose.translation = SIMD3(center.x, center.y, center.z)
        let scale = SIMD3<Float>(abs(pose.scale.x), abs(pose.scale.y), abs(pose.scale.z))
        let halfSize = bounds.extents * scale * 0.5
        let clearance = max(0.006, halfSize.x)
        magazine.launch(pose: pose, velocity: [0, -0.45, 0], radius: clearance,
                        lifetime: 3.5, restitution: 0.20)
    }

    func update(deltaTime: Float) {
        guard let view, deltaTime.isFinite, deltaTime > 0 else { return }
        let dt = min(deltaTime, 0.05)
        for casing in casings {
            if let impact = casing.update(deltaTime: dt, scene: view.scene) { onBounce?(impact) }
        }
        _ = magazine.update(deltaTime: dt, scene: view.scene)
    }

    func clear() {
        for casing in casings { casing.hide() }
        magazine.hide()
        for child in Array(magazine.entity.children) { child.removeFromParent() }
        nextCasing = 0
    }

    func disconnect() {
        clear()
        anchor.removeFromParent()
        onBounce = nil
        view = nil
    }
}

@MainActor
private final class FallingPiece {
    let entity = Entity()
    private(set) var active = false
    private var velocity = SIMD3<Float>.zero
    private var spinAxis = SIMD3<Float>(1, 0, 0)
    private var spin: Float = 0
    private var radius: Float = 0
    private var remaining: Float = 0
    private var restitution: Float = 0
    private var bounced = false
    private var resting = false

    init() { entity.isEnabled = false }

    func launch(pose: Transform, velocity: SIMD3<Float>, radius: Float, lifetime: Float, restitution: Float) {
        entity.transform = pose
        self.velocity = velocity
        self.radius = radius
        self.restitution = restitution
        remaining = lifetime
        spinAxis = simd_normalize(SIMD3<Float>(Float.random(in: 0.2...1), 0.4, Float.random(in: -1...1)))
        spin = Float.random(in: 9...22)
        bounced = false
        resting = false
        active = true
        entity.isEnabled = true
    }

    /// Returns the contact point of the first surface impact, exactly once per launch.
    func update(deltaTime dt: Float, scene: RealityKit.Scene) -> SIMD3<Float>? {
        guard active else { return nil }
        remaining -= dt
        guard remaining > 0 else { hide(); return nil }
        guard !resting else { return nil }

        velocity.y -= 9.81 * dt
        let start = entity.position
        let movement = velocity * dt
        let distance = simd_length(movement)
        entity.orientation = simd_quatf(angle: spin * dt, axis: spinAxis) * entity.orientation
        guard distance > 0.00001 else { return nil }
        let direction = movement / distance
        guard let hit = scene.raycast(origin: start, direction: direction, length: distance + radius,
                                      query: .nearest, mask: .sceneUnderstanding, relativeTo: nil).first else {
            entity.position += movement
            return nil
        }
        let point = start + direction * hit.distance
        let normal = simd_dot(hit.normal, direction) > 0 ? -hit.normal : hit.normal
        let normalSpeed = simd_dot(velocity, normal)
        let tangent = velocity - normal * normalSpeed
        entity.position = point + normal * (radius + 0.001)
        velocity = tangent * 0.52 - normal * normalSpeed * restitution
        spin *= 0.55
        if normal.y > 0.55 && simd_length(velocity) < 0.32 {
            // Both the cylindrical casing and the magazine lie on their side.
            let tangentAxis = simd_cross(normal, SIMD3<Float>(0, 0, 1))
            let tangent = simd_normalize(tangentAxis)
            let bitangent = simd_cross(normal, tangent)
            entity.orientation = simd_quatf(simd_float3x3(columns: (normal, tangent, bitangent)))
            resting = true
        }
        guard !bounced else { return nil }
        bounced = true
        return point
    }

    func hide() {
        active = false
        remaining = 0
        entity.isEnabled = false
    }
}
