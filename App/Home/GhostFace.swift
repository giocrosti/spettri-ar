import SwiftUI
import UIKit

/// Il volto del menu: la stoffa e' un'immagine, le pupille sono vive.
struct GhostFace: View {
    @Environment(\.accessibilityReduceMotion) private var still
    /// I fori degli occhi nell'immagine, in frazioni del lato.
    private let eyes: [CGPoint] = [CGPoint(x: 0.4346, y: 0.2385), CGPoint(x: 0.5788, y: 0.2385)]

    var body: some View {
        // Trenta volte al secondo bastano per un respiro, e il menu non deve scaldare il telefono.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let time = still ? 0.6 : timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { box in
                let side = min(box.size.width, box.size.height)
                ZStack {
                    if let image = ArtShelf.image("ghost_face") { Image(uiImage: image).resizable().scaledToFit() }
                    ForEach(0..<2, id: \.self) { index in
                        pupil(side: side, time: time).position(x: side * eyes[index].x + gaze(time) * side, y: side * eyes[index].y + side * 0.006)
                    }
                }
                .frame(width: side, height: side)
                .rotationEffect(.degrees(sin(time * 0.62) * 0.9), anchor: .bottom)
                .offset(y: sin(time * 0.95) * side * 0.009)
                .position(x: box.size.width / 2, y: box.size.height / 2)
            }
        }
        .accessibilityHidden(true)
    }

    private func pupil(side: CGFloat, time: Double) -> some View {
        let pulse = 0.82 + 0.18 * sin(time * 2.1)
        return ZStack {
            Circle().fill(RadialGradient(colors: [.red.opacity(0.55 * pulse), .clear], center: .center, startRadius: 0, endRadius: side * 0.034))
                .frame(width: side * 0.068, height: side * 0.068)
            Circle().fill(Color(red: 1, green: 0.16, blue: 0.13)).frame(width: side * 0.017, height: side * 0.017)
            Circle().fill(Color(red: 1, green: 0.75, blue: 0.68)).frame(width: side * 0.007, height: side * 0.007)
        }
        .scaleEffect(y: lid(time))
    }

    /// Un battito ogni cinque secondi circa; uno su tre e' doppio, o sembrerebbe un orologio.
    private func lid(_ time: Double) -> Double {
        guard !still else { return 1 }
        let turn = (time / 4.7).rounded(.down), phase = time - turn * 4.7
        func blink(_ start: Double) -> Double { abs(phase - start) < 0.09 ? abs(phase - start) / 0.09 : 1 }
        return turn.truncatingRemainder(dividingBy: 3) == 0 ? min(blink(3.2), blink(3.5)) : blink(2.6)
    }

    /// Ogni tanto guarda i pulsanti, poi torna su chi gioca.
    private func gaze(_ time: Double) -> Double {
        let slow = sin(time * 0.31) + 0.5 * sin(time * 0.83)
        return -0.008 * min(1, max(0, (slow - 0.35) * 4))
    }
}
