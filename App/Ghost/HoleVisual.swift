import RealityKit
import UIKit
import VectorARCore
import simd

/// I fori dei colpi a vuoto: ventiquattro, pronti da prima, che si spostano dove serve.
@MainActor
final class HoleVisual {
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private var marks: [ModelEntity] = []
    private var rules = BulletHoles()
    private let solid: UnlitMaterial
    private let glass: UnlitMaterial

    init(view: ARView) {
        solid = Self.material(glass: false)
        glass = Self.material(glass: true)
        let mesh = MeshResource.generatePlane(width: 0.075, height: 0.075)
        marks = (0..<BulletHoles.capacity).map { _ in
            let mark = ModelEntity(mesh: mesh, materials: [solid])
            mark.isEnabled = false
            anchor.addChild(mark)
            return mark
        }
        view.scene.addAnchor(anchor)
    }

    func add(at point: SIMD3<Float>, normal: SIMD3<Float>, surface: HitSurface) {
        let slot = rules.add(), mark = marks[slot]
        mark.model?.materials = [surface == .glass ? glass : solid]
        // Staccato di un dito: la parete misurata dal LiDAR ondeggia e lo coprirebbe.
        mark.position = point + normal * 0.012
        mark.orientation = simd_quatf(from: [0, 0, 1], to: normal) * simd_quatf(angle: Float.random(in: 0..<(2 * .pi)), axis: [0, 0, 1])
        mark.scale = SIMD3(repeating: Float.random(in: 0.8...1.15) * (surface == .glass ? 1.7 : 1))
        mark.components.remove(OpacityComponent.self)
        mark.isEnabled = true
    }

    func update(_ dt: Float) {
        guard rules.visible > 0 else { return }
        rules.update(dt)
        for (slot, mark) in marks.enumerated() where mark.isEnabled {
            let opacity = rules.opacity(slot)
            if opacity <= 0 { mark.isEnabled = false } else if opacity < 1 { mark.components.set(OpacityComponent(opacity: opacity)) }
        }
    }

    func remove() { anchor.removeFromParent() }

    private static func material(glass: Bool) -> UnlitMaterial {
        #if targetEnvironment(simulator)
        return UnlitMaterial(color: UIColor(white: glass ? 0.95 : 0.03, alpha: 1))
        #else
        var material = UnlitMaterial()
        guard let image = drawing(glass: glass).cgImage,
              let texture = try? TextureResource(image: image, options: .init(semantic: .color)) else { return UnlitMaterial(color: .black) }
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        return material
        #endif
    }

    /// Un buco nero con l'orlo sbeccato; nel vetro, una raggiera di crepe chiare.
    private static func drawing(glass: Bool) -> UIImage {
        let side: CGFloat = 128
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        var seed: UInt64 = 0xF020
        func random() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return CGFloat((seed >> 40) & 0xFFFF) / 65_535
        }
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let canvas = renderer.cgContext
            canvas.translateBy(x: side / 2, y: side / 2)
            // Una chiusura e non una funzione: cosi' resta sul MainActor, come `random`.
            let blob: (CGFloat, CGFloat, UIColor) -> Void = { radius, rough, color in
                canvas.setFillColor(color.cgColor)
                for corner in 0..<22 {
                    let angle = CGFloat(corner) / 22 * 2 * .pi, reach = radius * (1 - rough * random())
                    let point = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
                    if corner == 0 { canvas.move(to: point) } else { canvas.addLine(to: point) }
                }
                canvas.closePath()
                canvas.fillPath()
            }
            let light = UIColor(white: glass ? 0.95 : 0.72, alpha: glass ? 0.85 : 0.9)
            canvas.setStrokeColor((glass ? light : UIColor(white: 0.08, alpha: 0.75)).cgColor)
            for ray in 0..<(glass ? 13 : 6) {
                let angle = (CGFloat(ray) + random() * 0.7) / (glass ? 13 : 6) * 2 * .pi
                canvas.setLineWidth(glass ? 1.5 : 2)
                canvas.move(to: .zero)
                let bend = angle + (random() - 0.5) * 0.35, reach = side * (glass ? 0.32 + 0.16 * random() : 0.20 + 0.16 * random())
                canvas.addLine(to: CGPoint(x: cos(bend) * reach * 0.5, y: sin(bend) * reach * 0.5))
                canvas.addLine(to: CGPoint(x: cos(angle) * reach, y: sin(angle) * reach))
                canvas.strokePath()
            }
            if !glass { blob(side * 0.25, 0.35, light) }
            blob(side * (glass ? 0.07 : 0.15), 0.25, UIColor(white: 0.03, alpha: 1))
        }
    }
}
