import RealityKit
import UIKit
import VectorARCore
import simd

/// Cornice fredda attorno all'ingresso e maschera invisibile che nasconde il
/// fantasma finche' e' dall'altra parte, anche se il vano e' aperto o di vetro.
@MainActor
final class GhostGateVisual {
    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private let mask: ModelEntity

    init(gate: GhostGate) {
        let height: Float = gate.kind == .door ? 2.05 : 1.25
        let base = gate.kind == .door ? Float(0) : gate.sill + 0.35
        let maskWidth = max(gate.width, 1.3) + 0.5
        mask = ModelEntity(mesh: .generatePlane(width: maskWidth, height: 2.9), materials: [OcclusionMaterial()])
        mask.position = [0, 1.35, 0]
        root.name = "ghostGate"
        root.position = gate.center
        root.orientation = simd_quatf(angle: atan2(gate.normal.x, gate.normal.z), axis: [0, 1, 0])
        root.addChild(mask)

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
    func setMasking(_ enabled: Bool) { mask.isEnabled = enabled }
    func remove() { root.removeFromParent() }
}
