import RealityKit
import UIKit
import simd
import VectorARCore

/// Shared configuration for native additive bursts without continuous emission.
@MainActor
enum ParticleVisuals {
    static func sparks(color: UIColor, size: Float, speed: Float, lifetime: Double) -> ParticleEmitterComponent {
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = SIMD3(repeating: size)
        emitter.birthDirection = .normal
        emitter.particlesInheritTransform = false
        emitter.speed = speed
        emitter.speedVariation = speed * 0.35
        emitter.isEmitting = false
        emitter.mainEmitter.birthRate = 0
        emitter.mainEmitter.size = size
        emitter.mainEmitter.sizeVariation = size * 0.35
        emitter.mainEmitter.lifeSpan = lifetime
        emitter.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.18
        emitter.mainEmitter.blendMode = .additive
        emitter.mainEmitter.color = .evolving(start: .single(.white), end: .single(color.withAlphaComponent(0)))
        return emitter
    }

    /// Polvere d'intonaco: non luce, quindi copre invece di sommarsi.
    static func dust() -> ParticleEmitterComponent {
        var emitter = sparks(color: .gray, size: 0.030, speed: 0.42, lifetime: 0.55)
        emitter.mainEmitter.blendMode = .alpha
        emitter.mainEmitter.sizeMultiplierAtEndOfLifespan = 3
        let grey = UIColor(red: 0.74, green: 0.71, blue: 0.66, alpha: 1)
        emitter.mainEmitter.color = .evolving(start: .single(grey.withAlphaComponent(0.55)), end: .single(grey.withAlphaComponent(0)))
        return emitter
    }

    static func burst(_ template: ParticleEmitterComponent, count: Int, on entity: Entity) {
        guard count > 0 else { return }
        var emitter = template
        emitter.burstCount = count
        emitter.burst()
        entity.components.set(emitter)
    }
}

/// World-space effects with shared meshes, materials and bounded entity pools.
@MainActor
final class GameEffects {
    private weak var view: ARView?
    private lazy var beamMesh = MeshResource.generateCylinder(height: 1, radius: 1)
    private lazy var pulseMesh = MeshResource.generateSphere(radius: 1)
    private lazy var waveMesh = Self.makeWaveMesh()
    private lazy var beamStyles = [
        UIColor.cyan,
        UIColor(red: 0.2, green: 0.7, blue: 1, alpha: 1),
        UIColor(red: 0.45, green: 1, blue: 0.95, alpha: 1),
        UIColor.systemOrange,
        UIColor.systemRed
    ].map { BeamStyle(mesh: self.beamMesh, color: $0) }
    private lazy var enemySparks = ParticleVisuals.sparks(color: .systemOrange, size: 0.021, speed: 1.65, lifetime: 0.35)
    private lazy var hitSparks = ParticleVisuals.sparks(color: .cyan, size: 0.021, speed: 1.9, lifetime: 0.35)
    private lazy var explosionSparks = ParticleVisuals.sparks(color: .systemOrange, size: 0.044, speed: 2.4, lifetime: 0.6)
    private var beams: [BeamSlot] = []
    private var bursts: [BurstSlot] = []
    private var debris: DebrisPool?
    private var nextBeam = 0
    private var nextBurst = 0
    private lazy var plasterDust = ParticleVisuals.dust()
    private lazy var chipSparks = ParticleVisuals.sparks(color: .systemOrange, size: 0.009, speed: 1.5, lifetime: 0.22)
    private var lastChip = -1.0

    func connect(_ view: ARView) {
        guard self.view !== view else { return }
        disconnect()
        self.view = view
        _ = beamStyles
        _ = enemySparks
        _ = hitSparks
        _ = explosionSparks
        _ = plasterDust
        _ = chipSparks
        beams = (0..<20).map { _ in BeamSlot(view: view, pulseMesh: pulseMesh) }
        bursts = (0..<16).map { _ in BurstSlot(view: view, pulseMesh: pulseMesh, waveMesh: waveMesh) }
        debris = DebrisPool(view: view)
    }

    var reduced: Bool { GamePreferences.shared.reduceEffects || UIAccessibility.isReduceMotionEnabled }
    private var tuning: PerformanceTuning { DevicePerformance.tuning(for: GamePreferences.shared.graphicsProfile) }

    func beam(origin: SIMD3<Float>, direction: SIMD3<Float>, distance: Float, weapon: WeaponKind? = nil) {
        guard view != nil, !beams.isEmpty, distance.isFinite, distance > 0.02,
              simd_length_squared(direction) > 0.001 else { return }
        let axis = simd_normalize(direction)
        let end = origin + axis * distance
        let style: Int
        switch weapon {
        case .some(.lx1): style = 0
        case .some(.smg9), .some(.pdw57), .some(.tz9): style = 1
        case .some(.lxc): style = 2
        case .some: style = 3
        case nil: style = 4
        }
        let slot = beams[nextBeam]
        nextBeam = (nextBeam + 1) % beams.count
        slot.show(center: (origin + end) * 0.5, axis: axis, length: distance,
                  radius: weapon == .lxc ? 0.030 : weapon == .tz9 ? 0.007 : 0.010,
                  style: beamStyles[style], halo: !reduced && tuning.particleLimit > 0, duration: weapon == .lxc ? 0.16 : 0.085)
    }

