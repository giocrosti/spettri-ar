import XCTest
import simd
@testable import VectorARCore

/// Case finte per le prove, usate anche da altri file di test.
enum HouseSamples {
    typealias Chunk = (vertices: [SIMD3<Float>], indices: [UInt32])

    static func box(_ low: SIMD3<Float>, _ high: SIMD3<Float>) -> Chunk {
        var vertices: [SIMD3<Float>] = []
        for n in 0..<8 {
            let x: Float = (n & 1) == 0 ? low.x : high.x
            let y: Float = (n & 2) == 0 ? low.y : high.y
            let z: Float = (n & 4) == 0 ? low.z : high.z
            vertices.append(SIMD3<Float>(x, y, z))
        }
        let bottomTop: [UInt32] = [0, 1, 5, 0, 5, 4, 2, 6, 7, 2, 7, 3]
        let frontBack: [UInt32] = [0, 2, 3, 0, 3, 1, 4, 5, 7, 4, 7, 6]
        let leftRight: [UInt32] = [0, 4, 6, 0, 6, 2, 1, 3, 7, 1, 7, 5]
        var indices: [UInt32] = bottomTop
        indices += frontBack
        indices += leftRight
        return (vertices: vertices, indices: indices)
    }

    /// Due stanze 4x4 m affiancate, porta di 0,8 m nel muro in comune, un tavolo nella prima.
    static func sampleHouse() -> HouseMesh {
        var chunks: [Chunk] = []
        chunks.append(box(SIMD3<Float>(0, -0.1, 0), SIMD3<Float>(8, 0, 4)))           // pavimento
        chunks.append(box(SIMD3<Float>(0, 2.5, 0), SIMD3<Float>(8, 2.6, 4)))          // soffitto
        chunks.append(box(SIMD3<Float>(-0.05, 0, 0), SIMD3<Float>(0.05, 2.5, 4)))     // muro x = 0
        chunks.append(box(SIMD3<Float>(7.95, 0, 0), SIMD3<Float>(8.05, 2.5, 4)))      // muro x = 8
        chunks.append(box(SIMD3<Float>(0, 0, -0.05), SIMD3<Float>(8, 2.5, 0.05)))     // muro z = 0
        chunks.append(box(SIMD3<Float>(0, 0, 3.95), SIMD3<Float>(8, 2.5, 4.05)))      // muro z = 4
        chunks.append(box(SIMD3<Float>(3.95, 0, 0), SIMD3<Float>(4.05, 2.5, 1.6)))    // muro in comune
        chunks.append(box(SIMD3<Float>(3.95, 0, 2.4), SIMD3<Float>(4.05, 2.5, 4)))
        chunks.append(box(SIMD3<Float>(0.6, 0.7, 2.5), SIMD3<Float>(1.8, 0.75, 3.3))) // tavolo
        return HouseMesh(chunks: chunks)
    }
}

final class HouseMapTests: XCTestCase {
    /// Un quadrato piatto a quota zero, a maglie di `steps` per lato, da x = fromX a toX.
    private func sheet(fromX: Float, toX: Float, fromZ: Float, toZ: Float, stepsX: Int, stepsZ: Int) -> HouseSamples.Chunk {
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for j in 0...stepsZ {
            let z: Float = fromZ + (toZ - fromZ) * Float(j) / Float(stepsZ)
            for i in 0...stepsX {
                let x: Float = fromX + (toX - fromX) * Float(i) / Float(stepsX)
                vertices.append(SIMD3<Float>(x, 0, z))
            }
        }
        let row = UInt32(stepsX + 1)
        for j in 0..<stepsZ {
            for i in 0..<stepsX {
                let a: UInt32 = UInt32(j) * row + UInt32(i)
                let b: UInt32 = a + 1
                let c: UInt32 = a + row
                let d: UInt32 = c + 1
                indices += [a, c, b]
                indices += [b, c, d]
            }
        }
        return (vertices: vertices, indices: indices)
    }

