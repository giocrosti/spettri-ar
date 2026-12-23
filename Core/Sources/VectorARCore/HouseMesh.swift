import Foundation
import simd

/// La casa ricostruita, tenuta a mattonelle verticali (colonne in x,z) cosi' se ne accende solo la parte vicina.
public struct HouseMesh: Sendable, Equatable {
    public static let tile: Float = 2      // lato della mattonella, metri
    public static let weld: Float = 0.04   // vertici piu' vicini di cosi' diventano uno

    // Oltre questa distanza e' spazzatura del sensore: tenerla farebbe traboccare le chiavi intere.
    private static let reach: Float = 100_000
    // Gli indici sono a 16 bit: oltre questo numero i triangoli in piu' di una mattonella si perdono.
    private static let vertexLimit = 65_535
    private static let magic: [UInt8] = [0x43, 0x41, 0x53, 0x41]   // "CASA"
    private static let version: UInt32 = 1

    public struct Tile: Sendable, Equatable {
        public let key: SIMD2<Int32>            // floor(x/tile), floor(z/tile) of triangle centroid
        public private(set) var vertices: [SIMD3<Float>]
        public private(set) var indices: [UInt16]   // triples; a Tile never exceeds 65_535 vertices

        init(key: SIMD2<Int32>, vertices: [SIMD3<Float>], indices: [UInt16]) {
            self.key = key
            self.vertices = vertices
            self.indices = indices
        }

        public var center: SIMD2<Float> {   // centre of the column in x,z
            let corner = SIMD2<Float>(Float(key.x), Float(key.y))
            let half = SIMD2<Float>(0.5, 0.5)
            return (corner + half) * HouseMesh.tile
        }

        public var area: Float {   // total triangle area
            var total: Float = 0
            var i = 0
            while i + 2 < indices.count {
                let a: SIMD3<Float> = vertices[Int(indices[i])]
                let b: SIMD3<Float> = vertices[Int(indices[i + 1])]
                let c: SIMD3<Float> = vertices[Int(indices[i + 2])]
                let normal: SIMD3<Float> = simd_cross(b - a, c - a)
                total += simd_length(normal) * 0.5
                i += 3
            }
            return total
        }
    }

    /// Una mattonella mentre la si riempie.
    private struct Builder {
        let key: SIMD2<Int32>
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt16] = []
        var local: [Int32: UInt16] = [:]
        var seen: Set<SIMD3<Int32>> = []

        init(key: SIMD2<Int32>) { self.key = key }