    /// Una scarica: tratti spezzati, perche' un segmento dritto sembrerebbe un laser.
    func arc(from start: SIMD3<Float>, to end: SIMD3<Float>, weapon: WeaponKind) {
        let way = end - start
        let length = simd_length(way)
        guard length.isFinite, length > 0.05 else { return }
        let axis = way / length
        let side = simd_normalize(simd_cross(axis, abs(axis.y) > 0.9 ? [1, 0, 0] : [0, 1, 0]))
        let rise = simd_cross(side, axis)
        var previous = start
        for step in 1...4 {
            let spread: Float = step == 4 ? 0 : min(0.12, length * 0.09)
            let next = start + way * (Float(step) / 4) + side * Float.random(in: -spread...spread) + rise * Float.random(in: -spread...spread)
            beam(origin: previous, direction: next - previous, distance: simd_distance(previous, next), weapon: weapon)
            previous = next
        }
    }

    /// Lo scoppio di una granata: lo stesso lampo delle esplosioni, molto piu' largo.
    func blast(at point: SIMD3<Float>) {
        guard let view, !bursts.isEmpty else { return }
        let slot = bursts[nextBurst]
        nextBurst = (nextBurst + 1) % bursts.count
        slot.show(at: point, camera: view.cameraTransform.translation, count: reduced ? 0 : 24, destroyed: true,
                  template: explosionSparks, wave: true, flashDuration: 0.2, size: 3.2)
        if !reduced { debris?.scatter(at: point, count: 6) }
    }

    func impact(at point: SIMD3<Float>, destroyed: Bool = false, blocked: Bool = false) {
        guard let view, !bursts.isEmpty,
              point.x.isFinite, point.y.isFinite, point.z.isFinite else { return }
        let settings = TuningStore.shared.tuning
        let budget = reduced ? 0 : max(Int(settings.minimumSparks.rounded()), tuning.particleLimit)
        let count = reduced ? 0 : max(Int(settings.minimumSparks.rounded()), min(budget, destroyed ? 16 : 8))
        let slot = bursts[nextBurst]
        nextBurst = (nextBurst + 1) % bursts.count
        slot.show(at: point, camera: view.cameraTransform.translation, count: count, destroyed: destroyed,
                  template: destroyed ? explosionSparks : blocked ? enemySparks : hitSparks,
                  wave: budget > 0, flashDuration: Double(settings.flashDuration))
        if destroyed && !reduced && tuning.particleLimit >= 4 {
            debris?.scatter(at: point, count: min(8, max(4, tuning.particleLimit / 2)))
        }
    }

    /// Il segno di un colpo a vuoto: polvere e qualche scintilla. Con la minigun ne bastano meta'.
    func chip(at point: SIMD3<Float>, normal: SIMD3<Float>, glass: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard view != nil, !bursts.isEmpty, !reduced, now - lastChip > 0.08,
              point.x.isFinite, point.y.isFinite, point.z.isFinite else { return }
        lastChip = now
        let slot = bursts[nextBurst]
        nextBurst = (nextBurst + 1) % bursts.count
        slot.chip(at: point + normal * 0.03, sparks: chipSparks, dust: glass ? nil : plasterDust)
    }

    /// La prima particella costa uno scatto: la si fa partire prima che serva, dove non si nota.
    func warm(at point: SIMD3<Float>) {
        guard view != nil, let slot = bursts.last else { return }
        slot.chip(at: point, sparks: chipSparks, dust: plasterDust, count: 1)
    }

    func clear() {
        for beam in beams { beam.hide() }
        for burst in bursts { burst.hide() }
        debris?.clear()
    }

    func disconnect() {
        clear()
        for beam in beams { beam.anchor.removeFromParent() }
        for burst in bursts { burst.anchor.removeFromParent() }
        debris?.anchor.removeFromParent()
        beams.removeAll()
        bursts.removeAll()
        debris = nil
        nextBeam = 0
        nextBurst = 0
        view = nil
    }

    /// Camera-facing annulus for the expanding shockwave.
    private static func makeWaveMesh() -> MeshResource {
        let segments = 48
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for index in 0..<segments {
            let angle = Float(index) * 2 * .pi / Float(segments)
            let outer = SIMD3<Float>(cos(angle), sin(angle), 0)
            positions.append(outer)
            positions.append(outer * 0.83)
            let current = UInt32(index * 2)
            let next = UInt32((index + 1) % segments * 2)
            indices += [current, next, current + 1, next, next + 1, current + 1]
        }
        var descriptor = MeshDescriptor(name: "shockwave")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [descriptor])) ?? .generateSphere(radius: 1)
    }
}