    private func square(_ from: Float, _ to: Float) -> HouseSamples.Chunk {
        sheet(fromX: from, toX: to, fromZ: from, toZ: to, stepsX: 1, stepsZ: 1)
    }

    private func totalArea(_ mesh: HouseMesh) -> Float {
        var total: Float = 0
        for item in mesh.tiles { total += item.area }
        return total
    }

    func testKindsAcrossTheHouse() {
        let plan = FloorPlan(mesh: HouseSamples.sampleHouse(), floor: 0)
        XCTAssertEqual(plan.kind(SIMD2<Float>(2, 2)), .free)
        XCTAssertEqual(plan.kind(SIMD2<Float>(6, 2)), .free)
        XCTAssertEqual(plan.kind(SIMD2<Float>(4, 2)), .free)
        XCTAssertEqual(plan.kind(SIMD2<Float>(4, 1)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(4, 3)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(1.2, 2.9)), .furniture)
        XCTAssertEqual(plan.kind(SIMD2<Float>(-0.6, 2)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(20, 20)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(Float.nan, 2)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(Float.infinity, 2)), .wall)
    }

    func testBoundsAndFreeArea() throws {
        let plan = FloorPlan(mesh: HouseSamples.sampleHouse(), floor: 0)
        let box = try XCTUnwrap(plan.bounds)
        XCTAssertEqual(box.low.x, -0.05, accuracy: 0.05)
        XCTAssertEqual(box.high.x, 8.05, accuracy: 0.05)
        XCTAssertEqual(box.high.y, 4.05, accuracy: 0.05)
        XCTAssertGreaterThan(plan.freeArea, 20)
        XCTAssertLessThan(plan.freeArea, 29)
    }

    func testSketchFollowsTheHouseHoweverItIsTurned() throws {
        let sketch = try XCTUnwrap(MapSketch(plan: FloorPlan(mesh: HouseSamples.sampleHouse(), floor: 0)))
        XCTAssertGreaterThan(sketch.width, sketch.height)
        XCTAssertEqual(sketch.marks.count, sketch.width * sketch.height)
        func mark(_ point: SIMD3<Float>) -> MapSketch.Mark {
            let place = sketch.place(point)
            return sketch.marks[min(sketch.height - 1, Int(place.y * Float(sketch.height))) * sketch.width
                                + min(sketch.width - 1, Int(place.x * Float(sketch.width)))]
        }
        XCTAssertEqual(mark([2, 1, 2]), .floor)
        XCTAssertEqual(mark([6, 1, 2]), .floor)
        XCTAssertEqual(mark([1.2, 1, 2.9]), .furniture)
        XCTAssertNotEqual(mark([4, 1, 1]), .floor)
        XCTAssertTrue(sketch.marks.contains(.wall))
        XCTAssertEqual(sketch.heading([0, 0, -1]), 0, accuracy: 0.06)
        XCTAssertEqual(sketch.heading([1, 0, 0]), .pi / 2, accuracy: 0.06)

        // Il telefono parte girato a caso: la mappina deve venire dritta lo stesso.
        let turn = simd_quatf(angle: 0.6, axis: [0, 1, 0])
        let turned = HouseMesh(chunks: [HouseSamples.box([0, -0.1, 0], [8, 0, 3])].map { chunk in
            (chunk.vertices.map { turn.act($0) }, chunk.indices)
        })
        let other = try XCTUnwrap(MapSketch(plan: FloorPlan(mesh: turned, floor: 0)))
        XCTAssertEqual(Float(other.width) / Float(other.height), 8.9 / 3.9, accuracy: 0.35)
        let ends = (other.place(turn.act([0.3, 0, 1.5])), other.place(turn.act([7.7, 0, 1.5])))
        XCTAssertEqual(ends.0.y, ends.1.y, accuracy: 0.08)
        XCTAssertGreaterThan(abs(ends.0.x - ends.1.x), 0.7)
        XCTAssertNil(MapSketch(plan: FloorPlan(mesh: HouseMesh(chunks: []), floor: 0)))
    }

