import RealityKit
import UIKit
import VectorARCore
import simd

/// Il lenzuolo visibile. La forma arriva da GhostCloth: qui si copiano i
/// vertici sulla scheda grafica e si aggiungono volto, fori e ombra.
@MainActor
final class GhostVisual {
    private struct Vertex {
        var position: SIMD3<Float>
        var normal: SIMD3<Float>
        var uv: SIMD2<Float>
    }

    /// Ellisse nera appoggiata alla stoffa: segue le pieghe perche' ogni
    /// punto del bordo e' ancorato al lenzuolo, non a un piano.
    private struct Patch {
        static let rim = 24
        let anchors: [GhostCloth.Anchor]
        let offset: Float

        init(cloth: GhostCloth, center: SIMD2<Float>, size: SIMD2<Float>, turn: Float, ragged: Float, offset: Float) {
            var result = [cloth.anchor(at: center)]
            for index in 0..<Self.rim {
                let t = Float(index) / Float(Self.rim) * 2 * .pi
                let edge = 1 + ragged * (sin(t * 3 + center.x * 90) + 0.6 * sin(t * 7))
                let x = cos(t) * size.x * edge
                let y = sin(t) * size.y * edge
                result.append(cloth.anchor(at: center + SIMD2<Float>(x * cos(turn) - y * sin(turn),
                                                                    x * sin(turn) + y * cos(turn))))
            }
            anchors = result
            self.offset = offset
        }
    }

    private static let maxHoles = 5
    private static let mouthSteps = 6
    private static let eyes = [SIMD2<Float>(-0.066, 0.215), SIMD2<Float>(0.066, 0.215)]
    private static var fabric: TextureResource?
    private static var shade: TextureResource?

    let root = AnchorEntity(world: SIMD3<Float>.zero)
    private(set) var cloth: GhostCloth
    private let sheet = ModelEntity()
    private let marks = ModelEntity()
    private let shadow = ModelEntity()
    private var pupils: [ModelEntity] = []
    private let sheetMesh: LowLevelMesh
    private let marksMesh: LowLevelMesh
    private let eyePatches: [Patch]
    private let mouths: [Patch]
    private var holes: [Patch] = []
    private var mouthOpen: Float = 0
    private let floor: Float

    /// Un lenzuolo gia' a riposo, da copiare per tutto il gruppo: prepararne uno
    /// per fantasma allungherebbe l'attesa a ogni partita.
    static func restingCloth(pose: GhostPose, floor: Float) -> GhostCloth {
        #if DEBUG
        // Senza ottimizzazioni la griglia piena non reggerebbe il simulatore.
        let side = 25
        #else
        let side = 41
        #endif
        var cloth = GhostCloth(side: side, pose: pose)
        cloth.settle(pose: pose, floor: floor, seconds: 1)
        return cloth
    }

    init(cloth: GhostCloth, floor: Float) throws {
        self.floor = floor
        self.cloth = cloth

        eyePatches = Self.eyes.map {
            Patch(cloth: cloth, center: $0, size: [0.034, 0.050], turn: $0.x < 0 ? 0.30 : -0.30, ragged: 0.05, offset: 0.006)
        }
        mouths = (0..<Self.mouthSteps).map { index in
            let open = Float(index) / Float(Self.mouthSteps - 1)
            return Patch(cloth: cloth, center: [0, 0.325], size: [0.022 + 0.012 * open, 0.018 + 0.042 * open],
                         turn: 0, ragged: 0.08, offset: 0.006)
        }

        sheetMesh = try Self.makeMesh(vertices: cloth.positions.count, indices: cloth.triangles)
        let patches = Self.eyes.count + 1 + Self.maxHoles
        var fans: [UInt32] = []
        for patch in 0..<patches {
            let base = UInt32(patch * (Patch.rim + 1))
            for index in 0..<UInt32(Patch.rim) {
                fans += [base, base + 1 + index, base + 1 + (index + 1) % UInt32(Patch.rim)]
            }
        }
        marksMesh = try Self.makeMesh(vertices: patches * (Patch.rim + 1), indices: fans)

        var material = PhysicallyBasedMaterial()
        if Self.fabric == nil { Self.fabric = Self.makeFabric() }
        if let fabric = Self.fabric {
            material.baseColor = .init(tint: .white, texture: .init(fabric))
        } else {
            material.baseColor = .init(tint: UIColor(red: 0.80, green: 0.78, blue: 0.72, alpha: 1))
        }
        material.roughness = .init(floatLiteral: 0.95)
        material.metallic = .init(floatLiteral: 0)
        material.faceCulling = .none
        sheet.name = "ghostSurface"
        sheet.model = ModelComponent(mesh: try MeshResource(from: sheetMesh), materials: [material])

        var black = UnlitMaterial(color: UIColor(white: 0.01, alpha: 1))
        black.faceCulling = .none
        marks.name = "ghostSurface"
        marks.model = ModelComponent(mesh: try MeshResource(from: marksMesh), materials: [black])

        if Self.shade == nil { Self.shade = Self.makeShade() }
        if let shade = Self.shade {
            var dark = UnlitMaterial()
            dark.color = .init(tint: .white, texture: .init(shade))
            dark.blending = .transparent(opacity: .init(floatLiteral: 1))
            shadow.model = ModelComponent(mesh: .generatePlane(width: 1.25, depth: 1.25), materials: [dark])
        }
        shadow.name = "ghostSurface"

        let ember = UnlitMaterial(color: UIColor(red: 0.72, green: 0.90, blue: 1, alpha: 1))
        pupils = Self.eyes.map { _ in
            let pupil = ModelEntity(mesh: .generateSphere(radius: 0.007), materials: [ember])
            pupil.name = "ghostSurface"
            return pupil
        }
        root.name = "ghost"
        for child in [sheet, marks, shadow] + pupils { root.addChild(child) }
        upload(menace: 0)
    }

