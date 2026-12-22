import RealityKit
import UIKit
import simd
import VectorARCore

@MainActor
final class SceneDebugRenderer {
    private let environmentLayer = DebugLayer()
    private let gameLayer = DebugLayer()

    func connect(_ view: ARView) {
        environmentLayer.connect(view)
        gameLayer.connect(view)
    }

    func renderEnvironment(_ data: EnvironmentDebugData, options: GameDebugOptions) {
        var primitives: [DebugPrimitive] = []
        if options.voxels {
            for voxel in data.voxels {
                let color: UIColor = switch voxel.state {
                case .free: .cyan
                case .occupied: .systemRed
                case .unknown: .systemOrange
                }
                primitives.append(.cube(at: voxel.center, size: data.resolution * 0.43, color: color, opacity: 0.35))
            }
        }
        if options.navigable {
            for position in data.navigable { primitives.append(.cube(at: position, size: data.resolution * 0.64, color: .systemGreen, opacity: 0.55)) }
        }
        if options.normals {
            for normal in data.normals { primitives.append(.line(normal.start, normal.end, radius: 0.003, color: .green)) }
        }
        environmentLayer.render(primitives)
    }

    func renderGame(drones: [DebugDroneData], shots: [DebugShotData], options: GameDebugOptions) {
        var primitives: [DebugPrimitive] = []
        for drone in drones {
            if options.colliders { primitives.append(.sphere(at: drone.position, radius: drone.radius, color: .cyan, opacity: 0.15)) }
            if options.paths {
                var from = drone.position
                for point in drone.path.prefix(20) {
                    primitives.append(.line(from, point, radius: 0.004, color: .cyan))
                    from = point
                }
            }
        }
        for shot in shots {
            let color: UIColor = shot.result == .hit ? .green : .systemOrange
            if options.shotRays { primitives.append(.line(shot.start, shot.end, radius: 0.003, color: color)) }
            if options.impacts && shot.hasImpact { primitives.append(.sphere(at: shot.end, radius: 0.025, color: color, opacity: 0.85)) }
        }
        gameLayer.render(primitives)
    }

    func clearEnvironment() { environmentLayer.clear() }
    func clearGame() { gameLayer.clear() }
    func clear() { clearEnvironment(); clearGame() }
    func disconnect() { environmentLayer.disconnect(); gameLayer.disconnect() }
}

@MainActor
private struct DebugPrimitive {
    enum Shape { case cube, sphere, cylinder }
    let shape: Shape
    let transform: Transform
    let color: UIColor
    let opacity: Float

    private static let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

    static func cube(at center: SIMD3<Float>, size: Float, color: UIColor, opacity: Float) -> Self {
        Self(shape: .cube, transform: Transform(scale: SIMD3(repeating: size), rotation: identity, translation: center), color: color, opacity: opacity)
    }

    static func sphere(at center: SIMD3<Float>, radius: Float, color: UIColor, opacity: Float) -> Self {
        Self(shape: .sphere, transform: Transform(scale: SIMD3(repeating: radius), rotation: identity, translation: center), color: color, opacity: opacity)
    }

    static func line(_ start: SIMD3<Float>, _ end: SIMD3<Float>, radius: Float, color: UIColor) -> Self {
        let delta = end - start
        let length = simd_length(delta)
        let orientation = length > 0.001 ? simd_quatf(from: SIMD3(0, 1, 0), to: delta / length) : identity
        return Self(shape: .cylinder,
            transform: Transform(scale: SIMD3(radius, max(0.001, length), radius), rotation: orientation, translation: (start + end) / 2),
            color: color, opacity: 0.8)
    }
}

/// A debug-only entity pool. No persistent anchors or map images are exported.
@MainActor
private final class DebugLayer {
    private var anchor: AnchorEntity?
    private weak var view: ARView?
    private var entities: [ModelEntity] = []
    private lazy var cube = MeshResource.generateBox(size: 1)
    private lazy var sphere = MeshResource.generateSphere(radius: 1)
    private lazy var cylinder = MeshResource.generateCylinder(height: 1, radius: 1)

    func connect(_ view: ARView) {
        if self.view === view { return }
        disconnect()
        self.view = view
    }

    func render(_ primitives: [DebugPrimitive]) {
        guard let view else { return }
        guard !primitives.isEmpty else { clear(); return }
        if anchor == nil {
            let layer = AnchorEntity(world: SIMD3<Float>.zero)
            view.scene.addAnchor(layer)
            anchor = layer
        }
        guard let anchor else { return }
        let bounded = primitives.prefix(320)
        for (index, primitive) in bounded.enumerated() {
            let mesh: MeshResource = switch primitive.shape {
            case .cube: cube
            case .sphere: sphere
            case .cylinder: cylinder
            }
            var material = UnlitMaterial(color: primitive.color)
            material.blending = .transparent(opacity: .init(floatLiteral: primitive.opacity))
            let entity: ModelEntity
            if index < entities.count { entity = entities[index] }
            else {
                entity = ModelEntity()
                anchor.addChild(entity)
                entities.append(entity)
            }
            entity.model = ModelComponent(mesh: mesh, materials: [material])
            entity.transform = primitive.transform
            entity.isEnabled = true
        }
        for index in bounded.count..<entities.count { entities[index].isEnabled = false }
    }

    func clear() { for entity in entities { entity.isEnabled = false } }

    func disconnect() {
        anchor?.removeFromParent()
        anchor = nil
        entities.removeAll()
        view = nil
    }
}
