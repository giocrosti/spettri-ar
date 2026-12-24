import SwiftUI
import UIKit
import VectorARCore
import simd

/// Quel che si muove sulla mappina. Sta fuori dallo stato della partita: aggiornandosi dieci volte
/// al secondo farebbe ridisegnare con se' tutta l'interfaccia.
@MainActor
final class MapFeed: ObservableObject {
    struct Dot: Equatable {
        var place: SIMD2<Float>
        var kind: GhostKind
    }
    struct Marks: Equatable {
        var player = SIMD2<Float>(repeating: 0.5)
        /// Dal nord del disegno, in senso orario.
        var heading: Float = 0
        var ghosts: [Dot] = []
        var crates: [SIMD2<Float>] = []
    }

    @Published private(set) var marks = Marks()
    @Published private(set) var image: UIImage?
    private var sketch: MapSketch?
    private var drawn: FloorPlan?
    private var nextUpdate: TimeInterval = 0

    func prepare(_ plan: FloorPlan) {
        guard drawn != plan else { return }
        drawn = plan
        sketch = MapSketch(plan: plan)
        image = sketch.flatMap(Self.draw)
    }

    func update(now: TimeInterval, camera: simd_float4x4, horde: GhostHorde, crates: [SIMD3<Float>]) {
        guard let sketch, now >= nextUpdate else { return }
        nextUpdate = now + 0.1
        let forward = -SIMD3<Float>(camera.columns.2.x, 0, camera.columns.2.z)
        var next = Marks()
        next.player = sketch.place([camera.columns.3.x, 0, camera.columns.3.z])
        // Guardando dritto a terra la direzione non c'e': vale l'ultima.
        next.heading = simd_length(forward) > 0.15 ? sketch.heading(forward) : marks.heading
        next.ghosts = horde.slots.compactMap { ghost in
            guard let ghost, ghost.alive else { return nil }
            return Dot(place: sketch.place(ghost.pose.position), kind: ghost.kind)
        }
        next.crates = crates.map(sketch.place)
        if next != marks { marks = next }
    }

    static func draw(_ sketch: MapSketch) -> UIImage? {
        var pixels = [UInt8](repeating: 0, count: sketch.marks.count * 4)
        for (index, mark) in sketch.marks.enumerated() {
            // Grigi gia' moltiplicati per la trasparenza.
            let (light, alpha): (UInt8, UInt8) = switch mark {
            case .outside: (0, 0)
            case .floor: (34, 40)
            case .furniture: (78, 90)
            case .wall: (205, 220)
            }
            pixels[index * 4] = light
            pixels[index * 4 + 1] = light
            pixels[index * 4 + 2] = light
            pixels[index * 4 + 3] = alpha
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: sketch.width, height: sketch.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: sketch.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// La pianta ferma della casa: freccia verde chi gioca, rossi i fantasmi, gialle le casse.
struct MiniMap: View {
    @ObservedObject var feed: MapFeed
    private static let limit = CGSize(width: 132, height: 96)

    var body: some View {
        if let image = feed.image {
            let shrink = min(Self.limit.width / image.size.width, Self.limit.height / image.size.height)
            let size = CGSize(width: image.size.width * shrink, height: image.size.height * shrink)
            Image(uiImage: image).resizable().interpolation(.medium)
                .frame(width: size.width, height: size.height)
                .overlay { Canvas { context, box in draw(context, box) } }
                .padding(6)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .allowsHitTesting(false)
                .accessibilityElement().accessibilityLabel(tr("Mappa della casa", "House map"))
                .accessibilityValue(spoken).accessibilityIdentifier("ghost.map")
        }
    }

    private var spoken: String {
        let kinds = feed.marks.ghosts.map(\.kind)
        let red = kinds.filter { $0 == .crimson }.count, small = kinds.filter { $0 == .mini }.count
        return tr("Fantasmi: \(kinds.count - red - small)", "Ghosts: \(kinds.count - red - small)") + (red > 0 ? tr(", rossi: \(red)", ", red: \(red)") : "") + (small > 0 ? tr(", fantasmini: \(small)", ", small: \(small)") : "")
    }

    private func draw(_ context: GraphicsContext, _ box: CGSize) {
        func point(_ place: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(place.x) * box.width, y: CGFloat(place.y) * box.height) }
        for crate in feed.marks.crates {
            let center = point(crate)
            context.fill(Path(CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color(.yellow))
        }
        for ghost in feed.marks.ghosts {
            let center = point(ghost.place)
            let radius: CGFloat = switch ghost.kind {
            case .crimson: 4.5
            case .mini: 2
            case .shroud, .screamer: 3
            }
            let dot = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(ghost.kind == .crimson ? Color(red: 0.75, green: 0, blue: 0) : .red))
            if ghost.kind == .crimson { context.stroke(dot, with: .color(.white.opacity(0.8)), lineWidth: 1) }
        }
        // Per ultima: fra i fantasmi addosso la propria freccia deve restare visibile.
        var arrow = context
        let center = point(feed.marks.player)
        arrow.translateBy(x: center.x, y: center.y)
        arrow.rotate(by: .radians(Double(feed.marks.heading)))
        var shape = Path()
        shape.move(to: CGPoint(x: 0, y: -7))
        shape.addLine(to: CGPoint(x: 4.5, y: 5))
        shape.addLine(to: CGPoint(x: 0, y: 2.5))
        shape.addLine(to: CGPoint(x: -4.5, y: 5))
        shape.closeSubpath()
        arrow.fill(shape, with: .color(.green))
        arrow.stroke(shape, with: .color(.black.opacity(0.6)), lineWidth: 0.7)
    }
}
