import RealityKit
import UIKit
import VectorARCore
import simd

/// Gli urli in volo: tre anelli d'aria che si allargano uno dietro l'altro.
/// Devono vedersi bene, perche' schivarli e' l'unica difesa.
@MainActor
final class ScreamVisual {
    private static let rings = 3
    private static let gap: Float = 0.16
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private var slots: [[ModelEntity]] = []

    init(view: ARView) {
        let mesh = Self.makeRing()
        let materials: [UnlitMaterial] = [0.85, 0.5, 0.25].map { (opacity: Float) in
            var material = UnlitMaterial(color: UIColor(red: 0.80, green: 0.93, blue: 1, alpha: 1))
            material.blending = .transparent(opacity: .init(floatLiteral: opacity))
            material.faceCulling = .none
            return material
        }
        slots = (0..<GhostHorde.capacity).map { _ in
            (0..<Self.rings).map { index in
                let ring = ModelEntity(mesh: mesh, materials: [materials[index]])
                ring.name = "ghostSurface"
                ring.isEnabled = false
                anchor.addChild(ring)
                return ring
            }
        }
        view.scene.addAnchor(anchor)
    }

    func show(_ screams: [ScreamWave]) {
        for (index, rings) in slots.enumerated() {
            guard index < screams.count else {
                for ring in rings { ring.isEnabled = false }
                continue
            }
            let scream = screams[index]
            let rotation = simd_quatf(from: [0, 0, 1], to: scream.direction)
            for (order, ring) in rings.enumerated() {
                let behind = scream.travelled - Float(order) * Self.gap
                ring.isEnabled = behind > 0
                guard behind > 0 else { continue }
                let radius = scream.radius - Float(order) * Self.gap * ScreamWave.spread
                ring.transform = Transform(scale: SIMD3(repeating: radius), rotation: rotation,
                                           translation: scream.origin + scream.direction * behind)
            }
        }
        #if targetEnvironment(simulator)
        SimulatorProjection.extraFaces = screams.flatMap(Self.faces)
        #endif
    }

    func remove() {
        anchor.removeFromParent()
        #if targetEnvironment(simulator)
        SimulatorProjection.extraFaces = []
        #endif
    }

    #if targetEnvironment(simulator)
    private static func faces(_ scream: ScreamWave) -> [(points: [SIMD3<Float>], light: Float)] {
        let rotation = simd_quatf(from: [0, 0, 1], to: scream.direction)
        return (0..<24).map { index in
            let points = [(index, Float(1)), (index + 1, 1), (index + 1, 0.84), (index, 0.84)].map { corner, size in
                let angle = Float(corner) / 24 * 2 * .pi
                return scream.center + rotation.act([cos(angle) * size, sin(angle) * size, 0]) * scream.radius
            }
            return (points, 0.97)
        }
    }
    #endif

    static func makeRing(inner: Float = 0.84) -> MeshResource {
        let segments = 40
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for index in 0..<segments {
            let angle = Float(index) * 2 * .pi / Float(segments)
            let edge = SIMD3<Float>(cos(angle), sin(angle), 0)
            positions += [edge, edge * inner]
            let current = UInt32(index * 2), next = UInt32((index + 1) % segments * 2)
            indices += [current, next, current + 1, next, next + 1, current + 1]
        }
        var descriptor = MeshDescriptor(name: "scream")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return (try? MeshResource.generate(from: [descriptor])) ?? .generateSphere(radius: 1)
    }
}
