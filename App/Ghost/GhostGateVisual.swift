import RealityKit
import UIKit
import VectorARCore
import simd

/// Cornice fredda attorno all'ingresso. Cio' che sta oltre la soglia lo taglia
/// GhostVisual: una maschera davanti al vano si aggirava guardando di lato.
@MainActor
final class GhostGateVisual {
    private let root = AnchorEntity(world: SIMD3<Float>.zero)

    init(gate: GhostGate, virtual: Bool) {
        let height: Float = gate.kind == .door ? 2.05 : 1.25
        let base = gate.kind == .door ? Float(0) : gate.sill + 0.35
        root.name = "ghostGate"
        root.position = gate.center
        root.orientation = simd_quatf(angle: atan2(gate.normal.x, gate.normal.z), axis: [0, 1, 0])
        if virtual {
            // Nella stanza virtuale l'ingresso di prova sta in mezzo al vuoto: gli serve un muro.
            var plaster = PhysicallyBasedMaterial()
            plaster.baseColor = .init(tint: UIColor(red: 0.33, green: 0.40, blue: 0.46, alpha: 1))
            plaster.roughness = .init(floatLiteral: 0.8)
            let wall = ModelEntity(mesh: .generateBox(size: [max(gate.width, 1.3) + 0.5, 2.8, 0.03]), materials: [plaster])
            wall.position = [0, 1.4, -0.018]
            root.addChild(wall)
            let panel = ModelEntity(mesh: .generateBox(size: [gate.width, height, 0.006]),
                                    materials: [UnlitMaterial(color: UIColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 1))])
            panel.position = [0, base + height / 2, 0]
            root.addChild(panel)
        }

        var glow = UnlitMaterial(color: UIColor(red: 0.55, green: 0.83, blue: 1, alpha: 1))
        glow.blending = .transparent(opacity: .init(floatLiteral: 0.65))
        let bar: Float = 0.012
        func add(_ size: SIMD3<Float>, _ position: SIMD3<Float>) {
            let entity = ModelEntity(mesh: .generateBox(size: size), materials: [glow])
            entity.position = position
            root.addChild(entity)
        }
        for side in [Float(-1), 1] { add([bar, height, bar], [side * gate.width / 2, base + height / 2, 0.02]) }
        add([gate.width, bar, bar], [0, base + height, 0.02])
        if gate.kind == .window { add([gate.width, bar, bar], [0, base, 0.02]) }
    }

    func show(in view: ARView) { view.scene.addAnchor(root) }
    func remove() { root.removeFromParent() }
}
