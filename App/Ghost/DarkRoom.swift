import Metal
import RealityKit
import SwiftUI
import VectorARCore
import simd

/// Quel che al buio deve restare visibile: chi non vede da dove arrivano perde per sfortuna, non per errore.
struct DarkSign: Sendable {
    var center: SIMD3<Float>
    /// Meta' larghezza e meta' altezza, in metri e nel loro verso.
    var across: SIMD3<Float>
    var up: SIMD3<Float>
    var round = false
    /// Per i tondi: quanto del raggio resta vuoto al centro.
    var inner: Float = 0
    var color: SIMD3<Float>
}

struct DarkEye: Sendable {
    var place: SIMD3<Float>
    var radius: Float
    var color: SIMD3<Float>
}

struct DarkView: Sendable {
    /// Quanta luce resta alla stanza, da zero a uno.
    var light: Float = 1
    var torch = false
    var camera = matrix_identity_float4x4
    var floor: Float = 0
    var signs: [DarkSign] = []
    var eyes: [DarkEye] = []
}

/// Scurisce l'immagine finita dentro RealityKit, sapendo quanto e' lontano ogni punto.
/// RealityKit chiama `encode` dal suo filo di disegno: per questo la vista sta dietro un lucchetto.
final class DarkRenderer: @unchecked Sendable {
    private struct Room {
        var light = SIMD4<Float>()
        var lens = SIMD4<Float>()
        var depth = SIMD4<Float>()
        var floor = SIMD4<Float>()
        var counts = SIMD4<UInt32>()
    }

    private static let maxSigns = 20
    private static let maxEyes = 28
    private let lock = NSLock()
    private var view = DarkView()
    private var busy = 0.0
    private var frames = 0
    private var sawDepth = false
    private let pipeline: (any MTLComputePipelineState)?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        pipeline = device?.makeDefaultLibrary()?.makeFunction(name: "darkRoom").flatMap { try? device?.makeComputePipelineState(function: $0) }
    }

    var ready: Bool { pipeline != nil }

    func show(_ next: DarkView) { lock.withLock { view = next } }

    /// Per il riepilogo di fine partita: quanto lavora la scheda grafica, e se la profondita' c'e' davvero.
    var summary: String {
        lock.withLock {
            guard frames > 0 else { return "buio mai disegnato" }
            return String(format: "grafica %.1f ms", busy / Double(frames)) + (sawDepth ? "" : " · senza profondità")
        }
    }

    #if !targetEnvironment(simulator)
    @MainActor func attach(to view: ARView) { view.renderCallbacks.postProcess = callback() }
    @MainActor static func detach(from view: ARView?) { view?.renderCallbacks.postProcess = nil }

    /// Fuori dal MainActor apposta: nata li', la funzione si fermerebbe appena chiamata da un altro filo.
    private nonisolated func callback() -> (ARView.PostProcessContext) -> Void {
        { [self] context in encode(context) }
    }

    private nonisolated func encode(_ context: ARView.PostProcessContext) {
        let current = lock.withLock { view }
        guard let pipeline, let encoder = context.commandBuffer.makeComputeCommandEncoder() else {
            // Senza una copia lo schermo resterebbe nero.
            let blit = context.commandBuffer.makeBlitCommandEncoder()
            blit?.copy(from: context.sourceColorTexture, to: context.targetColorTexture)
            blit?.endEncoding()
            return
        }
        let target = context.targetColorTexture
        let depths = context.sourceDepthTexture
        let readable = depths.textureType == .type2D && depths.usage.contains(.shaderRead)
        let projection = context.projection
        let inverse = current.camera.inverse
        func turned(_ way: SIMD3<Float>) -> SIMD3<Float> {
            let local = inverse * SIMD4<Float>(way, 0)
            return [local.x, local.y, local.z]
        }
        func seen(_ point: SIMD3<Float>) -> SIMD3<Float> {
            let local = inverse * SIMD4<Float>(point, 1)
            return [local.x, local.y, local.z]
        }
        // I valori letti da un'immagine sRGB sono gia' lineari: il 40% va dato come lo vede l'occhio.
        let encoded: Set<MTLPixelFormat> = [.bgra8Unorm, .rgba8Unorm, .bgr10a2Unorm, .rgb10a2Unorm]
        var signs: [SIMD4<Float>] = []
        for sign in current.signs.prefix(Self.maxSigns) {
            let across = turned(sign.across), up = turned(sign.up)
            let wide = simd_length_squared(across), tall = simd_length_squared(up)
            guard wide > 1e-8, tall > 1e-8 else { continue }
            signs.append(SIMD4(seen(sign.center), sign.inner))
            signs.append(SIMD4(across / wide, sign.round ? 1 : 0))
            signs.append(SIMD4(up / tall, 0))
            signs.append(SIMD4(simd_normalize(simd_cross(across, up)), 0))
        }
        var eyes: [SIMD4<Float>] = []
        for eye in current.eyes.prefix(Self.maxEyes) {
            eyes.append(SIMD4(seen(eye.place), eye.radius))
            eyes.append(SIMD4(eye.color, 1))
        }
        let up = turned([0, 1, 0])
        var room = Room()
        room.light = [current.light, current.torch ? 1 : 0, Darkness.hands, Float(target.width) / Float(max(1, target.height))]
        room.lens = [projection.columns.0.x, projection.columns.1.y, projection.columns.2.x, projection.columns.2.y]
        room.depth = [projection.columns.2.z, projection.columns.3.z, encoded.contains(context.sourceColorTexture.pixelFormat) ? 1 : 2.2, readable ? 1 : 0]
        room.floor = SIMD4(up, simd_dot(up, seen([0, current.floor, 0])))
        room.counts = [UInt32(signs.count / 4), UInt32(eyes.count / 2), 0, 0]
        if signs.isEmpty { signs = [.zero] }
        if eyes.isEmpty { eyes = [.zero] }

        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(context.sourceColorTexture, index: 0)
        encoder.setTexture(readable ? depths : nil, index: 1)
        encoder.setTexture(target, index: 2)
        encoder.setBytes(&room, length: MemoryLayout<Room>.stride, index: 0)
        encoder.setBytes(signs, length: signs.count * MemoryLayout<SIMD4<Float>>.stride, index: 1)
        encoder.setBytes(eyes, length: eyes.count * MemoryLayout<SIMD4<Float>>.stride, index: 2)
        let wide = pipeline.threadExecutionWidth
        encoder.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: wide, height: max(1, pipeline.maxTotalThreadsPerThreadgroup / wide), depth: 1))
        encoder.endEncoding()
        context.commandBuffer.addCompletedHandler { [weak self] buffer in
            guard let self else { return }
            let spent = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            guard spent.isFinite, spent > 0 else { return }
            self.lock.withLock {
                self.busy += spent
                self.frames += 1
                self.sawDepth = self.sawDepth || readable
            }
        }
    }
    #endif
}