    /// La stoffa la muove GhostTrial, per tutti i fantasmi insieme.
    func step(_ dt: Float, ghost: Ghost, cloth next: GhostCloth) {
        cloth = next
        mouthOpen += (max(0.12, ghost.menace) - mouthOpen) * (1 - exp(-10 * dt))
    }

    /// Dopo tutti i passi del fotogramma: la copia sulla GPU si fa una volta sola.
    func render(ghost: Ghost) {
        upload(menace: ghost.menace)
        root.components.set(OpacityComponent(opacity: ghost.opacity))
    }

    func shot(at point: SIMD3<Float>, direction: SIMD3<Float>) {
        let sheetPoint = cloth.sheetPoint(near: point, facing: direction)
        if holes.count == Self.maxHoles { holes.removeFirst() }
        holes.append(Patch(cloth: cloth, center: sheetPoint, size: [0.020, 0.020], turn: 0, ragged: 0.16, offset: 0.005))
        cloth.push(at: point, velocity: direction * 3.2)
    }

    func die() {
        cloth.collapse()
        for pupil in pupils { pupil.isEnabled = false }
    }

    func remove() { root.removeFromParent() }

    #if targetEnvironment(simulator)
    /// Facce per il disegno di controllo della CI, dove RealityKit mostra solo lo sfondo.
    var projectedFaces: [(points: [SIMD3<Float>], light: Float)] {
        var result: [(points: [SIMD3<Float>], light: Float)] = []
        let sun = simd_normalize(SIMD3<Float>(0.5, 0.8, 0.6))
        for index in stride(from: 0, to: cloth.triangles.count, by: 3) {
            let ids = (0..<3).map { Int(cloth.triangles[index + $0]) }
            let normal = (cloth.normals[ids[0]] + cloth.normals[ids[1]] + cloth.normals[ids[2]]) / 3
            result.append((ids.map { cloth.positions[$0] }, 0.45 + 0.5 * max(0, simd_dot(normal, sun))))
        }
        for patch in eyePatches + [mouth] {
            let points = patch.anchors.dropFirst().map { cloth.surface($0, offset: 0.012) }
            result.append((points, 0))
        }
        return result
    }
    #endif

    private var mouth: Patch {
        mouths[min(Self.mouthSteps - 1, max(0, Int((mouthOpen * Float(Self.mouthSteps - 1)).rounded())))]
    }

    private func upload(menace: Float) {
        var low = SIMD3<Float>(repeating: .infinity)
        var high = -low
        sheetMesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for k in cloth.positions.indices {
                let position = cloth.positions[k]
                low = simd_min(low, position)
                high = simd_max(high, position)
                let sheetUV = cloth.rest[k] / (2 * GhostCloth.sheetExtent)
                // RealityKit conta la V dal basso, l'immagine dall'alto.
                let uv = SIMD2<Float>(0.5 + sheetUV.x, 0.5 - sheetUV.y)
                vertices[k] = Vertex(position: position, normal: cloth.normals[k], uv: uv)
            }
        }
        let bounds = BoundingBox(min: low - 0.02, max: high + 0.02)
        Self.setPart(sheetMesh, count: cloth.triangles.count, bounds: bounds)

