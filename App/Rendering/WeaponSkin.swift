import RealityKit
import UIKit
import VectorARCore
import os
import simd

extension UIColor {
    convenience init(_ color: SIMD3<Float>) {
        self.init(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1)
    }
}

/// La vernice sul modello dell'arma: il disegno in grigio di paint_maps.py moltiplicato per la tinta.
/// Graffi, giunti e rilievo restano quelli veri; vetri, cartucce e pezzi aggiunti non si toccano.
@MainActor
enum WeaponSkin {
    private static let logger = Logger(subsystem: "it.vectorar.game", category: "WeaponSkin")
    private static var textures: [String: TextureResource] = [:]
    private static var recent: [String] = []
    /// Le pelli da verniciare: le stesse di `SKINS` in paint_maps.py.
    private static let skins: [WeaponKind: [Int]] = [.ar556: [0, 1], .lx1: [0, 7], .smg9: [0, 1], .sg12: [1]]

    static func apply(_ paint: WeaponPaint, to asset: Entity, kind: WeaponKind) async {
        guard paint != .original else { return }
        var painted = 0
        for skin in skins[kind] ?? [0] {
            guard let texture = await texture(paint, "\(kind.rawValue)_Skin\(skin)") else { continue }
            painted += cover(asset, suffix: "_Skin\(skin)", paint: paint, texture: texture)
        }
        // Nel simulatore i modelli si caricano ma non si disegnano: una vernice a vuoto si scopre solo cosi'.
        assert(painted > 0, "Vernice senza parti: \(kind.rawValue)")
        if painted == 0 { logger.error("No painted part: \(kind.rawValue, privacy: .public)") }
    }

    private static func cover(_ entity: Entity, suffix: String, paint: WeaponPaint, texture: TextureResource) -> Int {
        var count = 0
        if entity.name.hasSuffix(suffix), var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                var result = material as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
                result.baseColor = .init(tint: .white, texture: .init(texture))
                result.roughness = .init(floatLiteral: paint.roughness)
                result.metallic = .init(floatLiteral: paint.metallic)
                if paint.glow > 0 {
                    result.emissiveColor = .init(color: .white, texture: .init(texture))
                    result.emissiveIntensity = paint.glow
                }
                return result
            }
            entity.components.set(model)
            count = 1
        }
        for child in entity.children { count += cover(child, suffix: suffix, paint: paint, texture: texture) }
        return count
    }

    private static func texture(_ paint: WeaponPaint, _ name: String) async -> TextureResource? {
        let key = "\(name).\(paint.rawValue)"
        recent.removeAll { $0 == key }
        recent.append(key)
        // Quattro armi in mano al massimo, due pelli l'una: di piu' occuperebbe memoria per niente.
        while recent.count > 8 { textures[recent.removeFirst()] = nil }
        if let texture = textures[key] { return texture }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "WeaponPaint")
                ?? Bundle.main.url(forResource: name, withExtension: "jpg") else {
            logger.error("Missing paint map: \(name, privacy: .public)")
            return nil
        }
        // Un milione di punti: lontano dal filo che disegna.
        guard let image = await Task.detached(priority: .userInitiated, operation: { Self.compose(url, paint) }).value?.cgImage,
              let texture = try? await TextureResource(image: image, options: .init(semantic: .color)) else { return nil }
        if recent.contains(key) { textures[key] = texture }
        return texture
    }

    nonisolated private static func compose(_ url: URL, _ paint: WeaponPaint) -> UIImage? {
        guard let detail = UIImage(contentsOfFile: url.path)?.cgImage else { return nil }
        let size = detail.width
        var light = [UInt8](repeating: 0, count: size * size)
        let drawn = light.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(detail, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard drawn, let color = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        // La mimetica ha macchie larghe: calcolarla su un quarto dei punti non si nota.
        let coarse = paint.tones.count > 1 ? size / 2 : 1
        var tones = [SIMD3<Float>](repeating: .zero, count: coarse * coarse)
        for y in 0..<coarse {
            for x in 0..<coarse { tones[y * coarse + x] = paint.tone(Float(x) / Float(coarse), Float(y) / Float(coarse)) }
        }
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            let row = y * coarse / size * coarse
            for x in 0..<size {
                let index = y * size + x
                let value = tones[row + x * coarse / size] * (Float(light[index]) * 1.28)
                pixels[index * 4] = UInt8(min(255, value.x))
                pixels[index * 4 + 1] = UInt8(min(255, value.y))
                pixels[index * 4 + 2] = UInt8(min(255, value.z))
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: color,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }
}
