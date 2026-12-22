import RealityKit
import VectorARCore
import UIKit
import simd
import os

@MainActor
enum DroneVisual {
    private static var templates: [DroneKind: Entity] = [:]
    private static var originalHullBounds: [DroneKind: [BoundingBox]] = [:]
    private static let logger = Logger(subsystem: "it.vectorar.game", category: "DroneMeshes")
    private static weak var previewModel: Entity?
    private static var previewAppearance: DroneAppearance?

    private struct Finish {
        let name: String
        let material: PhysicallyBasedMaterial
    }

    static func makeScout() -> Entity { make(.scout) }

    /// Meshes and materials are built once per model, then shared by clones.
    static func make(_ kind: DroneKind) -> Entity {
        template(for: kind).clone(recursive: true)
    }

    static func prewarm() {
        for kind in DroneKind.allCases { _ = template(for: kind) }
    }

    static func hullBounds(for model: Entity) -> [BoundingBox]? {
        guard let kind = DroneKind(rawValue: model.name) else { return nil }
        return originalHullBounds[kind]
    }

    private static func template(for kind: DroneKind) -> Entity {
        if let template = templates[kind] { return template }
        let template = build(kind)
        templates[kind] = template
        #if !targetEnvironment(simulator)
        let count = visibleModelCount(template)
        logger.info("Drone \(kind.rawValue, privacy: .public): \(count) visible model entities")
        if count > 15 {
            logger.warning("Drone \(kind.rawValue, privacy: .public) exceeds the 15-model budget")
        }
        #endif
        return template
    }

    private static func visibleModelCount(_ entity: Entity) -> Int {
        guard entity.isEnabled else { return 0 }
        let count = entity.components[ModelComponent.self] == nil ? 0 : 1
        return entity.children.reduce(count) { $0 + visibleModelCount($1) }
    }

