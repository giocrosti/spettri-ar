import RealityKit
import UIKit
import simd

/// World-space arrival and Phantom transit effects. Effects have no collision shapes.
@MainActor
final class DroneArrival {
    private weak var view: ARView?
    private lazy var segmentMesh = MeshResource.generateBox(size: SIMD3<Float>(repeating: 1), cornerRadius: 0.12)
    private lazy var pulseMesh = MeshResource.generateSphere(radius: 1)
    private var portals: [ArrivalPortal] = []
    private var nextPortal = 0
    private var blinks: [ObjectIdentifier: PhantomBlink] = [:]

    init() {}

    private var reduced: Bool { GamePreferences.shared.reduceEffects || UIAccessibility.isReduceMotionEnabled }

    func show(in view: ARView, at point: SIMD3<Float>, phantom: Bool) {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return }
        if self.view !== view { clear(); self.view = view }
        let portal: ArrivalPortal
        if let available = portals.first(where: { !$0.anchor.isEnabled }) {
            portal = available
        } else if portals.count < 8 {
            portal = ArrivalPortal(view: view, segment: segmentMesh, pulse: pulseMesh)
            portals.append(portal)
        } else {
            portal = portals[nextPortal]
            nextPortal = (nextPortal + 1) % portals.count
        }
        portal.show(at: point, camera: view.cameraTransform.translation, phantom: phantom, reduced: reduced)
    }

    func blink(in view: ARView, model: Entity, from: SIMD3<Float>, to: SIMD3<Float>) {
        guard simd_length_squared(to - from).isFinite else { return }
        show(in: view, at: from, phantom: true)
        show(in: view, at: to, phantom: true)
        let key = ObjectIdentifier(model)
        blinks.removeValue(forKey: key)?.clear()
        let effect = PhantomBlink(view: view, model: model, from: from, to: to,
                                  mesh: pulseMesh, reduced: reduced)
        blinks[key] = effect
        effect.play { [weak self, weak effect] in
            guard let self, let effect, self.blinks[key] === effect else { return }
            self.blinks.removeValue(forKey: key)
        }
    }

    func clear() {
        for portal in portals { portal.clear(); portal.anchor.removeFromParent() }
        for blink in blinks.values { blink.clear() }
        portals.removeAll()
        blinks.removeAll()
        nextPortal = 0
        view = nil
    }
}

@MainActor
private final class ArrivalPortal {
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private let root = Entity()
    private let outer = Entity()
    private let inner = Entity()
    private let pulse = ModelEntity()
    private var arcs: [ModelEntity] = []
    private var generation = 0
    private var task: Task<Void, Never>?

    init(view: ARView, segment: MeshResource, pulse pulseMesh: MeshResource) {
        root.addChild(outer)
        root.addChild(inner)
        root.addChild(pulse)
        anchor.addChild(root)
        pulse.model = ModelComponent(mesh: pulseMesh, materials: [UnlitMaterial(color: .white)])
        pulse.scale = [0.20, 0.20, 0.015]
        for index in 0..<18 {
            let isOuter = index < 12
            let angle = Float(isOuter ? index : index - 12) * 2 * .pi / Float(isOuter ? 12 : 6)
            let radius: Float = isOuter ? 0.37 : 0.27
            let arc = ModelEntity(mesh: segment, materials: [UnlitMaterial(color: .white)])
            arc.scale = [isOuter ? 0.17 : 0.11, isOuter ? 0.030 : 0.018, 0.025]
            arc.position = [cos(angle) * radius, sin(angle) * radius, 0]
            arc.orientation = simd_quatf(angle: angle + .pi / 2, axis: [0, 0, 1])
            (isOuter ? outer : inner).addChild(arc)
            arcs.append(arc)
        }
        view.scene.addAnchor(anchor)
        anchor.isEnabled = false
    }

