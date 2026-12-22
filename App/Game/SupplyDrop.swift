import RealityKit
import UIKit
import VectorARCore
import simd

@MainActor
final class SupplyDrop {
    private let anchor: AnchorEntity
    private let body = Entity()
    let kind: MatchRules.Pickup
    let position: SIMD3<Float>
    let expires: Double

    init(view: ARView, point: SIMD3<Float>, kind: MatchRules.Pickup, now: Double) {
        self.kind = kind
        position = point
        expires = now + 14
        anchor = AnchorEntity(world: point)
        let tint: UIColor = switch kind {
        case .health: .systemGreen
        case .ammo: .cyan
        case .bonus: .systemPurple
        }
        let material = UnlitMaterial(color: tint)
        var glass = material
        glass.blending = .transparent(opacity: .init(floatLiteral: 0.18))
        body.addChild(ModelEntity(mesh: .generateSphere(radius: 0.13), materials: [glass]))
        let pieces = kind == .health ? 2 : 3
        for index in 0..<pieces {
            let item = ModelEntity(mesh: .generateBox(size: [0.032, 0.14, 0.032], cornerRadius: 0.008), materials: [material])
            switch kind {
            case .health: item.orientation = simd_quatf(angle: Float(index) * .pi / 2, axis: [0,0,1])
            case .ammo: item.position.x = Float(index - 1) * 0.05
            case .bonus:
                item.orientation = simd_quatf(angle: Float(index) * 2 * .pi / 3, axis: [0,0,1])
                item.position = item.orientation.act([0.04,0,0])
            }
            body.addChild(item)
        }
        anchor.addChild(body)
        view.scene.addAnchor(anchor)
    }

    func update(now: Double, camera: SIMD3<Float>) {
        let toward = camera - position
        body.orientation = simd_quatf(angle: atan2(toward.x, toward.z), axis: [0,1,0])
        body.position.y = 0.025 * sin(Float(now) * 3)
    }

    func remove() { anchor.removeFromParent() }
}