        var patches = eyePatches
        patches.append(mouth)
        patches += holes
        let stride = Patch.rim + 1
        marksMesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for (index, patch) in patches.enumerated() {
                for (corner, anchor) in patch.anchors.enumerated() {
                    vertices[index * stride + corner] = Vertex(position: cloth.surface(anchor, offset: patch.offset),
                                                               normal: [0, 0, 1], uv: .zero)
                }
            }
        }
        Self.setPart(marksMesh, count: patches.count * Patch.rim * 3, bounds: bounds)

        for (pupil, patch) in zip(pupils, eyePatches) {
            pupil.position = cloth.surface(patch.anchors[0], offset: 0.007)
            pupil.scale = SIMD3(repeating: 0.35 + 0.85 * menace)
        }
        let middle = (low + high) / 2
        shadow.position = [middle.x, floor + 0.012, middle.z]
    }

    private static func setPart(_ mesh: LowLevelMesh, count: Int, bounds: BoundingBox) {
        mesh.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: count, topology: .triangle,
                                                 materialIndex: 0, bounds: bounds)])
    }

    private static func makeMesh(vertices: Int, indices: [UInt32]) throws -> LowLevelMesh {
        var layout = LowLevelMesh.Descriptor()
        layout.vertexCapacity = vertices
        layout.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: 0),
            .init(semantic: .normal, format: .float3, offset: 16),
            .init(semantic: .uv0, format: .float2, offset: 32)
        ]
        layout.vertexLayouts = [.init(bufferIndex: 0, bufferStride: MemoryLayout<Vertex>.stride)]
        layout.indexCapacity = indices.count
        layout.indexType = .uint32
        let mesh = try LowLevelMesh(descriptor: layout)
        mesh.withUnsafeMutableIndices { raw in
            indices.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
        return mesh
    }

    /// Stoffa vecchia: macchie, orlo sporco e trama appena percettibile.
    private static func makeFabric() -> TextureResource? {
        let size = 1024
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var seed: UInt64 = 0x5EED
        func random() -> CGFloat {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return CGFloat((seed >> 40) & 0xFFFF) / 65_535
        }
        let extent = CGFloat(size)
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            let canvas = context.cgContext
            canvas.setFillColor(UIColor(red: 0.81, green: 0.79, blue: 0.74, alpha: 1).cgColor)
            canvas.fill(CGRect(x: 0, y: 0, width: size, height: size))
            func stain(_ center: CGPoint, _ radius: CGFloat, from: CGFloat = 0, _ inner: UIColor, _ outer: UIColor) {
                guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                                colors: [inner.cgColor, outer.cgColor] as CFArray, locations: [0, 1]) else { return }
                canvas.drawRadialGradient(gradient, startCenter: center, startRadius: from, endCenter: center,
                                          endRadius: radius, options: from > 0 ? .drawsAfterEndLocation : [])
            }
            let brown = UIColor(red: 0.36, green: 0.29, blue: 0.19, alpha: 1)
            for _ in 0..<260 {
                let center = CGPoint(x: random() * extent, y: random() * extent)
                let away = hypot(center.x - extent / 2, center.y - extent / 2) / extent * 2
                stain(center, 20 + random() * 110, brown.withAlphaComponent(0.05 + 0.13 * away * random()),
                      brown.withAlphaComponent(0))
            }
            let soot = UIColor(red: 0.16, green: 0.12, blue: 0.09, alpha: 1)
            stain(CGPoint(x: extent / 2, y: extent / 2), extent * 0.55, from: extent * 0.33,
                  soot.withAlphaComponent(0), soot.withAlphaComponent(0.75))
            // Occhiaie: il nero del foro sfuma nella stoffa invece di sembrare un adesivo.
            for eye in eyes {
                let scale = extent / CGFloat(2 * GhostCloth.sheetExtent)
                stain(CGPoint(x: extent / 2 + CGFloat(eye.x) * scale, y: extent / 2 + CGFloat(eye.y) * scale),
                      0.085 * scale, soot.withAlphaComponent(0.62), soot.withAlphaComponent(0))
            }
            canvas.setLineWidth(1)
            for line in Swift.stride(from: 0, to: size, by: 3) {
                canvas.setStrokeColor(UIColor(white: 0, alpha: 0.02 + 0.03 * random()).cgColor)
                canvas.move(to: CGPoint(x: line, y: 0))
                canvas.addLine(to: CGPoint(x: line, y: size))
                canvas.move(to: CGPoint(x: 0, y: line))
                canvas.addLine(to: CGPoint(x: size, y: line))
                canvas.strokePath()
            }
        }
        guard let pixels = image.cgImage else { return nil }
        return try? TextureResource.generate(from: pixels, options: .init(semantic: .color))
    }

    private static func makeShade() -> TextureResource? {
        let size = 128
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: [UIColor(white: 0, alpha: 0.55).cgColor,
                                                     UIColor(white: 0, alpha: 0).cgColor] as CFArray,
                                            locations: [0, 1]) else { return }
            let center = CGPoint(x: size / 2, y: size / 2)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                                 endRadius: CGFloat(size / 2), options: [])
        }
        guard let pixels = image.cgImage else { return nil }
        return try? TextureResource.generate(from: pixels, options: .init(semantic: .color))
    }
}
