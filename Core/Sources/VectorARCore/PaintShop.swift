import CoreGraphics
import Foundation
import ImageIO
import simd

/// Il motivo di una vernice, letto in qualunque punto: ai bordi ricomincia senza giunte.
public struct PaintFilm: Sendable {
    let width: Int, height: Int
    let pixels: [UInt8]

    public init?(_ url: URL, width: Int? = nil) {
        guard let image = PaintShop.image(url) else { return nil }
        self.width = width ?? image.width
        height = self.width * image.height / image.width
        guard let pixels = PaintShop.pixels(image, self.width, height) else { return nil }
        self.pixels = pixels
    }

    /// Da zero a uno per ogni giro della pellicola.
    public func tone(_ u: Float, _ v: Float) -> SIMD3<Float> {
        pixels.withUnsafeBufferPointer { Self.read($0.baseAddress!, width, height, u, v) } / 255
    }

    @inline(__always)
    static func read(_ data: UnsafePointer<UInt8>, _ width: Int, _ height: Int, _ u: Float, _ v: Float) -> SIMD3<Float> {
        let x = (u - u.rounded(.down)) * Float(width) - 0.5, y = (v - v.rounded(.down)) * Float(height) - 0.5
        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down))
        let f = x - Float(i), g = y - Float(j)
        let left = i < 0 ? width - 1 : min(i, width - 1), right = left + 1 == width ? 0 : left + 1
        let top = j < 0 ? height - 1 : min(j, height - 1), bottom = top + 1 == height ? 0 : top + 1
        @inline(__always) func at(_ column: Int, _ row: Int) -> SIMD3<Float> {
            let p = data + (row * width + column) * 4
            return SIMD3(Float(p[0]), Float(p[1]), Float(p[2]))
        }
        let high = at(left, top) * (1 - f) + at(right, top) * f
        let low = at(left, bottom) * (1 - f) + at(right, bottom) * f
        return high * (1 - g) + low * g
    }
}

/// Vernicia un'arma: il motivo solo sui pezzi scelti, consumato sugli spigoli, e sotto la texture vera.
/// Stessa ricetta di `compose` in Scripts/paint_maps.py, che disegna le immagini del negozio.
public enum PaintShop {
    public struct Coat: @unchecked Sendable {
        public let base: CGImage, roughness: CGImage, metallic: CGImage, glow: CGImage?
    }

