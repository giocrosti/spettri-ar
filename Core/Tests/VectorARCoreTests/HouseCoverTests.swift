import XCTest
import simd
@testable import VectorARCore

/// Un fantasma si vede intero o sta dietro a un muro: mai a pezzi.
final class HouseCoverTests: XCTestCase {
    private let eye = SIMD3<Float>(1, 1.45, 2)

    /// Un piano verticale a x fisso, a quadretti come li fa il LiDAR. `keep` dice quali ci sono.
    private func sheet(x: Float, z: ClosedRange<Float>, y: ClosedRange<Float>, side: Float = 0.08,
                       keep: (Float, Float) -> Bool = { _, _ in true }) -> HouseSamples.Chunk {
        var vertices: [SIMD3<Float>] = []
        for up in stride(from: y.lowerBound, to: y.upperBound - 0.01, by: side) {
            for along in stride(from: z.lowerBound, to: z.upperBound - 0.01, by: side) where keep(along, up) {
                let a = SIMD3<Float>(x, up, along), b = SIMD3<Float>(x, up, along + side)
                let c = SIMD3<Float>(x, up + side, along + side), d = SIMD3<Float>(x, up + side, along)
                vertices += [a, b, c, a, c, d]
            }
        }
        return (vertices, (0..<UInt32(vertices.count)).map { $0 })
    }
    private var ground: HouseSamples.Chunk { HouseSamples.box([0, -0.1, 0], [9, 0, 4]) }

    private func hidden(_ mesh: HouseMesh, _ target: SIMD3<Float>) -> Bool {
        let ray = target - eye
        for tile in mesh.tiles {
            for index in stride(from: 0, to: tile.indices.count, by: 3) {
                let a = tile.vertices[Int(tile.indices[index])]
                let ab = tile.vertices[Int(tile.indices[index + 1])] - a, ac = tile.vertices[Int(tile.indices[index + 2])] - a
                let p = simd_cross(ray, ac), scale = simd_dot(ab, p)
                guard abs(scale) > 1e-9 else { continue }
                let s = eye - a, u = simd_dot(s, p) / scale, q = simd_cross(s, ab), v = simd_dot(ray, q) / scale
                let t = simd_dot(ac, q) / scale
                if u >= 0, v >= 0, u + v <= 1, t > 0.001, t < 0.999 { return true }
            }
        }
        return false
    }
    /// Quanta parte di un fantasma si vede, dai piedi o solo dal petto in su.
    private func seen(_ mesh: HouseMesh, at place: SIMD2<Float>, from low: Float = 0.2) -> Float {
        var count = 0, total = 0
        for up in stride(from: low, through: 1.7, by: 0.1) {
            for side in stride(from: Float(-0.3), through: 0.3, by: 0.1) {
                total += 1
                if !hidden(mesh, [place.x, up, place.y + side]) { count += 1 }
            }
        }
        return Float(count) / Float(total)
    }

    /// Lembi sparsi e una superficie che si ferma a mezz'aria: quello che resta di una vetrata al sole.
    func testReflectionsOnABigWindowDoNotCutTheGhost() {
        let flaps = sheet(x: 4, z: 0...4, y: 0...2) { along, up in
            up < 1.2 || (Int(along / 0.4) + Int(up / 0.24)) % 3 == 0 && up < 1.5
        }
        let mesh = HouseMesh(chunks: [ground, flaps])
        XCTAssertLessThan(seen(mesh, at: [6, 2], from: 1.2), 0.9)
        XCTAssertEqual(seen(mesh.cover(floor: 0), at: [6, 2], from: 1.2), 1)
        for place in stride(from: Float(0.8), through: 3.2, by: 0.4) {
            XCTAssertEqual(seen(mesh.cover(floor: 0), at: [5, place], from: 1.3), 1, "z \(place)")
        }
    }

