import RealityKit
import UIKit
import VectorARCore
import simd

struct GhostCrate: Equatable, Codable, Sendable {
    static let size = SIMD3<Float>(0.62, 0.36, 0.38)
    /// Distanza da cui si puo' aprire, in orizzontale.
    static let reach: Float = 1.5
    let position: SIMD3<Float>
    let yaw: Float

    func distance(to player: SIMD3<Float>) -> Float { hypot(player.x - position.x, player.z - position.z) }
}

/// Cassa d'armi in legno scuro con cantonali di ferro. La luce che filtra dal
/// coperchio la fa trovare anche in una stanza buia.
@MainActor
final class CrateVisual {
    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private let lid = Entity()
    private var open: Float = 0
    private let sign = Entity()
    private var age: Float = 0
    private static let signHeight: Float = 0.78

    init(crate: GhostCrate) {
        let size = GhostCrate.size
        root.name = "ghostCrate"
        root.position = crate.position
        root.orientation = simd_quatf(angle: crate.yaw, axis: [0, 1, 0])
        let woods = [UIColor(red: 0.27, green: 0.17, blue: 0.10, alpha: 1), UIColor(red: 0.32, green: 0.21, blue: 0.12, alpha: 1),
                     UIColor(red: 0.23, green: 0.15, blue: 0.09, alpha: 1)].map {
            SimpleMaterial(color: $0, roughness: 0.82, isMetallic: false)
        }
        let iron = SimpleMaterial(color: UIColor(white: 0.20, alpha: 1), roughness: 0.45, isMetallic: true)
        let glow = UnlitMaterial(color: UIColor(red: 0.55, green: 0.83, blue: 1, alpha: 1))
        func box(_ size: SIMD3<Float>, _ center: SIMD3<Float>, _ material: any Material, in parent: Entity) {
            let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(0.004, size.min() / 3)), materials: [material])
            entity.position = center
            parent.addChild(entity)
        }
        let body = size.y * 0.72
        let plank = body / 3
        for row in 0..<3 {
            let y = plank * (Float(row) + 0.5)
            let wood = woods[row]
            for side in [Float(-1), 1] {
                box([size.x, plank - 0.004, 0.018], [0, y, side * (size.z / 2 - 0.009)], wood, in: root)
                box([0.018, plank - 0.004, size.z - 0.036], [side * (size.x / 2 - 0.009), y, 0], wood, in: root)
            }
        }
        box([size.x - 0.03, 0.016, size.z - 0.03], [0, 0.010, 0], woods[2], in: root)
        // Luce fredda fra cassa e coperchio.
        box([size.x - 0.05, 0.008, size.z - 0.05], [0, body - 0.004, 0], glow, in: root)
        for x in [Float(-1), 1] {
            for z in [Float(-1), 1] {
                box([0.036, body, 0.036], [x * (size.x / 2 - 0.014), body / 2, z * (size.z / 2 - 0.014)], iron, in: root)
            }
        }
        // Il perno del coperchio e' sul retro: aprendosi mostra l'interno a chi arriva.
        lid.position = [0, body + 0.010, -size.z / 2]
        root.addChild(lid)
        let depth = size.z / 3
        for row in 0..<3 {
            box([size.x + 0.012, 0.028, depth - 0.004], [0, 0.014, depth * (Float(row) + 0.5)], woods[(row + 1) % 3], in: lid)
        }
        for x in [Float(-0.32), 0.32] {
            box([0.034, 0.034, size.z + 0.014], [x * size.x, 0.015, size.z / 2], iron, in: lid)
        }
        box([0.07, 0.075, 0.014], [0, -0.005, size.z + 0.010], iron, in: lid)

        // Il punto di domanda si vede da lontano e in penombra: la cassa a terra no.
        let yellow = UIColor(red: 1, green: 0.82, blue: 0.08, alpha: 1)
        let mark = ModelEntity(mesh: .generateText("?", extrusionDepth: 0.035, font: .systemFont(ofSize: 0.36, weight: .black)),
                               materials: [UnlitMaterial(color: yellow)])
        mark.position = -mark.model!.mesh.bounds.center
        sign.addChild(mark)
        if let texture = Self.glowTexture {
            var halo = UnlitMaterial()
            halo.color = .init(tint: .white, texture: .init(texture))
            halo.blending = .transparent(opacity: .init(floatLiteral: 1))
            halo.faceCulling = .none
            let glow = ModelEntity(mesh: .generatePlane(width: 0.75, height: 0.75), materials: [halo])
            glow.name = "ghostSurface"
            glow.position.z = -0.03
            sign.addChild(glow)
        }
        sign.position.y = Self.signHeight
        root.addChild(sign)
    }

    func show(in view: ARView) { view.scene.addAnchor(root) }
    func remove() { root.removeFromParent() }

    /// Alone giallo che sfuma dal centro, uguale per tutte le casse.
    private static let glowTexture: TextureResource? = {
        let side = 128
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [0.75, 0.28, 0].map { UIColor(red: 1, green: 0.76, blue: 0.10, alpha: $0).cgColor } as CFArray
        guard let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors, locations: [0, 0.45, 1]) else { return nil }
        let center = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: CGFloat(side) / 2, options: [])
        guard let image = context.makeImage() else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .color))
    }()

    func update(_ dt: Float, near: Bool, player: SIMD3<Float>) {
        // Sempre rivolto al giocatore: visto da dietro un punto di domanda e' al contrario.
        age += dt
        let away = player - root.position
        let facing = simd_quatf(angle: atan2(away.x, away.z), axis: [0, 1, 0])
        sign.orientation = root.orientation.inverse * facing
        sign.position.y = Self.signHeight + 0.03 * sin(age * 2.2)
        sign.scale = SIMD3(repeating: 1 + 0.04 * sin(age * 4.4))
        let target: Float = near ? 1 : 0
        guard abs(target - open) > 0.001 else { return }
        open += (target - open) * (1 - exp(-7 * dt))
        lid.orientation = simd_quatf(angle: -1.15 * open, axis: [1, 0, 0])
    }
}