    func testKnownLowWallTurnsFurnitureIntoWall() {
        let wall = FloorPlan.Wall(a: SIMD2<Float>(0.6, 2.9), b: SIMD2<Float>(1.8, 2.9))
        let plan = FloorPlan(mesh: HouseSamples.sampleHouse(), floor: 0, walls: [wall])
        XCTAssertEqual(plan.kind(SIMD2<Float>(1.2, 2.9)), .wall)
        XCTAssertEqual(plan.kind(SIMD2<Float>(1.2, 3.2)), .furniture)
        XCTAssertEqual(plan.kind(SIMD2<Float>(6, 2)), .free)
    }

    func testHugeTriangleLeavesNoHoles() {
        let mesh = HouseMesh(chunks: [square(0, 16)])
        let plan = FloorPlan(mesh: mesh, floor: 0)
        for i in 1..<160 {
            let v: Float = Float(i) * 0.1
            XCTAssertEqual(plan.kind(SIMD2<Float>(v, v)), .free)
            XCTAssertEqual(plan.kind(SIMD2<Float>(v, 16 - v)), .free)
        }
    }

    func testWeldingReducesAGridWithoutCracks() {
        let left = sheet(fromX: 0, toX: 2, fromZ: 0, toZ: 4, stepsX: 100, stepsZ: 200)
        let right = sheet(fromX: 2, toX: 4, fromZ: 0, toZ: 4, stepsX: 100, stepsZ: 200)
        let mesh = HouseMesh(chunks: [left, right])
        XCTAssertGreaterThan(mesh.tiles.count, 1)
        XCTAssertLessThan(mesh.triangleCount, 40_000)
        XCTAssertEqual(totalArea(mesh), 16, accuracy: 0.32)

        // La stessa cella di saldatura deve dare la stessa posizione in ogni mattonella.
        var byCell: [SIMD3<Int32>: SIMD3<Float>] = [:]
        var ids: [SIMD3<Float>: Int32] = [:]
        var positions: [SIMD3<Float>] = []
        var edges: [SIMD2<Int32>: Int] = [:]
        for item in mesh.tiles {
            for point in item.vertices {
                let scaled: SIMD3<Float> = point / HouseMesh.weld
                let key = SIMD3<Int32>(Int32(scaled.x.rounded()), Int32(scaled.y.rounded()), Int32(scaled.z.rounded()))
                if let known = byCell[key] {
                    XCTAssertEqual(known, point)
                } else {
                    byCell[key] = point
                    ids[point] = Int32(positions.count)
                    positions.append(point)
                }
            }
            var i = 0
            while i + 2 < item.indices.count {
                var corners: [Int32] = []
                for k in 0..<3 {
                    let point: SIMD3<Float> = item.vertices[Int(item.indices[i + k])]
                    corners.append(ids[point] ?? -1)
                }
                for k in 0..<3 {
                    let first: Int32 = corners[k]
                    let second: Int32 = corners[(k + 1) % 3]
                    let edge = SIMD2<Int32>(min(first, second), max(first, second))
                    edges[edge, default: 0] += 1
                }
                i += 3
            }
        }
        // Un lato usato da un solo triangolo puo' stare soltanto sul perimetro: altrove e' una crepa.
        for (edge, uses) in edges where uses == 1 {
            for id in [edge.x, edge.y] {
                let point: SIMD3<Float> = positions[Int(id)]
                let toSideX: Float = min(abs(point.x), abs(point.x - 4))
                let toSideZ: Float = min(abs(point.z), abs(point.z - 4))
                XCTAssertLessThan(min(toSideX, toSideZ), 0.03)
            }
        }
    }