@MainActor
private struct BeamStyle {
    let core: ModelComponent
    let halo: ModelComponent

    init(mesh: MeshResource, color: UIColor) {
        core = ModelComponent(mesh: mesh, materials: [UnlitMaterial(color: color)])
        var glow = UnlitMaterial(color: color)
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.20))
        halo = ModelComponent(mesh: mesh, materials: [glow])
    }
}

@MainActor
private final class BeamSlot {
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private let core = ModelEntity()
    private let halo = ModelEntity()
    private let pulse: ModelEntity
    private var generation = 0

    init(view: ARView, pulseMesh: MeshResource) {
        pulse = ModelEntity(mesh: pulseMesh, materials: [UnlitMaterial(color: .white)])
        anchor.addChild(core)
        anchor.addChild(halo)
        anchor.addChild(pulse)
        view.scene.addAnchor(anchor)
        anchor.isEnabled = false
    }

    func show(center: SIMD3<Float>, axis: SIMD3<Float>, length: Float, radius: Float,
              style: BeamStyle, halo enabled: Bool, duration: Double) {
        generation += 1
        let current = generation
        let rotation = simd_quatf(from: SIMD3(0, 1, 0), to: axis)
        core.model = style.core
        core.transform = Transform(scale: SIMD3(radius, length, radius), rotation: rotation, translation: center)
        halo.isEnabled = enabled
        if enabled {
            halo.model = style.halo
            halo.transform = Transform(scale: SIMD3(radius * 3.4, length, radius * 3.4), rotation: rotation, translation: center)
        }
        anchor.components.set(OpacityComponent(opacity: 1))
        anchor.isEnabled = true
        pulse.stopAllAnimations(recursive: false)
        let pulseScale = SIMD3<Float>(radius * 1.5, radius * 1.5, radius * 1.5)
        pulse.transform = Transform(scale: pulseScale, rotation: rotation, translation: center - axis * (length / 2))
        pulse.move(to: Transform(scale: pulseScale, rotation: rotation, translation: center + axis * (length / 2)),
            relativeTo: anchor, duration: duration * 0.7, timingFunction: .linear)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration * 0.7))
            if let self, self.generation == current { self.anchor.components.set(OpacityComponent(opacity: 0.35)) }
            try? await Task.sleep(for: .seconds(duration * 0.3))
            if let self, self.generation == current { self.hide() }
        }
    }

    func hide() {
        generation += 1
        pulse.stopAllAnimations(recursive: false)
        anchor.isEnabled = false
    }
}

@MainActor
private final class BurstSlot {
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private let root = Entity()
    private let particles = Entity()
    private let dust = Entity()
    private let flash: ModelEntity
    private let wave: ModelEntity
    private var generation = 0

    init(view: ARView, pulseMesh: MeshResource, waveMesh: MeshResource) {
        var glow = UnlitMaterial(color: .white)
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.65))
        flash = ModelEntity(mesh: pulseMesh, materials: [glow])
        var waveMaterial = UnlitMaterial(color: UIColor(red: 1, green: 0.62, blue: 0.22, alpha: 1))
        waveMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.45))
        wave = ModelEntity(mesh: waveMesh, materials: [waveMaterial])
        root.addChild(flash)
        root.addChild(wave)
        root.addChild(particles)
        root.addChild(dust)
        anchor.addChild(root)
        view.scene.addAnchor(anchor)
        anchor.isEnabled = false
    }

    func show(at point: SIMD3<Float>, camera: SIMD3<Float>, count: Int, destroyed: Bool,
              template: ParticleEmitterComponent, wave showWave: Bool, flashDuration: Double, size: Float = 1) {
        hide()
        let current = generation
        root.position = point
        anchor.isEnabled = true
        ParticleVisuals.burst(template, count: count, on: particles)
        flash.isEnabled = true
        let radius: Float = (destroyed ? 0.16 : 0.065) * size
        flash.scale = SIMD3(repeating: radius)
        flash.move(to: Transform(scale: SIMD3(repeating: 0.001)), relativeTo: root,
                   duration: destroyed ? 0.16 : flashDuration, timingFunction: .easeOut)
        wave.isEnabled = destroyed && showWave
        if wave.isEnabled {
            let facing = camera - point
            let axis = simd_length_squared(facing) > 0.001 ? simd_normalize(facing) : SIMD3<Float>(0, 0, 1)
            let rotation = simd_quatf(from: SIMD3(0, 0, 1), to: axis)
            wave.transform = Transform(scale: SIMD3(repeating: 0.12), rotation: rotation, translation: .zero)
            wave.components.set(OpacityComponent(opacity: 1))
            wave.move(to: Transform(scale: SIMD3(repeating: 0.62 * size), rotation: rotation, translation: .zero),
                      relativeTo: root, duration: 0.35, timingFunction: .easeOut)
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(destroyed ? 0.16 : flashDuration))
            guard let self, self.generation == current else { return }
            self.flash.isEnabled = false
            self.wave.components.set(OpacityComponent(opacity: 0.35))
            try? await Task.sleep(for: .milliseconds(210))
            guard self.generation == current else { return }
            self.wave.isEnabled = false
            try? await Task.sleep(for: .milliseconds(destroyed ? 330 : 50))
            if self.generation == current { self.hide() }
        }
    }

    func chip(at point: SIMD3<Float>, sparks: ParticleEmitterComponent, dust cloud: ParticleEmitterComponent?, count: Int = 5) {
        hide()
        let current = generation
        root.position = point
        flash.isEnabled = false
        wave.isEnabled = false
        anchor.isEnabled = true
        ParticleVisuals.burst(sparks, count: count, on: particles)
        if let cloud { ParticleVisuals.burst(cloud, count: count, on: dust) }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if let self, self.generation == current { self.hide() }
        }
    }

    func hide() {
        generation += 1
        flash.stopAllAnimations(recursive: false)
        wave.stopAllAnimations(recursive: false)
        particles.components.remove(ParticleEmitterComponent.self)
        dust.components.remove(ParticleEmitterComponent.self)
        anchor.isEnabled = false
    }
}

