import XCTest
import simd
@testable import VectorARCore

/// Dalla seconda stanza della casa di prova fino al giocatore, che sta nella prima.
final class HouseRoutesTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let plan = FloorPlan(mesh: HouseSamples.sampleHouse(), floor: 0)
    private let player = SIMD3<Float>(1, 1.5, 1)

    /// Porta sulla parete di fondo della seconda stanza, rivolta verso l'interno.
    private func farGate() throws -> GhostGate {
        try XCTUnwrap(GhostGate(kind: .door, first: [7.95, 1.2, 0.4], second: [7.95, 1.2, 1.2], viewer: [6, 1.5, 1], floor: 0))
    }

    private func routes() -> HouseRoutes {
        var routes = HouseRoutes(plan: plan)
        routes.aim(at: [player.x, player.z])
        return routes
    }

    /// Fra i due punti c'e' il muro in comune, a meno di passare dalla porta.
    private func visible(_ point: SIMD3<Float>) -> Bool {
        guard point.x > 4 else { return true }
        let t = (4 - player.x) / (point.x - player.x)
        let crossing = player.z + (point.z - player.z) * t
        return crossing > 1.6 && crossing < 2.4
    }

    func testTheRoutePassesThroughTheDoor() throws {
        let routes = routes()
        var place = SIMD2<Float>(7, 3)
        let distance = try XCTUnwrap(routes.distance(from: place))
        XCTAssertGreaterThan(distance, 6)
        XCTAssertLessThan(distance, 11)
        var crossed: Float?
        for _ in 0..<200 where simd_distance(place, [player.x, player.z]) > 0.3 {
            let next = try XCTUnwrap(routes.next(from: place))
            XCTAssertNotEqual(plan.kind(next), .wall)
            if place.x > 4 && next.x <= 4 { crossed = next.y }
            place = next
        }
        XCTAssertLessThan(simd_distance(place, [player.x, player.z]), 0.4)
        XCTAssertEqual(try XCTUnwrap(crossed), 2, accuracy: 0.35)
    }

    func testOutsideAndClosedRoomsHaveNoRoute() {
        XCTAssertNil(HouseRoutes(plan: plan).next(from: [1, 1]))
        XCTAssertNil(routes().distance(from: [30, 30]))
        // Senza porta la seconda stanza non si raggiunge.
        var chunks: [HouseSamples.Chunk] = []
        chunks.append(HouseSamples.box([0, -0.1, 0], [8, 0, 4]))
        chunks.append(HouseSamples.box([3.95, 0, -1], [4.05, 2.5, 5]))
        var closed = HouseRoutes(plan: FloorPlan(mesh: HouseMesh(chunks: chunks), floor: 0))
        closed.aim(at: [1, 2])
        XCTAssertNotNil(closed.distance(from: [2, 2]))
        XCTAssertNil(closed.distance(from: [6, 2]))
    }

    func testAGhostFromAnotherRoomHurriesUnseenThenPlaysByTheRules() throws {
        var match = GhostMatch(level: .normal, gates: [try farGate()])
        match.skipPause()
        let routes = routes()
        let plan = plan
        var hidden = 0
        var emergedHidden = false
        var appeared: SIMD3<Float>?
        var slapped = false
        for _ in 0..<(60 * 40) where !slapped {
            let events = match.update(dt, player: player, sight: { self.visible($0) }, reach: { _, _, range in range },
                                      wall: { plan.kind($0) == .wall }, visible: { self.visible($0) },
                                      guide: { routes.next(from: $0) }, blocked: { plan.kind($0) != .free })
            guard let ghost = match.horde.slots[0] else { continue }
            let place = ghost.pose.position
            if ghost.remote {
                hidden += 1
                if ghost.phase == .emerging { emergedHidden = true }
                // Chi non si vede non si puo' colpire attraverso i muri.
                let aim = simd_normalize(ghost.pose.world([0, 0.85, 0]) - player)
                XCTAssertFalse(match.horde.intersections(origin: player, direction: aim, range: 30).contains { $0.slot == 0 })
            } else if appeared == nil && ghost.phase == .hunting {
                appeared = place
            }
            if ghost.phase != .emerging { XCTAssertNotEqual(plan.kind([place.x, place.z]), .wall) }
            slapped = events.contains { event in
                if case .ghost(_, .slap) = event { return true }
                return false
            }
        }
        XCTAssertTrue(emergedHidden)
        XCTAssertGreaterThan(hidden, 60)
        XCTAssertNotNil(appeared)
        XCTAssertTrue(slapped)
    }

    func testWithoutAHouseNobodyIsRemote() throws {
        var match = GhostMatch(level: .normal, gates: [try farGate()])
        match.skipPause()
        for _ in 0..<300 {
            _ = match.update(dt, player: player, sight: { _ in true }, reach: { _, _, range in range }, blocked: { _ in false })
            XCTAssertFalse(match.horde.slots.contains { $0?.remote == true })
        }
    }

    func testTheSheetMovesInOnePieceToItsNewPlace() {
        let from = GhostPose(position: [1, 0.02, 2], yaw: 0.4)
        let to = GhostPose(position: [-3, 0.02, 5], yaw: 2.1)
        var cloth = GhostCloth(side: 15, pose: from)
        cloth.settle(pose: from, floor: 0, seconds: 0.5)
        let moved = cloth.carried(to: to)
        for index in stride(from: 0, to: cloth.positions.count, by: 7) {
            XCTAssertEqual(simd_distance(cloth.positions[index], from.position),
                           simd_distance(moved.positions[index], to.position), accuracy: 0.002)
        }
        XCTAssertEqual(moved.triangles, cloth.triangles)
    }

    func testAGateSurvivesSaving() throws {
        let gate = try farGate()
        let data = try PropertyListEncoder().encode(gate)
        let back = try PropertyListDecoder().decode(GhostGate.self, from: data)
        XCTAssertEqual(back, gate)
        XCTAssertTrue(back.isValid)
    }
}
