import XCTest
import simd
@testable import VectorARCore

/// Case che la mappa crede spezzate: da ogni ingresso scelto si deve arrivare lo stesso.
final class HouseLinksTests: XCTestCase {
    private let dt = Float(1.0 / 60)
    private let player = SIMD3<Float>(1, 1.5, 1)
    private var feet: SIMD2<Float> { [player.x, player.z] }

    /// Due stanze da 4 x 4 m. Il muro in comune ha un vano fra `door.lowerBound` e `door.upperBound`, o nessuno.
    private func house(door: ClosedRange<Float>?, extra: [HouseSamples.Chunk] = [], floors: [HouseSamples.Chunk]? = nil) -> FloorPlan {
        var chunks = floors ?? [HouseSamples.box([0, -0.1, 0], [8, 0, 4])]
        chunks.append(HouseSamples.box([-0.05, 0, 0], [0.05, 2.5, 4]))
        chunks.append(HouseSamples.box([7.95, 0, 0], [8.05, 2.5, 4]))
        chunks.append(HouseSamples.box([0, 0, -0.05], [8, 2.5, 0.05]))
        chunks.append(HouseSamples.box([0, 0, 3.95], [8, 2.5, 4.05]))
        if let door {
            chunks.append(HouseSamples.box([3.95, 0, 0], [4.05, 2.5, door.lowerBound]))
            chunks.append(HouseSamples.box([3.95, 0, door.upperBound], [4.05, 2.5, 4]))
        } else {
            chunks.append(HouseSamples.box([3.95, 0, 0], [4.05, 2.5, 4]))
        }
        return FloorPlan(mesh: HouseMesh(chunks: chunks + extra), floor: 0)
    }

    private func gate(_ kind: GhostGate.Kind, _ first: SIMD3<Float>, _ second: SIMD3<Float>, from viewer: SIMD3<Float>) throws -> GhostGate {
        try XCTUnwrap(GhostGate(kind: kind, first: first, second: second, viewer: viewer, floor: 0))
    }
    /// Una nella stanza di chi gioca, una nella parete di fondo dell'altra.
    private func gates() throws -> [GhostGate] {
        [try gate(.door, [1.6, 1.2, 3.95], [2.4, 1.2, 3.95], from: [2, 1.5, 2]),
         try gate(.window, [7.95, 1.2, 0.8], [7.95, 1.2, 1.6], from: [6, 1.5, 1.2])]
    }

    private func reached(_ plan: FloorPlan, _ point: SIMD2<Float>) -> Bool {
        var routes = HouseRoutes(plan: plan)
        routes.aim(at: feet)
        return routes.joins(point)
    }

    /// Una partita vera da un ingresso solo: il fantasma deve arrivare a colpire, senza mai perdersi.
    private func assertArrives(_ gate: GhostGate, _ plan: FloorPlan, hidden: Bool, line: UInt = #line) {
        var routes = HouseRoutes(plan: plan, home: gate.landing)
        routes.aim(at: feet)
        let paths = routes
        var match = GhostMatch(level: .normal, gates: [gate])
        match.skipPause()
        var slapped = false
        var lost = 0
        for _ in 0..<(60 * 60) where !slapped {
            let events = match.update(dt, player: player, sight: { _ in true }, reach: { _, _, range in range },
                                      wall: { plan.kind($0) == .wall }, visible: { !hidden || $0.x < 4 },
                                      guide: { paths.next(from: $0) }, blocked: { plan.kind($0) != .free })
            for case .ghost(_, let event) in events {
                if case .slap = event { slapped = true }
                if event == .lost { lost += 1 }
            }
        }
        XCTAssertTrue(slapped, "non arriva", line: line)
        XCTAssertEqual(lost, 0, "si perde", line: line)
    }

    func testAHouseAlreadyInOnePieceStaysTheSame() throws {
        let plan = house(door: 1.6...2.4)
        let doors = try gates()
        XCTAssertEqual(plan.linked(doors.map(\.landing) + [feet]), plan)
    }

    func testARoomClosedOnTheMapStillSendsItsGhosts() throws {
        let plan = house(door: nil)
        let doors = try gates()
        XCTAssertFalse(reached(plan, doors[1].landing))
        let joined = plan.linked(doors.map(\.landing) + [feet])
        for door in doors {
            XCTAssertTrue(reached(joined, door.landing))
            assertArrives(door, joined, hidden: true)
            assertArrives(door, joined, hidden: false)
        }
        // Il varco e' uno, dentro casa: dai muri esterni non si esce.
        for step in 0...40 {
            let along = Float(step) * 0.1
            XCTAssertEqual(joined.kind([0, along]), .wall)
            XCTAssertEqual(joined.kind([8, along]), .wall)
            XCTAssertEqual(joined.kind([along * 2, 0]), .wall)
            XCTAssertEqual(joined.kind([along * 2, 4]), .wall)
        }
        let opened = (0...40).filter { joined.kind([4, Float($0) * 0.1]) != .wall }.count
        XCTAssertGreaterThan(opened, 2)
        XCTAssertLessThan(opened, 9)
    }

