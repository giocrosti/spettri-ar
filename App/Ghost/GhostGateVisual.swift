import RealityKit
import UIKit
import VectorARCore
import simd

/// Cornice accesa attorno all'ingresso, e dentro un vortice nero dello stesso colore. Cio' che sta oltre la
/// soglia lo taglia GhostVisual: una maschera davanti al vano si aggirava guardando di lato.
@MainActor
final class GhostGateVisual {
    private let root = AnchorEntity(world: SIMD3<Float>.zero)

    private let swirl = ModelEntity()
    private let wisp = ModelEntity()

    enum Look { case open, chosen }

    init(gate: GhostGate, virtual: Bool, look: Look, hue: DoorHue = .blood) {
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
        }
        // L'ingresso che si sta regolando resta vuoto: bisogna vedere lo stipite vero per farlo combaciare.
        if look == .open || virtual { addVortex(size: [gate.width, height], middle: base + height / 2, hue: hue) }

        func tint(_ strength: Float, white: Float = 0) -> UIColor {
            UIColor(simd_min(hue.core * strength * (1 - white) + white, SIMD3(repeating: 1)))
        }
        // Un colore scuro da solo si perderebbe contro un muro in ombra: il filo al centro resta vivo e
        // l'alone sfuma attorno, a strati, perche' qui non c'e' nessun filtro che lo allarghi.
        let layers: [(half: Float, color: UIColor, opacity: Float)] = switch look {
        case .open: [(0.070, tint(0.56), 0.16), (0.040, tint(0.68), 0.30), (0.020, tint(0.65), 0.80), (0.005, tint(1), 1)]
        case .chosen: [(0.095, tint(0.8), 0.26), (0.055, tint(1), 0.50), (0.028, tint(1.18), 0.90), (0.010, tint(1, white: 0.75), 1)]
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

    /// Fondo nero e due spirali. Il fondo sta appena davanti alla soglia: quello che il fantasma non ha ancora
    /// fatto passare resta dietro, e sembra uscire dal buio.
    private func addVortex(size: SIMD2<Float>, middle: Float, hue: DoorHue) {
        let dark = ModelEntity(mesh: .generateBox(size: [size.x, size.y, 0.001]), materials: [UnlitMaterial(color: .black)])
        dark.position = [0, middle, 0.005]
        root.addChild(dark)
        // La misura della porta sta sul genitore: il disco gira tondo e solo dopo si allunga, senza uscire dal vano.
        let frame = Entity()
        frame.position = [0, middle, 0]
        frame.scale = [size.x / 2, size.y / 2, 1]
        root.addChild(frame)
        func disc(_ entity: ModelEntity, _ texture: TextureResource?, _ tone: SIMD3<Float>, depth: Float, clear: Bool) {
            guard let texture, let mesh = Self.disc else { return }
            var material = UnlitMaterial()
            material.color = .init(tint: UIColor(simd_min(tone, SIMD3(repeating: 1))), texture: .init(texture))
            if clear { material.blending = .transparent(opacity: .init(floatLiteral: 0.6)) }
            entity.model = ModelComponent(mesh: mesh, materials: [material])
            entity.position.z = depth
            // Il simulatore lo disegnerebbe come un quadrato pieno.
            entity.name = "ghostSurface"
            frame.addChild(entity)
        }
        disc(swirl, Self.swirlTexture, hue.core * 1.05 + 0.02, depth: 0.007, clear: false)
        disc(wisp, Self.wispTexture, hue.core * 0.6 + 0.4, depth: 0.009, clear: true)
        turn(0)
    }

    /// Le due spirali vanno a velocita' diverse: con una sola si vedrebbe girare un'immagine.
    func turn(_ time: Double) {
        guard swirl.model != nil else { return }
        let still = GamePreferences.shared.reduceEffects || UIAccessibility.isReduceMotionEnabled
        func angle(_ speed: Double) -> Float { still ? 0 : -Float((time * speed).truncatingRemainder(dividingBy: 2 * .pi)) }
        swirl.orientation = simd_quatf(angle: angle(0.9), axis: [0, 0, 1])
        wisp.orientation = simd_quatf(angle: angle(1.6), axis: [0, 0, 1])
    }

    private static let swirlTexture = texture("vortex")
    private static let wispTexture = texture("vortex_wisp")
    private static func texture(_ name: String) -> TextureResource? {
        guard let image = ArtShelf.image(name)?.cgImage else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .color))
    }

    /// Un cerchio di raggio uno: un quadrato, girando, uscirebbe coi vertici dalla cornice.
    private static let disc: MeshResource? = makeDisc()
    private static func makeDisc() -> MeshResource? {
        let segments = 48
        var positions: [SIMD3<Float>] = [.zero]
        var places: [SIMD2<Float>] = [SIMD2(0.5, 0.5)]
        var corners: [UInt32] = []
        for index in 0..<segments {
            let angle: Float = Float(index) * 2 * .pi / Float(segments)
            let x: Float = cos(angle), y: Float = sin(angle)
            positions.append(SIMD3(x, y, 0))
            places.append(SIMD2(x * 0.5 + 0.5, y * 0.5 + 0.5))
            let next = (index + 1) % segments
            corners += [0, UInt32(index + 1), UInt32(next + 1)]
        }
        var descriptor = MeshDescriptor(name: "vortex")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals([SIMD3<Float>](repeating: SIMD3(0, 0, 1), count: positions.count))
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(places)
        descriptor.primitives = .triangles(corners)
        return try? MeshResource.generate(from: [descriptor])
    }

    func show(in view: ARView) { view.scene.addAnchor(root) }
    func remove() { root.removeFromParent() }
}