    /// Lembi sparsi su tutta l'altezza del vetro.
    func testScatteredFlapsUpToTheTopDoNotMakeAWall() {
        let flaps = sheet(x: 4, z: 0...4, y: 0...2.4) { along, up in (Int(along / 0.4) + Int(up / 0.24)) % 3 == 0 && up < 2.2 }
        let mesh = HouseMesh(chunks: [ground, flaps])
        XCTAssertLessThan(seen(mesh, at: [6, 2], from: 1.3), 0.9)
        XCTAssertEqual(seen(mesh.cover(floor: 0), at: [6, 2], from: 1.3), 1)
    }

    /// Dietro un quadro o uno specchio il LiDAR non vede il muro: da li' si vedeva la stanza accanto.
    func testAWallWithHolesHidesEverything() {
        let wall = sheet(x: 4, z: 0...4, y: 0...2.4) { along, up in
            !((1.6...2.1).contains(along) && (0.8...1.4).contains(up)) && !((2.4...2.6).contains(along) && up < 1.7)
        }
        let mesh = HouseMesh(chunks: [ground, wall])
        XCTAssertGreaterThan(seen(mesh, at: [6, 2]), 0.05)
        for place in stride(from: Float(0.8), through: 3.2, by: 0.4) {
            XCTAssertEqual(seen(mesh.cover(floor: 0), at: [6, place]), 0, "z \(place)")
        }
    }

    /// Il muro dietro un como' si vede solo da un metro in su: deve coprire lo stesso, fino a terra.
    func testTheWallBehindADresserStaysAWall() {
        let wall = sheet(x: 4, z: 0...4, y: 0...2.4) { along, up in !(1.2...2.8).contains(along) || up > 1.1 }
        let dresser = [sheet(x: 3.5, z: 1.2...2.8, y: 0...1.1), HouseSamples.box([3.5, 1.05, 1.2], [4, 1.1, 2.8])]
        let mesh = HouseMesh(chunks: [ground, wall] + dresser)
        XCTAssertEqual(seen(mesh.cover(floor: 0), at: [6, 2]), 0)
        // Una libreria poco profonda, alta fino alle spalle.
        let behind = sheet(x: 4, z: 0...4, y: 0...2.4) { along, up in !(1.2...2.8).contains(along) || up > 1.3 }
        let shelf = [sheet(x: 3.7, z: 1.2...2.8, y: 0...1.3), HouseSamples.box([3.7, 1.25, 1.2], [4, 1.3, 2.8])]
        XCTAssertEqual(seen(HouseMesh(chunks: [ground, behind] + shelf).cover(floor: 0), at: [6, 2]), 0)
    }

    func testAnOpenDoorStaysOpenAndLowFurnitureHidesOnlyTheLegs() {
        let wall = sheet(x: 4, z: 0...4, y: 0...2.4) { along, up in !(1.5...2.5).contains(along) || up > 2.05 }
        let sofa = sheet(x: 3.5, z: 1...3, y: 0...1)
        let open = HouseMesh(chunks: [ground, wall]).cover(floor: 0)
        XCTAssertEqual(seen(open, at: [4.6, 2]), 1)
        XCTAssertEqual(seen(open, at: [6, 0.5]), 0)
        let cover = HouseMesh(chunks: [ground, wall, sofa]).cover(floor: 0)
        XCTAssertLessThan(seen(cover, at: [4.6, 2]), 0.9)
        XCTAssertEqual(seen(cover, at: [4.6, 2], from: 1.1), 1)
    }

    /// Una tenda chiusa davanti alla porta-finestra: chi ne esce si deve vedere subito, tutto.
    func testNothingHidesAGhostComingIn() throws {
        let mesh = HouseMesh(chunks: [ground, sheet(x: 4, z: 0...4, y: 0...2.4), sheet(x: 3.8, z: 0...4, y: 0...2.4)])
        let door = try XCTUnwrap(GhostGate(kind: .door, first: [4, 1.2, 1.5], second: [4, 1.2, 2.5], viewer: eye, floor: 0))
        XCTAssertEqual(seen(mesh.cover(floor: 0), at: [3.95, 2]), 0)
        let cover = mesh.cover(floor: 0, gates: [door])
        XCTAssertEqual(seen(cover, at: [3.95, 2]), 1)
        XCTAssertEqual(seen(cover, at: [3.95, 0.8]), 0)
        // Sotto una finestra il davanzale resta.
        let window = try XCTUnwrap(GhostGate(kind: .window, first: [4, 1.5, 1.5], second: [4, 1.5, 2.5], viewer: eye, floor: 0))
        let sill = mesh.cover(floor: 0, gates: [window])
        XCTAssertEqual(seen(sill, at: [3.95, 2], from: window.bottom + 0.15), 1)
        XCTAssertTrue(hidden(sill, [3.95, 0.3, 2]))
    }

