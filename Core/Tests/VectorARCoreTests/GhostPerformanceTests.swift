import XCTest
@testable import VectorARCore

/// Tempo di calcolo della stoffa, da leggere nei log. Ha senso solo con le
/// ottimizzazioni attive, quindi lo script di build lo lancia a parte.
final class GhostPerformanceTests: XCTestCase {
    func testClothTimePerFrame() throws {
        #if DEBUG
        throw XCTSkip("Misura valida solo in release")
        #else
        let pose = GhostPose(position: [0, 0.1, 0])
        var resting = GhostCloth(pose: pose)
        resting.settle(pose: pose, floor: 0, seconds: 0.5)
        for count in 1...5 {
            var cloths = [GhostCloth](repeating: resting, count: count)
            let poses = [GhostPose](repeating: pose, count: count)
            let start = ContinuousClock.now
            for _ in 0..<120 { GhostCloth.stepAll(&cloths, dt: GhostCloth.tick, poses: poses, floor: 0) }
            let elapsed = start.duration(to: .now)
            let milliseconds = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
            print("STOFFA \(count) fantasmi: \(milliseconds / 120) ms per passo, \(ProcessInfo.processInfo.activeProcessorCount) core")
            XCTAssertTrue(cloths.allSatisfy { $0.positions.allSatisfy(\.y.isFinite) })
        }
        #endif
    }
}
