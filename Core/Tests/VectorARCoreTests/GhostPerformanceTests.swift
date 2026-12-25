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

    /// Quanto ci mette una vernice a grandezza piena: nel frattempo l'arma si vede coi colori originali.
    func testPaintTime() throws {
        #if DEBUG
        throw XCTSkip("Misura valida solo in release")
        #else
        let resources = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }.appendingPathComponent("Resources")
        for (name, skin) in [("p9", 0), ("pdw57", 0), ("ar556", 1)] {
            let file = resources.appendingPathComponent("WeaponPaint/\(name)_Skin\(skin)")
            let start = ContinuousClock.now
            let coat = PaintShop.coat(weapon: resources.appendingPathComponent("Weapons/\(name).usdz"), skin: skin, guide: file.appendingPathExtension("jpg"),
                                      wrap: file.appendingPathExtension("wrap"), pattern: resources.appendingPathComponent("WeaponPaint/pattern_ecto.jpg"), paint: .ecto)
            print("VERNICIATURA \(name): \(start.duration(to: .now)), lato \(coat?.base.width ?? 0)")
            XCTAssertNotNil(coat)
        }
        #endif
    }
}