    /// `limit`: il lato massimo della texture. La ruvidita', il metallo e la luce ne usano meta'.
    public static func coat(weapon: URL, skin: Int, guide: URL, wrap: URL, pattern: URL, paint: WeaponPaint, limit: Int = 2048) -> Coat? {
        guard let archive = try? Data(contentsOf: weapon, options: .mappedIfSafe),
              let base = member("textures/Skin\(skin)_base.jpg", of: archive).flatMap(image),
              let rough = member("textures/Skin\(skin)_rough.jpg", of: archive).flatMap(image),
              let metal = member("textures/Skin\(skin)_metal.jpg", of: archive).flatMap(image),
              let relief = image(guide), let film = PaintFilm(pattern), let shape = (try? Data(contentsOf: wrap)).flatMap(PaintWrap.init) else { return nil }
        let size = min(limit, max(base.width, 1024)), half = size / 2
        guard var color = pixels(base, size, size), let mask = pixels(relief, size, size),
              var dull = pixels(rough, half, half), var steel = pixels(metal, half, half) else { return nil }
        let place = shape.unwrap(size)
        let finish = paint.finish
        var light = [UInt8](repeating: 0, count: finish.glow > 0 ? half * half * 4 : 0)

        color.withUnsafeMutableBufferPointer { color in
            mask.withUnsafeBufferPointer { mask in
                place.withUnsafeBufferPointer { place in
                    film.pixels.withUnsafeBufferPointer { film_ in
                        dull.withUnsafeMutableBufferPointer { dull in
                            steel.withUnsafeMutableBufferPointer { steel in
                                light.withUnsafeMutableBufferPointer { light in
                                    let ink = film_.baseAddress!
                                    for y in 0..<size {
                                        for x in 0..<size {
                                            let index = y * size + x, amount = Float(mask[index * 4 + 1]) / 255
                                            guard amount > 0.004, place[index].x > PaintWrap.nowhere else { continue }
                                            let tone = PaintFilm.read(ink, film.width, film.height, place[index].x, place[index].y)
                                            let lit = simd_min(tone * (Float(mask[index * 4]) / 255 * 1.6), SIMD3(repeating: 255))
                                            put(color, index, mix(color, index, lit, amount))
                                            guard x & 1 == 0, y & 1 == 0 else { continue }
                                            let small = (y / 2) * half + x / 2
                                            let shade = simd_dot(tone, [0.30, 0.59, 0.11]) / 255
                                            let grain = min(1, max(0, finish.roughness * (1.25 - 0.5 * shade))) * 255
                                            put(dull, small, mix(dull, small, SIMD3(repeating: grain), amount))
                                            put(steel, small, mix(steel, small, SIMD3(repeating: finish.metallic * 255), amount))
                                            if finish.glow > 0 { put(light, small, tone * tone / 255 * amount) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if finish.glow > 0 { for index in 0..<(half * half) { light[index * 4 + 3] = 255 } }
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB), let linear = CGColorSpace(name: CGColorSpace.linearSRGB),
              let first = picture(color, size, sRGB), let second = picture(dull, half, linear), let third = picture(steel, half, linear) else { return nil }
        return Coat(base: first, roughness: second, metallic: third, glow: finish.glow > 0 ? picture(light, half, sRGB) : nil)
    }

    @inline(__always)
    private static func mix(_ data: UnsafeMutableBufferPointer<UInt8>, _ index: Int, _ value: SIMD3<Float>, _ amount: Float) -> SIMD3<Float> {
        let under = SIMD3(Float(data[index * 4]), Float(data[index * 4 + 1]), Float(data[index * 4 + 2]))
        return under + (value - under) * amount
    }

    @inline(__always)
    private static func put(_ data: UnsafeMutableBufferPointer<UInt8>, _ index: Int, _ value: SIMD3<Float>) {
        data[index * 4] = UInt8(min(255, max(0, value.x + 0.5)))
        data[index * 4 + 1] = UInt8(min(255, max(0, value.y + 0.5)))
        data[index * 4 + 2] = UInt8(min(255, max(0, value.z + 0.5)))
    }

    // MARK: - File

    /// Un file dentro l'USDZ: e' uno zip senza compressione, quindi basta trovarlo. Copiare le texture
    /// anche fuori peserebbe una decina di megabyte.
    public static func member(_ name: String, of archive: Data) -> Data? {
        archive.withUnsafeBytes { raw -> Data? in
            var offset = 0
            while offset + 30 <= raw.count, raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self).littleEndian == 0x0403_4b50 {
                func short(_ at: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: offset + at, as: UInt16.self).littleEndian) }
                let size = Int(raw.loadUnaligned(fromByteOffset: offset + 18, as: UInt32.self).littleEndian)
                let start = offset + 30 + short(26) + short(28)
                guard short(8) == 0, start + size <= raw.count else { return nil }
                if String(decoding: raw[(offset + 30)..<(offset + 30 + short(26))], as: UTF8.self) == name { return Data(raw[start..<(start + size)]) }
                offset = start + size
            }
            return nil
        }
    }

    static func image(_ url: URL) -> CGImage? { (try? Data(contentsOf: url)).flatMap(image) }

    static func image(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// Quattro byte per punto, coi numeri del file: ruvidita' e metallo non sono colori e non vanno convertiti.
    static func pixels(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8]? {
        let grey = image.colorSpace?.model == .monochrome
        let space = grey ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        let plain = image.copy(colorSpace: space) ?? image
        var data = [UInt8](repeating: 255, count: width * height * (grey ? 1 : 4))
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * (grey ? 1 : 4), space: space,
                                          bitmapInfo: grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(plain, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        guard grey else { return data }
        var wide = [UInt8](repeating: 255, count: width * height * 4)
        for index in data.indices { for channel in 0..<3 { wide[index * 4 + channel] = data[index] } }
        return wide
    }

    private static func picture(_ data: [UInt8], _ size: Int, _ space: CGColorSpace) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// I triangoli verniciati di una pelle: dove stanno nella texture e dove cadono sulla pellicola.
struct PaintWrap {
    static let nowhere: Float = -1e6
    /// Per vertice: texture (y verso il basso), pellicola.
    private var points: [SIMD4<Float>] = []
    private var faces: [SIMD3<Int32>] = []

    init?(_ data: Data) {
        guard data.count > 24, let body = try? (data.dropFirst(24) as NSData).decompressed(using: .zlib) as Data else { return nil }
        let head = data.prefix(24).withUnsafeBytes { raw in
            (Int(raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self)), Int(raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)),
             (0..<4).map { raw.loadUnaligned(fromByteOffset: 8 + $0 * 4, as: Float.self) })
        }
        let (count, triangles, box) = head
        guard body.count == count * 8 + triangles * 6 else { return nil }
        body.withUnsafeBytes { raw in
            func value(_ index: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: index * 2, as: UInt16.self)) }
            points = (0..<count).map { row in
                let whole = SIMD4<Float>(Float(value(row * 4)), Float(value(row * 4 + 1)), Float(value(row * 4 + 2)), Float(value(row * 4 + 3)))
                let p = whole / 65_535
                let u: Float = box[0] + p.z * (box[2] - box[0]), v: Float = box[1] + p.w * (box[3] - box[1])
                return SIMD4<Float>(p.x * 3 - 1, p.y * 3 - 1, u, v)
            }
            faces = (0..<triangles).map { row in
                SIMD3(Int32(value(count * 4 + row * 3)), Int32(value(count * 4 + row * 3 + 1)), Int32(value(count * 4 + row * 3 + 2)))
            }
        }
        guard faces.allSatisfy({ $0.max() < Int32(count) }) else { return nil }
    }

    /// Il posto sulla pellicola di ogni punto della texture. Si esce di due punti dai bordi, o la
    /// sfocatura delle texture lontane farebbe comparire le cuciture.
    func unwrap(_ size: Int) -> [SIMD2<Float>] {
        var place = [SIMD2<Float>](repeating: SIMD2(repeating: Self.nowhere), count: size * size)
        var best = [Float](repeating: -9, count: size * size)
        let scale = Float(size)
        place.withUnsafeMutableBufferPointer { place in
            best.withUnsafeMutableBufferPointer { best in
                for face in faces {
                    let p = points[Int(face.x)], q = points[Int(face.y)], r = points[Int(face.z)]
                    let xs = SIMD3<Float>(p.x, q.x, r.x) * scale - 0.5, ys = SIMD3<Float>(p.y, q.y, r.y) * scale - 0.5
                    let area = (xs.y - xs.x) * (ys.z - ys.x) - (xs.z - xs.x) * (ys.y - ys.x)
                    guard abs(area) > 1e-7 else { continue }
                    // Punti di distanza dal lato opposto a ogni vertice, per unita' di coordinata baricentrica.
                    let sides = SIMD3<Float>(hypotf(xs.y - xs.z, ys.y - ys.z), hypotf(xs.z - xs.x, ys.z - ys.x), hypotf(xs.x - xs.y, ys.x - ys.y))
                    let reach = SIMD3<Float>(repeating: abs(area)) / sides
                    let left = Int(xs.min().rounded(.down)) - 2, right = Int(xs.max().rounded(.up)) + 2
                    let top = Int(ys.min().rounded(.down)) - 2, bottom = Int(ys.max().rounded(.up)) + 2
                    for y in top...bottom {
                        for x in left...right {
                            let dx = Float(x) - xs.x, dy = Float(y) - ys.x
                            let b = (dx * (ys.z - ys.x) - dy * (xs.z - xs.x)) / area
                            let c = (dy * (xs.y - xs.x) - dx * (ys.y - ys.x)) / area
                            let weights = SIMD3<Float>(1 - b - c, b, c)
                            let level = min(0, (weights * reach).min())
                            guard level > -2.5 else { continue }
                            let index = ((y % size + size) % size) * size + (x % size + size) % size
                            guard level > best[index] else { continue }
                            best[index] = level
                            let spot: SIMD4<Float> = p * weights.x + q * b + r * c
                            place[index] = SIMD2(spot.z, spot.w)
                        }
                    }
                }
            }
        }
        return place
    }
}