    func testDuplicatesAndGarbageAreDropped() {
        let good = square(0.1, 1.9)
        var turned = good
        turned.indices = [1, 2, 0, 3, 1, 2]
        var bad = good
        bad.vertices[0] = SIMD3<Float>(Float.nan, 0, 0)
        bad.indices = [0, 1, 2, 1, 2, 99, 1, 1, 2]
        XCTAssertEqual(HouseMesh(chunks: [good, turned, bad]).triangleCount, 2)
        XCTAssertEqual(HouseMesh(chunks: [good, turned], weld: 0).triangleCount, 2)
    }

    func testMergeKeepsTheBetterScan() {
        let big = HouseMesh(chunks: [square(0.1, 1.9)])
        let small = HouseMesh(chunks: [square(0.1, 0.6)])

        var kept = big
        kept.merge(small)
        XCTAssertEqual(kept, big)

        var replaced = small
        replaced.merge(big)
        XCTAssertEqual(replaced, big)

        var grown = big
        grown.merge(HouseMesh(chunks: [square(-1.9, -0.1)]))
        XCTAssertEqual(grown.tiles.count, 2)
        XCTAssertEqual(grown.tiles.first?.key, SIMD2<Int32>(-1, -1))
        XCTAssertEqual(grown.tiles.last?.key, SIMD2<Int32>(0, 0))
        XCTAssertEqual(grown.tiles.last?.center, SIMD2<Float>(1, 1))
    }

    func testCodecRoundTripAndSlices() throws {
        let mesh = HouseSamples.sampleHouse()
        let data = mesh.encoded()
        XCTAssertEqual(try XCTUnwrap(HouseMesh(data: data)), mesh)
        var padded = Data([1, 2, 3])
        padded.append(data)
        let slice: Data = padded.dropFirst(3)
        XCTAssertEqual(try XCTUnwrap(HouseMesh(data: slice)), mesh)
    }

    func testCodecRejectsDamagedData() {
        let data = HouseSamples.sampleHouse().encoded()
        for length in 0..<data.count {
            XCTAssertNil(HouseMesh(data: Data(data.prefix(length))))
        }
        var longer = data
        longer.append(0)
        XCTAssertNil(HouseMesh(data: longer))

        let nan: [UInt8] = [0x00, 0x00, 0xC0, 0x7F]
        let huge: [UInt8] = [0xFF, 0xFF, 0xFF, 0x7F]
        // Intestazione: magic 0, versione 4, mattonelle 8; poi chiave 12, conteggi 20 e 24, vertici da 28.
        let damages: [(Int, [UInt8])] = [(0, [0]), (4, [9]), (8, huge), (20, huge), (24, huge),
                                         (24, [4, 0, 0, 0]), (28, nan), (data.count - 2, [0xFF, 0xFF])]
        for (offset, bytes) in damages {
            var broken = [UInt8](data)
            for (i, byte) in bytes.enumerated() { broken[offset + i] = byte }
            XCTAssertNil(HouseMesh(data: Data(broken)), "offset \(offset)")
        }
        // Un byte qualunque alterato puo' anche restare valido: l'importante e' non cadere.
        for offset in 0..<data.count {
            var broken = [UInt8](data)
            broken[offset] ^= 0xFF
            _ = HouseMesh(data: Data(broken))
        }
    }

    func testEmptyMesh() throws {
        let empty = HouseMesh()
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(empty.triangleCount, 0)
        XCTAssertEqual(HouseMesh(chunks: []), empty)
        XCTAssertEqual(try XCTUnwrap(HouseMesh(data: empty.encoded())), empty)
        let plan = FloorPlan(mesh: empty, floor: 0)
        XCTAssertNil(plan.bounds)
        XCTAssertEqual(plan.freeArea, 0)
        XCTAssertEqual(plan.kind(SIMD2<Float>(0, 0)), .wall)
    }
}