    /// Un vano di 30 cm per la mappa e' chiuso, ma e' li' che si passa, non nel muro accanto all'ingresso.
    func testTheTightDoorwayIsPreferredToTheWall() throws {
        let plan = house(door: 2.7...3.0)
        let doors = try gates()
        XCTAssertFalse(reached(plan, doors[1].landing))
        let joined = plan.linked(doors.map(\.landing) + [feet])
        XCTAssertTrue(reached(joined, doors[1].landing))
        XCTAssertNotEqual(joined.kind([4, 2.8]), .wall)
        XCTAssertEqual(joined.kind([4, 1.2]), .wall)
        XCTAssertEqual(joined.kind([4, 2]), .wall)
        assertArrives(doors[1], joined, hidden: false)
    }

    /// La finestra sopra il lavello: i pensili arrivano ad altezza della testa e sembrano un muro.
    func testTheKitchenWindowBehindTheCupboardsWorks() throws {
        let kitchen = [HouseSamples.box([7.3, 0, 0], [7.95, 0.9, 4]), HouseSamples.box([6.1, 1.45, 0], [7.95, 2.2, 4])]
        let plan = house(door: 1.6...2.4, extra: kitchen)
        let doors = try gates()
        var before = HouseRoutes(plan: plan)
        before.aim(at: feet)
        XCTAssertNil(before.distance(from: doors[1].landing), "prima l'ingresso si spegneva")
        let joined = plan.linked(doors.map(\.landing) + [feet])
        XCTAssertTrue(reached(joined, doors[1].landing))
        assertArrives(doors[1], joined, hidden: true)
        assertArrives(doors[1], joined, hidden: false)
    }

    func testAnUnscannedStretchOfFloorDoesNotCutTheHouse() throws {
        let floors = [HouseSamples.box([0, -0.1, 0], [4.6, 0, 4]), HouseSamples.box([6, -0.1, 0], [8, 0, 4])]
        let plan = house(door: 1.6...2.4, floors: floors)
        let doors = try gates()
        let joined = plan.linked(doors.map(\.landing) + [feet])
        XCTAssertTrue(reached(joined, doors[1].landing))
        XCTAssertEqual(joined.kind([4, 1]), .wall)
        assertArrives(doors[1], joined, hidden: false)
    }

    /// Chi gioca entra in una stanza mai mappata: la pianta si allarga fino a comprenderlo.
    func testThePlayerIsFollowedOffTheMap() throws {
        let plan = house(door: 1.6...2.4)
        let doors = try gates()
        let outside = SIMD2<Float>(2, -2.5)
        let routes = HouseRoutes(plan: plan, home: doors[0].landing)
        XCTAssertTrue(routes.holds(feet))
        XCTAssertTrue(routes.holds([0.1, 2]), "appoggiato al muro")
        XCTAssertFalse(routes.holds(outside))
        let joined = plan.linked(doors.map(\.landing) + [outside])
        var wider = HouseRoutes(plan: joined, home: doors[0].landing)
        XCTAssertTrue(wider.holds(outside))
        wider.aim(at: outside)
        for door in doors { XCTAssertTrue(wider.joins(door.landing)) }
        XCTAssertEqual(joined.kind([6, 2]), .free)
        XCTAssertEqual(joined.kind([4, 1]), .wall)
        // Un punto senza senso non deve far allocare una griglia enorme.
        XCTAssertEqual(plan.linked([doors[0].landing, [.nan, 0]]), plan)
        XCTAssertEqual(plan.linked([]), plan)
        _ = plan.linked([doors[0].landing, [9_000, 0]])
    }

    /// Una nicchia chiusa accanto al giocatore non deve far sembrare irraggiungibile il resto.
    func testANicheNextToThePlayerIsIgnored() throws {
        let niche = [HouseSamples.box([0, 0, 1.5], [1.6, 2.2, 1.55]), HouseSamples.box([1.6, 0, 0], [1.65, 2.2, 1.55])]
        let plan = house(door: 1.6...2.4, extra: niche)
        let doors = try gates()
        XCTAssertFalse(reached(plan, doors[1].landing))
        var routes = HouseRoutes(plan: plan, home: doors[0].landing)
        XCTAssertFalse(routes.holds([0.8, 0.8]))
        routes.aim(at: [0.8, 0.8])
        XCTAssertNotNil(routes.next(from: doors[1].landing))
    }

    func testJoiningALargeHouseIsQuick() throws {
        let plan = house(door: nil)
        let spots = try gates().map(\.landing) + [feet]
        let started = ContinuousClock.now
        _ = plan.linked(spots)
        print("varchi: \(ContinuousClock.now - started)")
    }
}