/// La riserva per quando il telefono non regge, e quello che si vede nel simulatore: una sfumatura nera
/// sopra l'immagine. Scurisce anche occhi e vortici, che percio' si ridisegnano sopra.
@MainActor
final class DarkFeed: ObservableObject {
    struct Look: Equatable {
        struct Mark: Equatable {
            var points: [CGPoint]
            var color: SIMD3<Float>
        }
        struct Eye: Equatable {
            var place: CGPoint
            var radius: CGFloat
            var color: SIMD3<Float>
        }
        var light = 1.0
        var torch = false
        var marks: [Mark] = []
        var eyes: [Eye] = []
    }

    @Published private(set) var look = Look()

    /// Chi si vede, segno per segno. Un raggio per ognuno a ogni fotogramma peserebbe proprio
    /// sul telefono che e' gia' in affanno: dopo sei fotogrammi la risposta e' ancora buona.
    private var sights: [Bool] = []
    private var age = 0

    func clear() {
        sights = []
        if look != Look() { look = Look() }
    }

    /// `screen` porta un punto della stanza sullo schermo, `clear` dice se da qui lo si vede.
    func show(_ view: DarkView, height: CGFloat, screen: (SIMD3<Float>) -> CGPoint?, clear: (SIMD3<Float>) -> Bool) {
        var next = Look()
        next.light = Double((view.light * 100).rounded() / 100)
        next.torch = view.torch
        guard next.light < 0.95 else {
            if next != look { look = next }
            return
        }
        let places = view.signs.map(\.center) + view.eyes.map(\.place)
        age += 1
        if age >= 6 || sights.count != places.count {
            age = 0
            sights = places.map(clear)
        }
        for (index, sign) in view.signs.enumerated() where sights[index] {
            let corners: [SIMD2<Float>] = sign.round
                ? (0..<28).map { step in
                    let angle = Float(step) / 28 * 2 * .pi
                    return SIMD2(cos(angle), sin(angle)) * (1 + sign.inner) / 2
                }
                : [[-1, -1], [1, -1], [1, 1], [-1, 1]]
            let points = corners.compactMap { corner in screen(sign.center + sign.across * corner.x + sign.up * corner.y) }
            // Con un angolo alle spalle la figura si rovescerebbe.
            guard points.count == corners.count else { continue }
            next.marks.append(Look.Mark(points: points, color: sign.color))
        }
        let eye = view.camera.columns.3
        for (index, pupil) in view.eyes.enumerated() where sights[view.signs.count + index] {
            guard let place = screen(pupil.place) else { continue }
            let away = CGFloat(max(0.3, simd_distance(pupil.place, [eye.x, eye.y, eye.z])))
            next.eyes.append(Look.Eye(place: place, radius: max(1.6, CGFloat(pupil.radius) / away * height), color: pupil.color))
        }
        if next != look { look = next }
    }
}