    func show(at point: SIMD3<Float>, camera: SIMD3<Float>, phantom: Bool, reduced: Bool) {
        clear()
        let current = generation
        let mainColor: UIColor = phantom ? UIColor(red: 0.62, green: 0.25, blue: 1, alpha: 1)
                                        : UIColor(red: 1, green: 0.39, blue: 0.08, alpha: 1)
        let accent = phantom ? UIColor(red: 0.92, green: 0.72, blue: 1, alpha: 1) : .systemYellow
        let main = UnlitMaterial(color: mainColor)
        let bright = UnlitMaterial(color: accent)
        for (index, arc) in arcs.enumerated() {
            arc.model?.materials = [index.isMultiple(of: 3) ? bright : main]
        }
        var glow = UnlitMaterial(color: mainColor)
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.28))
        pulse.model?.materials = [glow]
        inner.isEnabled = !reduced
        pulse.isEnabled = !reduced

        let delta = camera - point
        let yaw: Float = delta.x * delta.x + delta.z * delta.z > 0.0001 ? atan2(delta.x, delta.z) : 0
        let orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
        root.transform = Transform(scale: SIMD3(repeating: reduced ? 1 : 0.65), rotation: orientation, translation: point)
        outer.orientation = simd_quatf(angle: 0, axis: [0, 0, 1])
        inner.orientation = simd_quatf(angle: 0, axis: [0, 0, 1])
        anchor.components.set(OpacityComponent(opacity: 1))
        anchor.isEnabled = true
        if !reduced {
            root.move(to: Transform(scale: SIMD3(repeating: 1.18), rotation: orientation, translation: point),
                      relativeTo: anchor, duration: 0.42, timingFunction: .easeOut)
            outer.move(to: Transform(scale: SIMD3(repeating: 1), rotation: simd_quatf(angle: .pi / 3, axis: [0, 0, 1]), translation: .zero),
                       relativeTo: root, duration: 0.42, timingFunction: .easeOut)
            inner.move(to: Transform(scale: SIMD3(repeating: 1), rotation: simd_quatf(angle: -.pi / 2, axis: [0, 0, 1]), translation: .zero),
                       relativeTo: root, duration: 0.42, timingFunction: .easeOut)
        }
        task = Task { [weak self] in
            let opacities: [Float] = [0.85, 0.63, 0.42, 0.20, 0]
            for opacity in opacities {
                try? await Task.sleep(for: .milliseconds(85))
                guard !Task.isCancelled, let self, self.generation == current else { return }
                self.anchor.components.set(OpacityComponent(opacity: opacity))
            }
            self?.clear()
        }
    }

    func clear() {
        generation += 1
        task?.cancel()
        task = nil
        root.stopAllAnimations(recursive: true)
        anchor.isEnabled = false
    }
}

@MainActor
private final class PhantomBlink {
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private weak var model: Entity?
    private let initialOpacity: Float
    private let ghost: Entity?
    private let reduced: Bool
    private var task: Task<Void, Never>?

    init(view: ARView, model: Entity, from: SIMD3<Float>, to: SIMD3<Float>, mesh: MeshResource, reduced: Bool) {
        self.model = model
        self.reduced = reduced
        initialOpacity = model.components[OpacityComponent.self]?.opacity ?? 1
        if !reduced {
            let copy = model.clone(recursive: true)
            copy.isEnabled = true
            copy.components.set(OpacityComponent(opacity: 0.55))
            copy.transform = model.transform
            copy.position = from
            Self.removeCollision(from: copy)
            anchor.addChild(copy)
            ghost = copy

            var glow = UnlitMaterial(color: UIColor(red: 0.75, green: 0.36, blue: 1, alpha: 1))
            glow.blending = .transparent(opacity: .init(floatLiteral: 0.5))
            let travel = to - from
            if simd_length_squared(travel) > 0.001 {
                let direction = simd_normalize(travel)
                let rotation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: direction)
                for index in 1...7 {
                    let fraction = Float(index) / 8
                    let shard = ModelEntity(mesh: mesh, materials: [glow])
                    let width: Float = 0.025 + 0.04 * fraction
                    shard.transform = Transform(scale: [width, 0.12 + 0.05 * fraction, width], rotation: rotation,
                                                translation: from + travel * fraction)
                    anchor.addChild(shard)
                }
            }
        } else {
            ghost = nil
        }
        view.scene.addAnchor(anchor)
    }

    func play(completion: @escaping @MainActor () -> Void) {
        model?.components.set(OpacityComponent(opacity: initialOpacity * 0.22))
        task = Task { [weak self] in
            for index in 1...8 {
                try? await Task.sleep(for: .milliseconds(32))
                guard !Task.isCancelled, let self else { return }
                let progress = Float(index) / 8
                self.model?.components.set(OpacityComponent(opacity: self.initialOpacity * (0.22 + 0.78 * progress)))
                self.anchor.components.set(OpacityComponent(opacity: 1 - progress))
                if !self.reduced { self.ghost?.scale *= 1 - progress * 0.08 }
            }
            self?.clear()
            completion()
        }
    }

    func clear() {
        task?.cancel()
        task = nil
        model?.components.set(OpacityComponent(opacity: initialOpacity))
        anchor.removeFromParent()
    }

    private static func removeCollision(from entity: Entity) {
        entity.components.remove(ParticleEmitterComponent.self)
        entity.components.remove(CollisionComponent.self)
        entity.components.remove(PhysicsBodyComponent.self)
        entity.components.remove(PhysicsMotionComponent.self)
        for child in entity.children { removeCollision(from: child) }
    }
}
