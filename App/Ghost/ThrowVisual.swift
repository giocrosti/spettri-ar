import RealityKit
import UIKit
import VectorARCore
import simd

/// Quel che vola: un cerchio rosso dove sta per cadere un fantasmino, e le granate.
@MainActor
final class ThrowVisual {
    private static let reach: Float = 0.30
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private var rings: [ModelEntity] = []
    private var fills: [ModelEntity] = []
    private var shells: [ModelEntity] = []

    init(view: ARView) {
        let red = UIColor(red: 1, green: 0.16, blue: 0.10, alpha: 1)
        var edge = UnlitMaterial(color: red)
        edge.faceCulling = .none
        var glow = UnlitMaterial(color: red)
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.38))
        glow.faceCulling = .none
        let flat = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        let ring = ScreamVisual.makeRing(inner: 0.88), disc = ScreamVisual.makeRing(inner: 0)
        for _ in 0..<GhostHorde.minis {
            let marks = [ModelEntity(mesh: ring, materials: [edge]), ModelEntity(mesh: disc, materials: [glow])]
            for entity in marks {
                entity.orientation = flat
                entity.name = "ghostSurface"
                entity.isEnabled = false
                anchor.addChild(entity)
            }
            rings.append(marks[0])
            fills.append(marks[1])
        }
        let metal = SimpleMaterial(color: UIColor(red: 0.16, green: 0.20, blue: 0.13, alpha: 1), roughness: 0.5, isMetallic: true)
        let tip = UnlitMaterial(color: UIColor(red: 1, green: 0.62, blue: 0.16, alpha: 1))
        for _ in 0..<4 {
            let shell = ModelEntity(mesh: .generateSphere(radius: 0.022), materials: [metal])
            let spark = ModelEntity(mesh: .generateSphere(radius: 0.012), materials: [tip])
            spark.position.z = 0.018
            shell.addChild(spark)
            shell.isEnabled = false
            anchor.addChild(shell)
            shells.append(shell)
        }
        view.scene.addAnchor(anchor)
    }

    func show(_ horde: GhostHorde, grenades: [Grenade]) {
        let falling = horde.slots.compactMap { ghost in ghost.flatMap { $0.alive ? $0 : nil } }.filter { $0.landing != nil }
        for index in rings.indices {
            let ghost = index < falling.count ? falling[index] : nil
            rings[index].isEnabled = ghost != nil
            fills[index].isEnabled = ghost != nil
            guard let ghost, let place = ghost.landing else { continue }
            // Il cerchio si riempie mentre cade: dice dove, e quanto manca.
            rings[index].position = place + [0, 0.015, 0]
            rings[index].scale = SIMD3(repeating: Self.reach)
            fills[index].position = place + [0, 0.013, 0]
            fills[index].scale = SIMD3(repeating: Self.reach * max(0.05, ghost.falling))
        }
        for (index, shell) in shells.enumerated() {
            shell.isEnabled = index < grenades.count
            guard index < grenades.count else { continue }
            shell.position = grenades[index].position
            shell.orientation = simd_quatf(from: [0, 0, -1], to: simd_normalize(grenades[index].velocity))
        }
        #if targetEnvironment(simulator)
        SimulatorProjection.signs = falling.flatMap { ghost -> [(points: [SIMD3<Float>], color: SIMD3<Float>)] in
            guard let place = ghost.landing else { return [] }
            return (0..<24).map { step in
                let points = [(step, Float(1)), (step + 1, 1), (step + 1, 0.8), (step, 0.8)].map { corner, size -> SIMD3<Float> in
                    let angle = Float(corner) / 24 * 2 * .pi
                    return place + SIMD3<Float>(cos(angle), 0, sin(angle)) * (Self.reach * size)
                }
                return (points, [1, 0.16, 0.10])
            }
        }
        #endif
    }

    func remove() {
        anchor.removeFromParent()
        #if targetEnvironment(simulator)
        SimulatorProjection.signs = []
        #endif
    }
}