/// Two full-quality explosions can retain eight physical fragments each.
@MainActor
private final class DebrisPool {
    let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private var pieces: [DebrisPiece] = []

    init(view: ARView) {
        let size = SIMD3<Float>(0.065, 0.040, 0.052)
        let mesh = MeshResource.generateBox(size: size, cornerRadius: 0.005)
        let shape = ShapeResource.generateBox(size: size)
        let material = SimpleMaterial(color: UIColor(red: 0.27, green: 0.32, blue: 0.37, alpha: 1),
                                      roughness: 0.34, isMetallic: true)
        let physics = PhysicsMaterialResource.generate(friction: 0.60, restitution: 0.55)
        var body = PhysicsBodyComponent(shapes: [shape], mass: 0.025, material: physics, mode: .dynamic)
        body.isContinuousCollisionDetectionEnabled = true
        let filter = CollisionFilter(group: CollisionGroup(rawValue: 1 << 21), mask: .sceneUnderstanding)
        let collision = CollisionComponent(shapes: [shape], filter: filter)
        for _ in 0..<16 {
            let piece = DebrisPiece(mesh: mesh, material: material, body: body, collision: collision)
            anchor.addChild(piece.entity)
            pieces.append(piece)
        }
        view.scene.addAnchor(anchor)
    }

    func scatter(at point: SIMD3<Float>, count: Int) {
        for (index, piece) in pieces.filter({ !$0.active }).prefix(count).enumerated() {
            let angle = Float(index) * 2 * .pi / Float(count)
            let direction = SIMD3<Float>(cos(angle), 0.45 + Float(index % 3) * 0.16, sin(angle))
            piece.launch(from: point, direction: direction, angle: angle)
        }
    }

    func clear() { for piece in pieces { piece.hide() } }
}

@MainActor
private final class DebrisPiece {
    let entity: ModelEntity
    private let body: PhysicsBodyComponent
    private let collision: CollisionComponent
    private var generation = 0
    private(set) var active = false

    init(mesh: MeshResource, material: SimpleMaterial, body: PhysicsBodyComponent, collision: CollisionComponent) {
        entity = ModelEntity(mesh: mesh, materials: [material])
        self.body = body
        self.collision = collision
        entity.isEnabled = false
    }

    func launch(from point: SIMD3<Float>, direction: SIMD3<Float>, angle: Float) {
        generation += 1
        let current = generation
        active = true
        entity.position = point + direction * 0.06
        entity.orientation = simd_quatf(angle: angle, axis: simd_normalize(SIMD3<Float>(1, 1, 0)))
        entity.components.set(collision)
        entity.physicsBody = body
        entity.physicsMotion = PhysicsMotionComponent()
        entity.isEnabled = true
        entity.applyLinearImpulse(direction * 0.05, relativeTo: nil)
        entity.applyAngularImpulse(SIMD3(sin(angle), 1, cos(angle)) * 0.00006, relativeTo: nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if let self, self.generation == current { self.hide() }
        }
    }

    func hide() {
        generation += 1
        active = false
        entity.isEnabled = false
        entity.physicsBody = nil
        entity.physicsMotion = nil
        entity.components.remove(CollisionComponent.self)
    }
}