        mutating func add(_ ids: SIMD3<Int32>, positions: [SIMD3<Float>]) {
            // Ordinati: lo stesso triangolo visto da due pezzi, anche girato, conta una volta.
            let low: Int32 = min(ids.x, min(ids.y, ids.z))
            let high: Int32 = max(ids.x, max(ids.y, ids.z))
            let middle: Int32 = ids.x &+ ids.y &+ ids.z &- low &- high
            let signature = SIMD3<Int32>(low, middle, high)
            if seen.contains(signature) { return }
            var needed = 0
            for corner in 0..<3 where local[ids[corner]] == nil { needed += 1 }
            if vertices.count + needed > HouseMesh.vertexLimit { return }
            seen.insert(signature)
            for corner in 0..<3 {
                let id: Int32 = ids[corner]
                if let known = local[id] {
                    indices.append(known)
                } else {
                    let fresh = UInt16(vertices.count)
                    local[id] = fresh
                    vertices.append(positions[Int(id)])
                    indices.append(fresh)
                }
            }
        }
    }

    public private(set) var tiles: [Tile]           // sorted by (key.x, key.y), deterministic

    public init() { tiles = [] }

    public init(chunks: [(vertices: [SIMD3<Float>], indices: [UInt32])], weld: Float = HouseMesh.weld) {
        var total = 0
        for chunk in chunks { total += chunk.vertices.count }

        // Primo giro: i vertici di tutti i pezzi si raggruppano insieme. La posizione di un
        // gruppo e' una sola per tutta la casa, o fra due mattonelle si vedrebbero crepe.
        var ids: [SIMD3<Int32>: Int32] = [:]
        ids.reserveCapacity(total)
        var sums: [SIMD3<Double>] = []
        var counts: [Int32] = []
        sums.reserveCapacity(total)
        counts.reserveCapacity(total)
        var remaps: [[Int32]] = []
        remaps.reserveCapacity(chunks.count)
        for chunk in chunks {
            var remap: [Int32] = []
            remap.reserveCapacity(chunk.vertices.count)
            for point in chunk.vertices {
                guard let cellKey = HouseMesh.cellKey(point, weld: weld) else {
                    remap.append(-1)
                    continue
                }
                let precise = SIMD3<Double>(Double(point.x), Double(point.y), Double(point.z))
                if let known = ids[cellKey] {
                    sums[Int(known)] += precise
                    counts[Int(known)] += 1
                    remap.append(known)
                } else {
                    let fresh = Int32(sums.count)
                    ids[cellKey] = fresh
                    sums.append(precise)
                    counts.append(1)
                    remap.append(fresh)
                }
            }
            remaps.append(remap)
        }

        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(sums.count)
        for i in 0..<sums.count {
            let mean: SIMD3<Double> = sums[i] / Double(counts[i])
            positions.append(SIMD3<Float>(Float(mean.x), Float(mean.y), Float(mean.z)))
        }

        // Secondo giro: ogni triangolo va nella mattonella del suo baricentro.
        var slots: [SIMD2<Int32>: Int] = [:]
        var builders: [Builder] = []
        for (number, chunk) in chunks.enumerated() {
            let remap: [Int32] = remaps[number]
            var i = 0
            while i + 2 < chunk.indices.count {
                let first = Int(chunk.indices[i])
                let second = Int(chunk.indices[i + 1])
                let third = Int(chunk.indices[i + 2])
                i += 3
                guard first < remap.count, second < remap.count, third < remap.count else { continue }
                let corners = SIMD3<Int32>(remap[first], remap[second], remap[third])
                guard corners.x >= 0, corners.y >= 0, corners.z >= 0 else { continue }
                guard corners.x != corners.y, corners.y != corners.z, corners.x != corners.z else { continue }
                let a: SIMD3<Float> = positions[Int(corners.x)]
                let b: SIMD3<Float> = positions[Int(corners.y)]
                let c: SIMD3<Float> = positions[Int(corners.z)]
                let normal: SIMD3<Float> = simd_cross(b - a, c - a)
                guard simd_length_squared(normal) > 0 else { continue }
                let sumX: Float = a.x + b.x + c.x
                let sumZ: Float = a.z + b.z + c.z
                let column: Float = (sumX / 3 / HouseMesh.tile).rounded(.down)
                let row: Float = (sumZ / 3 / HouseMesh.tile).rounded(.down)
                let key = SIMD2<Int32>(Int32(column), Int32(row))
                let slot: Int
                if let known = slots[key] {
                    slot = known
                } else {
                    slot = builders.count
                    slots[key] = slot
                    builders.append(Builder(key: key))
                }
                builders[slot].add(corners, positions: positions)
            }
        }

        var built: [Tile] = []
        built.reserveCapacity(builders.count)
        for builder in builders {
            built.append(Tile(key: builder.key, vertices: builder.vertices, indices: builder.indices))
        }
        built.sort { HouseMesh.precedes($0.key, $1.key) }
        tiles = built
    }

    public var triangleCount: Int {
        var total = 0
        for item in tiles { total += item.indices.count / 3 }
        return total
    }

    public var isEmpty: Bool { tiles.isEmpty }

    public mutating func merge(_ fresh: HouseMesh) {
        var byKey: [SIMD2<Int32>: Tile] = [:]
        for item in tiles { byKey[item.key] = item }
        for item in fresh.tiles {
            // Un angolo intravisto passando non deve cancellare una stanza scansionata bene.
            if let old = byKey[item.key], item.area < 0.7 * old.area { continue }
            byKey[item.key] = item
        }
        var merged: [Tile] = Array(byKey.values)
        merged.sort { HouseMesh.precedes($0.key, $1.key) }
        tiles = merged
    }

    public func encoded() -> Data {
        var data = Data()
        data.append(contentsOf: HouseMesh.magic)
        HouseMesh.put(HouseMesh.version, into: &data)
        HouseMesh.put(UInt32(tiles.count), into: &data)
        for item in tiles {
            HouseMesh.put(UInt32(bitPattern: item.key.x), into: &data)
            HouseMesh.put(UInt32(bitPattern: item.key.y), into: &data)
            HouseMesh.put(UInt32(item.vertices.count), into: &data)
            HouseMesh.put(UInt32(item.indices.count), into: &data)
            for point in item.vertices {
                HouseMesh.put(point.x.bitPattern, into: &data)
                HouseMesh.put(point.y.bitPattern, into: &data)
                HouseMesh.put(point.z.bitPattern, into: &data)
            }
            for index in item.indices {
                let little: UInt16 = index.littleEndian
                withUnsafeBytes(of: little) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    public init?(data: Data) {
        // Il puntatore parte da zero anche se `data` e' una fetta di un altro Data.
        let decoded: [Tile]? = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Tile]? in
            HouseMesh.decode(raw)
        }
        guard let result = decoded else { return nil }
        tiles = result
    }

    private static func decode(_ raw: UnsafeRawBufferPointer) -> [Tile]? {
        var offset = 0
        func word() -> UInt32? {
            guard raw.count - offset >= 4 else { return nil }
            let value: UInt32 = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            offset += 4
            return UInt32(littleEndian: value)
        }

        guard raw.count >= 12 else { return nil }
        for i in 0..<4 where raw[i] != magic[i] { return nil }
        offset = 4
        guard let found = word(), found == version, let declared = word() else { return nil }
        let tileCount = Int(declared)
        // Ogni mattonella ha almeno 16 byte di intestazione: un numero assurdo si scarta prima di riservare memoria.
        guard tileCount <= (raw.count - offset) / 16 else { return nil }

        var result: [Tile] = []
        result.reserveCapacity(tileCount)
        for _ in 0..<tileCount {
            guard let x = word(), let y = word(), let points = word(), let corners = word() else { return nil }
            let key = SIMD2<Int32>(Int32(bitPattern: x), Int32(bitPattern: y))
            if let last = result.last, !precedes(last.key, key) { return nil }
            let vertexCount = Int(points)
            let indexCount = Int(corners)
            guard vertexCount > 0, vertexCount <= vertexLimit else { return nil }
            guard indexCount > 0, indexCount % 3 == 0 else { return nil }
            let vertexBytes: Int = vertexCount * 12
            guard vertexBytes <= raw.count - offset else { return nil }
            guard indexCount <= (raw.count - offset - vertexBytes) / 2 else { return nil }

            var vertices: [SIMD3<Float>] = []
            vertices.reserveCapacity(vertexCount)
            for _ in 0..<vertexCount {
                guard let px = word(), let py = word(), let pz = word() else { return nil }
                let point = SIMD3<Float>(Float(bitPattern: px), Float(bitPattern: py), Float(bitPattern: pz))
                guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
                vertices.append(point)
            }
            var indices: [UInt16] = []
            indices.reserveCapacity(indexCount)
            for _ in 0..<indexCount {
                let stored: UInt16 = raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
                offset += 2
                let index = UInt16(littleEndian: stored)
                guard Int(index) < vertexCount else { return nil }
                indices.append(index)
            }
            result.append(Tile(key: key, vertices: vertices, indices: indices))
        }
        guard offset == raw.count else { return nil }
        return result
    }

    private static func put(_ value: UInt32, into data: inout Data) {
        let little: UInt32 = value.littleEndian
        withUnsafeBytes(of: little) { data.append(contentsOf: $0) }
    }

    private static func precedes(_ first: SIMD2<Int32>, _ second: SIMD2<Int32>) -> Bool {
        if first.x != second.x { return first.x < second.x }
        return first.y < second.y
    }

    /// La cella di saldatura di un vertice; nil se il vertice e' inservibile.
    private static func cellKey(_ point: SIMD3<Float>, weld: Float) -> SIMD3<Int32>? {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
        guard abs(point.x) <= reach, abs(point.y) <= reach, abs(point.z) <= reach else { return nil }
        if weld > 0, weld.isFinite {
            let scaled: SIMD3<Float> = point / weld
            if abs(scaled.x) < 1e9, abs(scaled.y) < 1e9, abs(scaled.z) < 1e9 {
                let x = Int32(scaled.x.rounded())
                let y = Int32(scaled.y.rounded())
                let z = Int32(scaled.z.rounded())
                return SIMD3<Int32>(x, y, z)
            }
        }
        // Senza saldatura si uniscono solo le posizioni identiche; sommare zero rende uguali -0 e +0.
        let zero: Float = 0
        let x = Int32(bitPattern: (point.x + zero).bitPattern)
        let y = Int32(bitPattern: (point.y + zero).bitPattern)
        let z = Int32(bitPattern: (point.z + zero).bitPattern)
        return SIMD3<Int32>(x, y, z)
    }
}