    func testOddInputsAreHarmless() {
        XCTAssertTrue(HouseMesh().cover(floor: 0).isEmpty)
        let mesh = HouseMesh(chunks: [ground])
        XCTAssertEqual(mesh.cover(floor: .nan), mesh)
        XCTAssertFalse(mesh.cover(floor: 0).isEmpty)
    }

    /// Fuori da una vetrata il LiDAR vede il giardino: la strada fra due stanze non deve passare di li'.
    func testGhostsDoNotTakeTheGarden() throws {
        // Due stanze divise da un muro con la porta in fondo; verso il giardino, a z = 4, due vetrate aperte.
        let chunks = [HouseSamples.box([0, -0.1, 0], [8, 0, 8]),
                      HouseSamples.box([-0.05, 0, 0], [0.05, 2.5, 4]), HouseSamples.box([7.95, 0, 0], [8.05, 2.5, 4]),
                      HouseSamples.box([0, 0, -0.05], [8, 2.5, 0.05]),
                      HouseSamples.box([3.95, 0, 1.2], [4.05, 2.5, 4]),
                      HouseSamples.box([0, 0, 3.95], [2.4, 2.5, 4.05]), HouseSamples.box([3.6, 0, 3.95], [4.4, 2.5, 4.05]),
                      HouseSamples.box([5.6, 0, 3.95], [8, 2.5, 4.05])]
        let plan = FloorPlan(mesh: HouseMesh(chunks: chunks), floor: 0)
        let gates = [try XCTUnwrap(GhostGate(kind: .door, first: [2.4, 1.2, 4], second: [3.6, 1.2, 4], viewer: [3, 1.5, 2], floor: 0)),
                     try XCTUnwrap(GhostGate(kind: .door, first: [4.4, 1.2, 4], second: [5.6, 1.2, 4], viewer: [5, 1.5, 2], floor: 0))]
        func outside(_ plan: FloorPlan) -> Bool {
            var routes = HouseRoutes(plan: plan, home: gates[0].landing)
            routes.aim(at: [3, 3])
            var place = gates[1].landing
            for _ in 0..<200 {
                guard let next = routes.next(from: place) else { return true }
                if next.y > 4 { return true }
                place = next
            }
            XCTAssertLessThan(simd_distance(place, [3, 3]), 0.5)
            return false
        }
        XCTAssertTrue(outside(plan), "prima si usciva in giardino")
        XCTAssertFalse(outside(plan.closing(gates).linked(gates.map(\.landing) + [[3, 3]])))
        // Una vetrata riconosciuta e' un muro anche se nessuno l'ha scelta come ingresso.
        let glass = FloorPlan(mesh: HouseMesh(chunks: chunks), floor: 0, walls: [.init(a: [4.4, 4], b: [5.6, 4], glass: true)])
        XCTAssertEqual(glass.kind([5, 4]), .wall)
        XCTAssertEqual(plan.kind([5, 4]), .free)
        XCTAssertFalse(outside(glass))
    }

    func testAWholeHouseIsCoveredInTime() {
        let walls = (0..<4).map { sheet(x: Float($0) * 1.2, z: 0...12, y: 0...2.5, side: 0.06) }
        let mesh = HouseMesh(chunks: walls)
        let started = ContinuousClock.now
        let cover = mesh.cover(floor: 0)
        print("copertura: \(mesh.triangleCount) -> \(cover.triangleCount) triangoli, \(ContinuousClock.now - started)")
        XCTAssertLessThan(cover.triangleCount, mesh.triangleCount * 3 / 2)
    }
}