    private static func build(_ kind: DroneKind) -> Entity {
        let root = Entity()
        root.name = kind.rawValue
        let silver = Finish(name: "silver", material: material(UIColor(red: 0.43, green: 0.48, blue: 0.54, alpha: 1), metallic: 0.88, roughness: 0.23))
        let armor = Finish(name: "armor", material: material(UIColor(red: 0.12, green: 0.15, blue: 0.19, alpha: 1), metallic: 0.58, roughness: 0.40))
        let carbon = Finish(name: "carbon", material: material(UIColor(red: 0.045, green: 0.055, blue: 0.07, alpha: 1), metallic: 0.25, roughness: 0.52))
        let tint: UIColor = switch kind {
        case .scout: UIColor(red: 1, green: 0.55, blue: 0.12, alpha: 1)
        case .sentinel: UIColor(red: 1, green: 0.30, blue: 0.08, alpha: 1)
        case .titan: UIColor(red: 1, green: 0.13, blue: 0.08, alpha: 1)
        case .phantom: UIColor(red: 0.66, green: 0.28, blue: 1, alpha: 1)
        }
        let edge = Finish(name: "edge", material: material(tint, metallic: 0.58, roughness: 0.29))
        let glow = Finish(name: "glow", material: material(tint, metallic: 0.1, roughness: 0.26, emission: 3.2))
        let lens = Finish(name: "lens", material: material(UIColor(red: 1, green: 0.92, blue: 0.76, alpha: 1), metallic: 0,
                            roughness: 0.21, emission: 2.4))

        var hullGroups: [String: [ModelEntity]] = [:]
        var details: [ModelEntity] = []

        func hullPart(_ mesh: MeshResource, _ finish: Finish, detail: Bool = false) -> ModelEntity {
            let entity = ModelEntity(mesh: mesh, materials: [finish.material])
            if detail {
                entity.name = "detail"
                details.append(entity)
            } else {
                hullGroups[finish.name, default: []].append(entity)
            }
            root.addChild(entity)
            return entity
        }

        func box(_ size: SIMD3<Float>, at point: SIMD3<Float>, _ finish: Finish,
                 yaw: Float = 0, pitch: Float = 0, corner: Float = 0.006, detail: Bool = false) {
            let entity = hullPart(.generateBox(size: size, cornerRadius: corner), finish, detail: detail)
            entity.position = point
            entity.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
        }

        func ellipsoid(_ size: SIMD3<Float>, at point: SIMD3<Float>, _ finish: Finish) {
            let entity = hullPart(.generateSphere(radius: 1), finish)
            entity.scale = size * 0.5
            entity.position = point
        }

        func barrel(at point: SIMD3<Float>, radius: Float, length: Float) {
            let casing = hullPart(.generateCylinder(height: length, radius: radius), silver)
            casing.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            casing.position = point
            let aperture = hullPart(.generateCylinder(height: 0.007, radius: radius * 0.75), carbon)
            aperture.orientation = casing.orientation
            aperture.position = point - SIMD3(0, 0, length * 0.51)
            let emitter = hullPart(.generateSphere(radius: radius * 0.45), glow)
            emitter.position = aperture.position - SIMD3(0, 0, 0.004)
        }

        func thruster(at point: SIMD3<Float>, radius: Float, height: Float, index: Int) {
            let shell = hullPart(.generateCylinder(height: height, radius: radius * 1.18), silver)
            shell.position = point
            let band = hullPart(.generateCylinder(height: height * 0.24, radius: radius * 1.22), glow)
            band.position = point - SIMD3(0, height * 0.32, 0)
            let recess = hullPart(.generateCylinder(height: 0.005, radius: radius * 1.05), carbon)
            recess.position = point + SIMD3(0, height * 0.51, 0)

            let rotor = Entity()
            rotor.name = "rotor\(index)"
            rotor.position = recess.position + SIMD3(0, 0.004, 0)
            var diskMaterial = UnlitMaterial(color: tint)
            diskMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.32))
            let disk = ModelEntity(mesh: .generateCylinder(height: 0.003, radius: radius), materials: [diskMaterial])
            rotor.addChild(disk)
            var bladeMaterial = UnlitMaterial(color: UIColor(white: 0.85, alpha: 1))
            bladeMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.35))
            var blades: [ModelEntity] = []
            for bladeIndex in 0..<3 {
                let angle = Float(bladeIndex) * 2 * .pi / 3
                let blade = ModelEntity(mesh: .generateBox(size: [radius * 0.88, 0.002, radius * 0.22], cornerRadius: 0.001), materials: [bladeMaterial])
                blade.position = [cos(angle) * radius * 0.50, 0.002, sin(angle) * radius * 0.50]
                blade.orientation = simd_quatf(angle: -angle + 0.42, axis: [0, 1, 0])
                rotor.addChild(blade)
                blades.append(blade)
            }
            let hub = ModelEntity(mesh: .generateSphere(radius: radius * 0.23), materials: [edge.material])
            hub.scale = [1, 0.42, 1]
            rotor.addChild(hub)
            DroneMeshBatch.merge([[disk], blades, [hub]], in: rotor)
            root.addChild(rotor)

            let exhaust = Entity()
            exhaust.name = "motorTrail\(index)"
            exhaust.position = point - SIMD3(0, height * 0.6, 0)
            var emitter = ParticleEmitterComponent()
            emitter.emitterShape = .sphere
            emitter.emitterShapeSize = SIMD3(repeating: radius * 0.40)
            emitter.birthDirection = .local
            emitter.emissionDirection = [0, -1, 0]
            emitter.particlesInheritTransform = false
            emitter.speed = 0.50
            emitter.speedVariation = 0.14
            emitter.mainEmitter.birthRate = 11
            emitter.mainEmitter.size = radius * 0.26
            emitter.mainEmitter.lifeSpan = 0.30
            emitter.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.6
            emitter.mainEmitter.blendMode = .additive
            emitter.mainEmitter.color = .evolving(start: .single(tint), end: .single(tint.withAlphaComponent(0)))
            emitter.isEmitting = false
            exhaust.components.set(emitter)
            root.addChild(exhaust)
        }

        func vents(x: Float, y: Float, z: Float, count: Int) {
            for index in 0..<count {
                let offset = Float(index) * 0.012 - Float(count - 1) * 0.006
                box([0.008, 0.004, 0.036], at: [x + offset, y, z], carbon, corner: 0.001, detail: true)
            }
        }

        switch kind {
        case .scout:
            ellipsoid([0.205, 0.10, 0.175], at: .zero, armor)
            box([0.16, 0.042, 0.135], at: [0, 0.037, 0.005], silver, pitch: -0.10, corner: 0.018)
            box([0.10, 0.029, 0.023], at: [0, 0.006, -0.085], carbon, corner: 0.006)
            box([0.074, 0.012, 0.007], at: [0, 0.007, -0.099], glow, corner: 0.002)
            for (index, side) in ([-1, 1] as [Float]).enumerated() {
                box([0.10, 0.028, 0.06], at: [side * 0.11, 0, 0.012], silver, yaw: side * 0.36, corner: 0.009)
                box([0.073, 0.009, 0.016], at: [side * 0.12, 0.017, 0.011], glow, yaw: side * 0.36, corner: 0.003)
                thruster(at: [side * 0.142, 0.012, 0.018], radius: 0.036, height: 0.038, index: index)
            }
            barrel(at: [0, -0.025, -0.073], radius: 0.014, length: 0.054)
            vents(x: 0, y: 0.060, z: 0.028, count: 4)

        case .sentinel:
            ellipsoid([0.23, 0.12, 0.20], at: .zero, armor)
            box([0.17, 0.054, 0.15], at: [0, 0.049, 0.014], silver, pitch: -0.08, corner: 0.014)
            box([0.15, 0.03, 0.027], at: [0, 0.018, -0.097], carbon, corner: 0.006)
            for side in [-1, 1] as [Float] {
                box([0.055, 0.013, 0.008], at: [side * 0.040, 0.022, -0.113], glow, corner: 0.002)
                box([0.05, 0.018, 0.125], at: [side * 0.095, 0.060, 0.013], edge, yaw: side * 0.10)
                barrel(at: [side * 0.060, -0.023, -0.10], radius: 0.017, length: 0.072)
            }
            for (index, point) in [SIMD3<Float>(-0.155, 0.012, -0.095), [0.155, 0.012, -0.095], [-0.155, 0.012, 0.095], [0.155, 0.012, 0.095]].enumerated() {
                box([0.093, 0.028, 0.063], at: point * SIMD3(0.82, 0, 0.83), silver, yaw: index.isMultiple(of: 2) ? 0.42 : -0.42)
                thruster(at: point, radius: 0.040, height: 0.040, index: index)
            }
            vents(x: 0, y: 0.077, z: 0.041, count: 6)

        case .titan:
            ellipsoid([0.36, 0.15, 0.27], at: .zero, armor)
            box([0.29, 0.082, 0.205], at: [0, 0.062, 0.005], silver, pitch: -0.06, corner: 0.022)
            box([0.16, 0.037, 0.037], at: [0, 0.017, -0.139], carbon, corner: 0.008)
            box([0.13, 0.016, 0.012], at: [0, 0.017, -0.161], glow, corner: 0.003)
            ellipsoid([0.04, 0.032, 0.015], at: [0, 0.016, -0.170], lens)
            for side in [-1, 1] as [Float] {
                box([0.075, 0.105, 0.195], at: [side * 0.166, 0.014, 0], armor, yaw: side * 0.16, corner: 0.014)
                box([0.052, 0.079, 0.155], at: [side * 0.188, 0.025, 0.015], edge, yaw: side * 0.20, corner: 0.012)
                box([0.010, 0.019, 0.13], at: [side * 0.217, 0.055, 0.018], glow, corner: 0.004)
                barrel(at: [side * 0.104, -0.037, -0.128], radius: 0.027, length: 0.095)
                vents(x: side * 0.070, y: 0.105, z: 0.031, count: 4)
            }
            for (index, point) in [SIMD3<Float>(-0.205, 0.002, -0.105), [0.205, 0.002, -0.105], [-0.205, 0.002, 0.105], [0.205, 0.002, 0.105]].enumerated() {
                thruster(at: point, radius: 0.047, height: 0.043, index: index)
            }

        case .phantom:
            ellipsoid([0.14, 0.075, 0.245], at: .zero, armor)
            box([0.083, 0.027, 0.17], at: [0, 0.029, -0.015], silver, pitch: -0.09, corner: 0.013)
            box([0.051, 0.014, 0.009], at: [0, 0.005, -0.126], glow, corner: 0.003)
            for (index, side) in ([-1, 1] as [Float]).enumerated() {
                box([0.18, 0.025, 0.066], at: [side * 0.103, 0.003, 0.002], armor, yaw: side * 0.70, corner: 0.012)
                box([0.135, 0.013, 0.022], at: [side * 0.112, 0.018, -0.011], silver, yaw: side * 0.70, corner: 0.004)
                box([0.108, 0.009, 0.015], at: [side * 0.104, 0.022, 0.037], glow, yaw: -side * 0.60, corner: 0.002)
                thruster(at: [side * 0.148, 0.005, 0.054], radius: 0.030, height: 0.028, index: index)
            }
            barrel(at: [0, -0.018, -0.099], radius: 0.011, length: 0.052)
        }
        // Keep the original primitive bounds used for hit marks before batching.
        originalHullBounds[kind] = root.children.filter { $0 is ModelEntity && $0.name != "detail" }.map {
            $0.visualBounds(recursive: false, relativeTo: root)
        }
        let hullBatches = hullGroups.keys.sorted().compactMap { hullGroups[$0] }
        DroneMeshBatch.merge(hullBatches, in: root)
        // Vents retain their independent visibility switch for the performance profiles.
        DroneMeshBatch.merge([details], in: root, name: "detail")
        if kind.configuration.shield > 0 { addShield(to: root, radius: kind.configuration.radius * 1.06) }
        addSmoke(to: root)
        addDamageSparks(to: root)
        return root
    }

    private static func material(_ color: UIColor, metallic: Float, roughness: Float, emission: Float = 0) -> PhysicallyBasedMaterial {
        var result = PhysicallyBasedMaterial()
        result.baseColor = .init(tint: color)
        result.metallic = .init(floatLiteral: metallic)
        result.roughness = .init(floatLiteral: roughness)
        if emission > 0 {
            result.emissiveColor = .init(color: color)
            result.emissiveIntensity = emission
        }
        return result
    }

    private static func addSmoke(to root: Entity) {
        let smoke = Entity()
        smoke.name = "damageSmoke"
        smoke.position = [0.025, 0.055, 0.060]
        var emitter = ParticleEmitterComponent()
        emitter.emitterShape = .sphere
        emitter.emitterShapeSize = [0.035, 0.035, 0.035]
        emitter.birthDirection = .world
        emitter.emissionDirection = [0, 1, 0]
        emitter.particlesInheritTransform = false
        emitter.speed = 0.32
        emitter.speedVariation = 0.16
        emitter.mainEmitter.birthRate = 14
        emitter.mainEmitter.size = 0.032
        emitter.mainEmitter.lifeSpan = 0.80
        emitter.mainEmitter.sizeMultiplierAtEndOfLifespan = 2.6
        emitter.mainEmitter.color = .evolving(start: .single(UIColor(white: 0.27, alpha: 0.65)),
                                              end: .single(UIColor(white: 0.16, alpha: 0)))
        emitter.isEmitting = false
        smoke.components.set(emitter)
        root.addChild(smoke)
    }

    private static func addDamageSparks(to root: Entity) {
        let sparks = Entity()
        sparks.name = "damageSparks"
        sparks.position = [0.045, 0.045, 0.04]
        var emitter = ParticleVisuals.sparks(color: .systemOrange, size: 0.008, speed: 0.55, lifetime: 0.28)
        emitter.mainEmitter.birthRate = 9
        sparks.components.set(emitter)
        root.addChild(sparks)
    }

    private static func addShield(to root: Entity, radius: Float) {
        let shield = Entity()
        shield.name = "shield"
        let blue = UIColor(red: 0.24, green: 0.72, blue: 1, alpha: 1)
        var glass = UnlitMaterial(color: blue)
        glass.blending = .transparent(opacity: .init(floatLiteral: 0.12))
        shield.addChild(ModelEntity(mesh: .generateSphere(radius: radius), materials: [glass]))
        var line = UnlitMaterial(color: blue)
        line.blending = .transparent(opacity: .init(floatLiteral: 0.56))
        let segmentMesh = MeshResource.generateBox(size: [radius * 0.30, 0.009, 0.008], cornerRadius: 0.002)
        var segments: [ModelEntity] = []
        for index in 0..<18 {
            let angle = Float(index) * 2 * .pi / 18
            let segment = ModelEntity(mesh: segmentMesh, materials: [line])
            segment.position = [sin(angle) * radius, 0, cos(angle) * radius]
            segment.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
            shield.addChild(segment)
            segments.append(segment)
        }
        DroneMeshBatch.merge([segments], in: shield)
        root.addChild(shield)

        let ripple = Entity()
        ripple.name = "shieldRipple"
        let bright = UnlitMaterial(color: UIColor(red: 0.76, green: 0.98, blue: 1, alpha: 1))
        let ringRadius = radius * 0.28
        let arc = MeshResource.generateBox(size: [ringRadius, 0.009, 0.006], cornerRadius: 0.002)
        var arcs: [ModelEntity] = []
        for index in 0..<6 {
            let angle = (Float(index) + 0.5) * 2 * .pi / 6
            let segment = ModelEntity(mesh: arc, materials: [bright])
            let apothem = ringRadius * cos(.pi / 6)
            segment.position = [cos(angle) * apothem, sin(angle) * apothem, 0]
            segment.orientation = simd_quatf(angle: angle + .pi / 2, axis: [0, 0, 1])
            ripple.addChild(segment)
            arcs.append(segment)
        }
        DroneMeshBatch.merge([arcs], in: ripple)
        ripple.isEnabled = false
        root.addChild(ripple)
    }

    // The menu still uses this simple API. Its appearance is cached as well.
    static func animate(_ model: Entity, elapsed: Float, reduceEffects: Bool) {
        if previewModel !== model {
            previewModel = model
            previewAppearance = DroneAppearance(model: model)
        }
        previewAppearance?.animateRotors(elapsed: elapsed, active: !reduceEffects)
    }

    static func setShield(_ model: Entity, active: Bool) { model.findEntity(named: "shield")?.isEnabled = active }
    static func setDetail(_ model: Entity, enabled: Bool) {
        for child in model.children where child.name == "detail" { child.isEnabled = enabled }
    }
}
