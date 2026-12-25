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

/// La vernice sul modello dell'arma. Copre solo i pezzi scelti da paint_maps.py: canna, slitte, viti e
/// caricatore tengono la texture vera, e un'arma tutta di un colore sembrerebbe finta.
@MainActor
enum WeaponSkin {
    @MainActor private struct Coat { let base: TextureResource, roughness: TextureResource, metallic: TextureResource, glow: TextureResource? }

    private static let logger = Logger(subsystem: "it.vectorar.game", category: "WeaponSkin")
    private static var coats: [String: Coat] = [:]
    private static var recent: [String] = []
    /// Quelle in lavorazione: chi arriva nel frattempo aspetta la stessa invece di rifarla.
    private static var working: [String: Task<Coat?, Never>] = [:]
    /// Le pelli con pezzi da verniciare; di solito e' una sola.
    private static let skins: [WeaponKind: [Int]] = [.ar556: [0, 1], .smg9: [1], .sg12: [1]]

    static func file(_ name: String, _ type: String, in folder: String = "WeaponPaint") -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: folder) ?? Bundle.main.url(forResource: name, withExtension: type)
    }

    static func isReady(_ paint: WeaponPaint, kind: WeaponKind) -> Bool {
        paint == .original || (skins[kind] ?? [0]).allSatisfy { coats["\(kind.rawValue)_Skin\($0).\(paint.rawValue)"] != nil }
    }

    static func apply(_ paint: WeaponPaint, to asset: Entity, kind: WeaponKind) async {
        guard paint != .original else { return }
        var painted = 0
        for skin in skins[kind] ?? [0] {
            guard let coat = await coat(paint, kind, skin) else { continue }
            painted += cover(asset, suffix: "_Skin\(skin)", glow: paint.finish.glow, coat: coat)
        }
        // Nel simulatore i modelli si caricano ma non si disegnano: una vernice a vuoto si scopre solo cosi'.
        assert(painted > 0, "Vernice senza parti: \(kind.rawValue)")
        if painted == 0 { logger.error("No painted part: \(kind.rawValue, privacy: .public)") }
    }

    private static func cover(_ entity: Entity, suffix: String, glow: Float, coat: Coat) -> Int {
        var count = 0
        if entity.name.hasSuffix(suffix), var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { material in
                // Il rilievo resta quello del modello: cambiano colore, ruvidita', metallo e luce.
                var result = material as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
                result.baseColor = .init(tint: .white, texture: .init(coat.base))
                result.roughness = .init(scale: 1, texture: .init(coat.roughness))
                result.metallic = .init(scale: 1, texture: .init(coat.metallic))
                if let light = coat.glow {
                    result.emissiveColor = .init(texture: .init(light))
                    result.emissiveIntensity = glow
                }
                return result
            }
            entity.components.set(model)
            count = 1
        }
        for child in entity.children { count += cover(child, suffix: suffix, glow: glow, coat: coat) }
        return count
    }

    private static func coat(_ paint: WeaponPaint, _ kind: WeaponKind, _ skin: Int) async -> Coat? {
        let name = "\(kind.rawValue)_Skin\(skin)", key = "\(name).\(paint.rawValue)"
        recent.removeAll { $0 == key }
        recent.append(key)
        // Una trentina di megabyte l'una: restano solo quelle delle armi nello zaino.
        while recent.count > 5 { coats[recent.removeFirst()] = nil }
        if let coat = coats[key] { return coat }
        if let work = working[key] { return await work.value }
        let work = Task { await make(paint, kind, skin, name) }
        working[key] = work
        let coat = await work.value
        working[key] = nil
        if let coat, recent.contains(key) { coats[key] = coat }
        return coat
    }

    private static func make(_ paint: WeaponPaint, _ kind: WeaponKind, _ skin: Int, _ name: String) async -> Coat? {
        guard let weapon = file(kind.configuration.model, "usdz", in: "Weapons"), let guide = file(name, "jpg"), let wrap = file(name, "wrap"),
              let pattern = file("pattern_\(paint.rawValue)", "jpg") else {
            logger.error("Missing paint files: \(name, privacy: .public)")
            return nil
        }
        #if targetEnvironment(simulator)
        let limit = 512   // li' non si disegna, e senza ottimizzazioni quattro milioni di punti sono secondi
        #else
        let limit = 2048
        #endif
        // Milioni di punti: lontano dal filo che disegna.
        let work = Task.detached(priority: .userInitiated) {
            PaintShop.coat(weapon: weapon, skin: skin, guide: guide, wrap: wrap, pattern: pattern, paint: paint, limit: limit)
        }
        guard let drawn = await work.value,
              let base = try? await TextureResource(image: drawn.base, options: .init(semantic: .color)),
              let roughness = try? await TextureResource(image: drawn.roughness, options: .init(semantic: .raw)),
              let metallic = try? await TextureResource(image: drawn.metallic, options: .init(semantic: .raw)) else {
            logger.error("Could not paint: \(name, privacy: .public)")
            return nil
        }
        var glow: TextureResource?
        if let light = drawn.glow { glow = try? await TextureResource(image: light, options: .init(semantic: .color)) }
        return Coat(base: base, roughness: roughness, metallic: metallic, glow: glow)
    }
}