struct DarkOverlay: View {
    @ObservedObject var feed: DarkFeed

    var body: some View {
        if feed.look.light < 0.995 {
            Canvas { context, size in draw(feed.look, &context, size) }
                .accessibilityElement().accessibilityLabel(tr("Buio", "Darkness"))
                .accessibilityValue("\(Int(feed.look.light * 100))\(feed.look.torch ? " torcia" : "")")
                .accessibilityIdentifier("ghost.dark")
        }
    }

    private func draw(_ look: DarkFeed.Look, _ context: inout GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2), dark = 1 - look.light
        context.drawLayer { shade in
            shade.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(dark)))
            shade.blendMode = .destinationOut
            if look.torch {
                let reach = size.height * 0.45
                let stops = (0...6).map { step -> Gradient.Stop in
                    let part = Double(step) / 6
                    return Gradient.Stop(color: .white.opacity(Double(Darkness.beam(offset: Float(part * 0.45), distance: 1))), location: part)
                }
                shade.fill(Path(ellipseIn: CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)),
                           with: .radialGradient(Gradient(stops: stops), center: center, startRadius: 0, endRadius: reach))
            }
            // L'arma sta in basso, un po' a destra: si schiarisce fino al suo minimo.
            let least = Double(1 - Darkness.hands)
            if dark > least {
                let hands = CGPoint(x: size.width * 0.60, y: size.height * 1.02), radius = size.height * 0.52
                let cut = 1 - least / dark
                shade.fill(Path(ellipseIn: CGRect(x: hands.x - radius, y: hands.y - radius, width: radius * 2, height: radius * 2)),
                           with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(cut), location: 0), .init(color: .white.opacity(cut), location: 0.6),
                                                                  .init(color: .clear, location: 1)]),
                                                 center: hands, startRadius: 0, endRadius: radius))
            }
        }
        func tint(_ color: SIMD3<Float>) -> Color { Color(red: Double(color.x), green: Double(color.y), blue: Double(color.z)) }
        for mark in look.marks {
            var path = Path()
            path.addLines(mark.points)
            path.closeSubpath()
            context.stroke(path, with: .color(tint(mark.color).opacity(0.35 + 0.5 * dark)), lineWidth: 4)
        }
        for eye in look.eyes {
            let halo = eye.radius * 3
            context.fill(Path(ellipseIn: CGRect(x: eye.place.x - halo, y: eye.place.y - halo, width: halo * 2, height: halo * 2)),
                         with: .radialGradient(Gradient(colors: [tint(eye.color).opacity(0.5 * dark), .clear]), center: eye.place, startRadius: 0, endRadius: halo))
            context.fill(Path(ellipseIn: CGRect(x: eye.place.x - eye.radius, y: eye.place.y - eye.radius, width: eye.radius * 2, height: eye.radius * 2)),
                         with: .color(tint(eye.color)))
        }
    }
}

/// Sotto i 40 fotogrammi al secondo per tre finestre di fila il buio passa alla sfumatura, e li' resta.
struct DarkWatch {
    private static let window = 4.0
    private var time = 0.0
    private var frames = 0
    private var bad = 0

    mutating func add(frame seconds: Double) -> Bool {
        time += seconds
        frames += 1
        guard time >= Self.window else { return false }
        bad = Double(frames) / time < 40 ? bad + 1 : 0
        time = 0
        frames = 0
        return bad >= 3
    }
}
