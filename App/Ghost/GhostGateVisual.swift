import RealityKit
import UIKit
import VectorARCore
import simd

/// Cornice rosso scuro accesa attorno all'ingresso. Cio' che sta oltre la soglia lo taglia
/// GhostVisual: una maschera davanti al vano si aggirava guardando di lato.
@MainActor
final class GhostGateVisual {
    private let root = AnchorEntity(world: SIMD3<Float>.zero)

    enum Look { case open, closed, chosen }

    init(gate: GhostGate, virtual: Bool, look: Look) {
        let height = gate.height
        let base = gate.bottom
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

        // Un rosso scuro da solo si perderebbe contro un muro in ombra: il filo al centro resta vivo e
        // l'alone sfuma attorno, a strati, perche' qui non c'e' nessun filtro che lo allarghi.
        let layers: [(half: Float, color: UIColor, opacity: Float)] = switch look {
        case .open: [(0.070, UIColor(red: 0.45, green: 0, blue: 0.01, alpha: 1), 0.16),
                     (0.040, UIColor(red: 0.55, green: 0, blue: 0.02, alpha: 1), 0.30),
                     (0.020, UIColor(red: 0.52, green: 0, blue: 0.02, alpha: 1), 0.80),
                     (0.005, UIColor(red: 0.80, green: 0.04, blue: 0.05, alpha: 1), 1)]
        case .chosen: [(0.095, UIColor(red: 0.65, green: 0, blue: 0.02, alpha: 1), 0.26),
                       (0.055, UIColor(red: 0.80, green: 0.02, blue: 0.03, alpha: 1), 0.50),
                       (0.028, UIColor(red: 0.95, green: 0.08, blue: 0.06, alpha: 1), 0.90),
                       (0.010, UIColor(red: 1, green: 0.80, blue: 0.70, alpha: 1), 1)]
        case .closed: [(0.015, UIColor(white: 0.5, alpha: 1), 0.55)]
        }
        for (index, layer) in layers.enumerated() {
            #if targetEnvironment(simulator)
            // Il disegno del simulatore legge la trasparenza dal colore.
            var glow = UnlitMaterial(color: layer.color.withAlphaComponent(CGFloat(layer.opacity)))
            #else
            var glow = UnlitMaterial(color: layer.color)
            #endif
            glow.blending = .transparent(opacity: .init(floatLiteral: layer.opacity))
            let depth = 0.02 + Float(index) * 0.002
            func add(_ size: SIMD2<Float>, _ position: SIMD2<Float>) {
                let entity = ModelEntity(mesh: .generateBox(size: [size.x, size.y, 0.001]), materials: [glow])
                entity.position = [position.x, position.y, depth]
                root.addChild(entity)
            }
            // Le barre si toccano senza sovrapporsi, o negli angoli l'alone verrebbe doppio.
            let half = layer.half
            let low = gate.kind == .door ? Float(0) : base - half
            let high = base + height + half
            for side in [Float(-1), 1] { add([half * 2, high - low], [side * gate.width / 2, (high + low) / 2]) }
            let inner = max(0.01, gate.width - half * 2)
            add([inner, half * 2], [0, base + height])
            if gate.kind == .window { add([inner, half * 2], [0, base]) }
        }
    }

    func show(in view: ARView) { view.scene.addAnchor(root) }
    func remove() { root.removeFromParent() }
}
