import SwiftUI
import VectorARCore

struct DebugStatusOverlay: View {
    @ObservedObject var controller: ScanController
    @ObservedObject private var preferences = GamePreferences.shared
    private var lines: [String] {
        let options = preferences.debugOptions
        let scan = controller.snapshot
        var result: [String] = []
        if options.shotRays && controller.practice.active {
            let match = controller.practice
            func count(_ outcome: GameplayMetrics.Outcome) -> Int { match.shotCounts[outcome.rawValue] ?? 0 }
            result.append("Scafo \(count(.hit)) · Scudo \(count(.shield))")
            result.append("Mesh \(count(.blocked)) · Fuori \(count(.miss))")
            result.append("Invisibile \(count(.hidden))")
            if count(.blocked) > 0 {
                let gap = match.lastBlockGap.map { String(format: "%.2f m", $0) } ?? "n/d"
                result.append("Distacco \(gap)")
            }
        }
        if options.fps { result.append("FPS AR: \(scan.fps.formatted(.number.precision(.fractionLength(1)))) / \(scan.captureFPS)") }
        if options.frameTime { result.append("Frame: \(scan.frameTimeMS.formatted(.number.precision(.fractionLength(1)))) ms") }
        if options.anchorCount { result.append("Ancore: \(scan.anchorCount)") }
        if options.triangleCount { result.append("Triangoli: \(scan.triangleCount)") }
        if options.thermal { result.append("Termico: \(scan.thermalState)") }
        if options.tracking { result.append("Tracking: \(scan.tracking)") }
        if options.aiStates { result += controller.practice.debugDrones }
        if options.obstacleDistance { result += controller.practice.debugClearances }
        return result
    }
    var body: some View {
        if !lines.isEmpty {
            ScrollView {
                Text(lines.joined(separator: "\n"))
                    .font(.caption2.monospaced()).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: 160, maxHeight: 120).padding(6)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .allowsHitTesting(false)
                .accessibilityLabel(lines.joined(separator: ", "))
        }
    }
}
