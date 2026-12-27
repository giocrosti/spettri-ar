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
    private var mouths: [GhostKind: [Patch]] = [:]
    private var kind = GhostKind.shroud
    private var cloths: [GhostKind: PhysicallyBasedMaterial] = [:]
    private var embers: [GhostKind: UnlitMaterial] = [:]
    private var holes: [Patch] = []
    private var tears: [Patch] = []
    /// Strappi sul davanti, dove li vede chi spara: petto, fianchi e pancia.
    private static let rips: [(center: SIMD2<Float>, turn: Float)] = [([0.17, 0.56], 0.35), ([-0.20, 0.70], -0.30), ([0.06, 0.86], 0.12), ([-0.12, 0.50], -0.55)]
    private var mouthOpen: Float = 0
    private var lit = true
    /// Finche' esce dal varco, tutto cio' che sta oltre la soglia non si disegna.
    private var threshold: GhostGate?
    private var shownTriangles: [UInt32]
    private var floor: Float
    /// Un fantasmino e' un lenzuolo intero in un mondo ingrandito: qui si riporta alla sua taglia.
    private let scale: Float
    private var sheetPart = Part()
    private var marksPart = Part()

    /// Cambiare i dati della maglia a ogni fotogramma costa a RealityKit piu' che spostare i punti:
    /// l'ingombro si dichiara largo, e si aggiorna solo quando il fantasma ne esce.
    private struct Part {
        private var count = -1
        private var bounds = BoundingBox()

        @MainActor mutating func set(_ mesh: LowLevelMesh, count next: Int, low: SIMD3<Float>, high: SIMD3<Float>) {
            let inside = all(low .>= bounds.min) && all(high .<= bounds.max)
            guard next != count || !inside else { return }
            if !inside { bounds = BoundingBox(min: low - 0.6, max: high + 0.6) }
            count = next
            mesh.parts.replaceAll([LowLevelMesh.Part(indexOffset: 0, indexCount: next, topology: .triangle,
                                                     materialIndex: 0, bounds: bounds)])
        }
    }

    /// Un lenzuolo gia' a riposo, da copiare per tutto il gruppo: prepararne uno
    /// per fantasma allungherebbe l'attesa a ogni partita.
    /// I fantasmini ne usano una piu' rada: alti mezzo metro, la differenza non si vede.
    static func restingCloth(pose: GhostPose, floor: Float, small: Bool = false) -> GhostCloth {
        #if DEBUG
        // Senza ottimizzazioni la griglia piena non reggerebbe il simulatore.
        let side = small ? 15 : 25
        #else
        let side = small ? 17 : 31
        #endif
        var cloth = GhostCloth(side: side, pose: pose)
        cloth.settle(pose: pose, floor: floor, seconds: 1)
        return cloth
    }

    init(cloth: GhostCloth, gate: GhostGate, scale: Float = 1) throws {
        self.scale = scale
        floor = gate.center.y / scale
        threshold = scale == 1 ? gate : nil
        shownTriangles = cloth.triangles
        self.cloth = cloth

        eyePatches = Self.eyes.map {
            Patch(cloth: cloth, center: $0, size: [0.034, 0.050], turn: $0.x < 0 ? 0.30 : -0.30, ragged: 0.05, offset: 0.006)
        }
        // Quella dell'urlatore si spalanca fino al petto: si deve riconoscere da lontano.
        for (kind, center, small, large) in [(GhostKind.shroud, SIMD2<Float>(0, 0.325), SIMD2<Float>(0.022, 0.018), SIMD2<Float>(0.034, 0.060)),
                                             (.screamer, SIMD2<Float>(0, 0.360), SIMD2<Float>(0.036, 0.040), SIMD2<Float>(0.062, 0.120)),
                                             (.crimson, SIMD2<Float>(0, 0.340), SIMD2<Float>(0.052, 0.014), SIMD2<Float>(0.066, 0.070)),
                                             (.mini, SIMD2<Float>(0, 0.325), SIMD2<Float>(0.030, 0.026), SIMD2<Float>(0.040, 0.066))] {
            mouths[kind] = (0..<Self.mouthSteps).map { index in
                let open = Float(index) / Float(Self.mouthSteps - 1)
                return Patch(cloth: cloth, center: center, size: small + (large - small) * open,
                             turn: 0, ragged: 0.08, offset: 0.006)
            }
        }

        sheetMesh = try Self.makeMesh(vertices: cloth.positions.count, indices: cloth.triangles)
        let patches = Self.eyes.count + 1 + Self.maxHoles + GhostWear.tears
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
        var burnt = material
        burnt.baseColor.tint = Self.color(Self.tints[.screamer] ?? .one)
        var blood = material
        blood.baseColor.tint = Self.color(Self.tints[.crimson] ?? .one)
        var pale = material
        pale.baseColor.tint = Self.color(Self.tints[.mini] ?? .one)
        cloths = [.shroud: material, .screamer: burnt, .crimson: blood, .mini: pale]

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

        embers = Self.glows.mapValues { UnlitMaterial(color: Self.color($0)) }
        let ember = embers[.shroud] ?? UnlitMaterial(color: .white)
        pupils = Self.eyes.map { _ in
            let pupil = ModelEntity(mesh: .generateSphere(radius: 0.007), materials: [ember])
            pupil.name = "ghostSurface"
            return pupil
        }
        root.name = "ghost"
        root.scale = SIMD3(repeating: scale)
        for child in [sheet, marks, shadow] + pupils { root.addChild(child) }
        upload(menace: 0)
    }

    /// Rimette in scena lo stesso lenzuolo per un altro fantasma: crearne uno a ogni
    /// ingresso fermerebbe il gioco proprio mentre qualcosa sta entrando.
    /// Senza `gate` compare gia' dentro casa, tutto intero.
    func recast(cloth next: GhostCloth, gate: GhostGate?, floor: Float, kind: GhostKind) {
        cloth = next
        threshold = scale == 1 ? gate : nil
        self.floor = floor / scale
        if threshold == nil { show(next.triangles) }
        holes = []
        tears = []
        lit = true
        mouthOpen = 0
        self.kind = kind
        if let material = cloths[kind] { sheet.model?.materials = [material] }
        if let ember = embers[kind] { for pupil in pupils { pupil.model?.materials = [ember] } }
        root.components.remove(OpacityComponent.self)
        upload(menace: 0)
    }

    /// La stoffa la muove GhostTrial, per tutti i fantasmi insieme.
    func replaceCloth(_ next: GhostCloth) { cloth = next }

    /// Una volta per fotogramma. `blend` dice a che punto si e' fra due passi della stoffa.
    func render(ghost: Ghost, blend: Float, elapsed: Float) {
        mouthOpen += (max(0.12, ghost.menace) - mouthOpen) * (1 - exp(-10 * elapsed))
        cloth.present(blend)
        if let gate = threshold, ghost.phase != .emerging, ghost.phase != .dying,
           cloth.positions.allSatisfy({ gate.side(of: $0) >= 0 }) {
            threshold = nil
            show(cloth.triangles)
        }
        upload(menace: ghost.menace)
        // Anche a opacita' piena il componente manda tutto fra le superfici trasparenti, piu' care.
        if ghost.opacity < 1 { root.components.set(OpacityComponent(opacity: ghost.opacity)) }
    }

    func shot(at place: SIMD3<Float>, direction: SIMD3<Float>) {
        let point = place / scale
        let sheetPoint = cloth.sheetPoint(near: point, facing: direction)
        if holes.count == Self.maxHoles { holes.removeFirst() }
        holes.append(Patch(cloth: cloth, center: sheetPoint, size: [0.020, 0.020], turn: 0, ragged: 0.16, offset: 0.005))
        cloth.push(at: point, velocity: direction * 3.2)
    }

    /// Piu' e' vicino a cadere, piu' la stoffa e' scura e a brandelli.
    func wear(_ wear: GhostWear) {
        guard wear.torn > tears.count else { return }
        for rip in Self.rips[tears.count..<min(wear.torn, Self.rips.count)] {
            tears.append(Patch(cloth: cloth, center: rip.center, size: [0.017, 0.105], turn: rip.turn, ragged: 0.28, offset: 0.005))
        }
        guard var material = cloths[kind] else { return }
        let tint = Self.tints[kind] ?? [1, 1, 1]
        material.baseColor.tint = Self.color(tint * wear.tone)
        sheet.model?.materials = [material]
    }

    /// Gli occhi accesi, nella stanza: al buio si vedono anche fuori dalla torcia.
    func gaze() -> [DarkEye] {
        guard lit, root.isEnabled else { return [] }
        return pupils.filter(\.isEnabled).map { pupil in
            DarkEye(place: pupil.position * scale, radius: 0.0075 * pupil.scale.x * scale + 0.003, color: Self.glows[kind] ?? [1, 1, 1])
        }
    }

    private static let tints: [GhostKind: SIMD3<Float>] = [.shroud: [1, 1, 1], .screamer: [0.40, 0.37, 0.42],
                                                           .crimson: [0.50, 0.035, 0.04], .mini: [0.95, 0.72, 0.70]]
    private static let glows: [GhostKind: SIMD3<Float>] = [.shroud: [0.72, 0.90, 1], .screamer: [1, 0.42, 0.22],
                                                           .crimson: [1, 0.86, 0.30], .mini: [1, 0.30, 0.22]]
    private static func color(_ value: SIMD3<Float>) -> UIColor {
        UIColor(red: CGFloat(value.x), green: CGFloat(value.y), blue: CGFloat(value.z), alpha: 1)
    }

    func die() {
        cloth.collapse()
        lit = false
    }

    func remove() { root.removeFromParent() }

    #if targetEnvironment(simulator)
    /// Facce per il disegno di controllo della CI, dove RealityKit mostra solo lo sfondo.
    var projectedFaces: [(points: [SIMD3<Float>], light: Float)] {
        var result: [(points: [SIMD3<Float>], light: Float)] = []
        let sun = simd_normalize(SIMD3<Float>(0.5, 0.8, 0.6))
        for index in stride(from: 0, to: shownTriangles.count, by: 3) {
            let ids = (0..<3).map { Int(shownTriangles[index + $0]) }
            let normal = (cloth.normals[ids[0]] + cloth.normals[ids[1]] + cloth.normals[ids[2]]) / 3
            result.append((ids.map { trimmed(cloth.positions[$0]) * scale }, (0.45 + 0.5 * max(0, simd_dot(normal, sun))) * (kind == .screamer ? 0.45 : 1) * (1 - 0.13 * Float(tears.count))))
        }
        for patch in eyePatches + [mouth] + tears where inside(cloth.surface(patch.anchors[0], offset: 0)) {
            let points = patch.anchors.dropFirst().map { cloth.surface($0, offset: 0.012) * scale }
            result.append((points, 0))
        }
        return result
    }

    /// Il disegno di controllo colora la stoffa come il materiale vero.
    var tone: SIMD3<Float> { kind == .crimson ? [0.62, 0.10, 0.10] : kind == .mini ? [0.95, 0.72, 0.70] : [1, 1, 1] }
    #endif

    private var mouth: Patch {
        (mouths[kind] ?? [])[min(Self.mouthSteps - 1, max(0, Int((mouthOpen * Float(Self.mouthSteps - 1)).rounded())))]
    }

    private func inside(_ point: SIMD3<Float>) -> Bool { threshold.map { $0.side(of: point) >= 0 } ?? true }

    /// I punti oltre la soglia si fermano sul suo piano: il taglio segue la porta.
    private func trimmed(_ point: SIMD3<Float>) -> SIMD3<Float> {
        guard let gate = threshold else { return point }
        return point - gate.normal * min(0, gate.side(of: point))
    }

    private func show(_ triangles: [UInt32]) {
        shownTriangles = triangles
        sheet.isEnabled = !triangles.isEmpty
        guard !triangles.isEmpty else { return }
        sheetMesh.withUnsafeMutableIndices { raw in
            triangles.withUnsafeBytes { raw.copyMemory(from: $0) }
        }
    }

    private func trimTriangles() {
        guard threshold != nil else { return }
        let front = cloth.positions.map { inside($0) }
        var kept: [UInt32] = []
        kept.reserveCapacity(cloth.triangles.count)
        for index in stride(from: 0, to: cloth.triangles.count, by: 3) {
            let a = cloth.triangles[index], b = cloth.triangles[index + 1], c = cloth.triangles[index + 2]
            if front[Int(a)] || front[Int(b)] || front[Int(c)] { kept += [a, b, c] }
        }
        show(kept)
    }

    private func upload(menace: Float) {
        trimTriangles()
        var low = SIMD3<Float>(repeating: .infinity)
        var high = -low
        sheetMesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for k in cloth.positions.indices {
                let position = trimmed(cloth.positions[k])
                low = simd_min(low, position)
                high = simd_max(high, position)
                let sheetUV = cloth.rest[k] / (2 * GhostCloth.sheetExtent)
                // RealityKit conta la V dal basso, l'immagine dall'alto.
                let uv = SIMD2<Float>(0.5 + sheetUV.x, 0.5 - sheetUV.y)
                vertices[k] = Vertex(position: position, normal: cloth.normals[k], uv: uv)
            }
        }
        if !shownTriangles.isEmpty { sheetPart.set(sheetMesh, count: shownTriangles.count, low: low - 0.02, high: high + 0.02) }

        var patches = eyePatches
        patches.append(mouth)
        patches += holes
        patches += tears
        let stride = Patch.rim + 1
        marksMesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
            let vertices = raw.bindMemory(to: Vertex.self)
            for (index, patch) in patches.enumerated() {
                let center = trimmed(cloth.surface(patch.anchors[0], offset: 0))
                let visible = inside(cloth.surface(patch.anchors[0], offset: 0))
                for (corner, anchor) in patch.anchors.enumerated() {
                    let point = visible ? trimmed(cloth.surface(anchor, offset: patch.offset)) : center
                    vertices[index * stride + corner] = Vertex(position: point,
                                                               normal: [0, 0, 1], uv: .zero)
                }
            }
        }
        marksPart.set(marksMesh, count: patches.count * Patch.rim * 3, low: low - 0.02, high: high + 0.02)

        for (pupil, patch) in zip(pupils, eyePatches) {
            pupil.position = cloth.surface(patch.anchors[0], offset: 0.007)
            pupil.scale = SIMD3(repeating: 0.35 + 0.85 * menace)
            pupil.isEnabled = lit && inside(pupil.position)
        }
        let middle = (low + high) / 2
        shadow.position = [middle.x, floor + 0.012, middle.z]
        // L'ombra cresce con quanto e' gia' entrato, o lo annuncerebbe prima della porta.
        let entered = threshold.map { min(1, max(0.001, $0.side(of: middle) / 0.5)) } ?? 1
        shadow.scale = [entered, 1, entered]
        shadow.isEnabled = entered > 0.01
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
