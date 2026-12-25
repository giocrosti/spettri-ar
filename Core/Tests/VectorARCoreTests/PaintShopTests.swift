import CoreGraphics
import Foundation
import ImageIO
import XCTest
import simd
@testable import VectorARCore

/// Le immagini del negozio le disegna Python, l'arma in mano la vernicia il telefono: devono dire la stessa cosa.
final class PaintShopTests: XCTestCase {
    private var root: URL { (0..<4).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
    private var resources: URL { root.appendingPathComponent("Resources") }

    private func coat(_ kind: WeaponKind, _ skin: Int, _ paint: WeaponPaint) throws -> PaintShop.Coat {
        let folder = resources.appendingPathComponent("WeaponPaint"), name = "\(kind.rawValue)_Skin\(skin)"
        return try XCTUnwrap(PaintShop.coat(weapon: resources.appendingPathComponent("Weapons/\(kind.rawValue).usdz"), skin: skin,
                                            guide: folder.appendingPathComponent(name + ".jpg"), wrap: folder.appendingPathComponent(name + ".wrap"),
                                            pattern: folder.appendingPathComponent("pattern_\(paint.rawValue).jpg"), paint: paint, limit: 512))
    }

    func testMatchesTheStorePictures() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vernici/riferimento.png")
        let sheet = try XCTUnwrap(PaintShop.image(file))
        let samples: [(WeaponKind, Int, WeaponPaint)] = [(.ar556, 1, .ecto), (.p9, 0, .phosphor), (.tz9, 0, .gold)]
        for (row, (kind, skin, paint)) in samples.enumerated() {
            let result = try coat(kind, skin, paint)
            XCTAssertEqual(result.glow != nil, paint.finish.glow > 0)
            for (column, image) in [result.base, result.roughness, result.metallic].enumerated() {
                let wanted = try XCTUnwrap(sheet.cropping(to: CGRect(x: column * 128, y: row * 128, width: 128, height: 128)))
                let expected = try XCTUnwrap(PaintShop.pixels(wanted, 128, 128)), drawn = try XCTUnwrap(PaintShop.pixels(image, 128, 128))
                var error = 0, spread = 0
                let mean = (0..<(128 * 128)).reduce(0) { $0 + Int(expected[$1 * 4]) } / (128 * 128)
                for index in 0..<(128 * 128) {
                    for channel in 0..<3 { error += abs(Int(expected[index * 4 + channel]) - Int(drawn[index * 4 + channel])) }
                    spread += abs(Int(expected[index * 4]) - mean)
                }
                let average = Double(error) / Double(128 * 128 * 3)
                print("VERNICE \(kind.rawValue) \(paint.rawValue) \(column): scarto \(average), contrasto \(Double(spread) / 16_384)")
                XCTAssertLessThan(average, 6, "\(kind) \(paint) \(column)")
            }
        }
    }

    func testEveryWeaponAndPaintHasItsFiles() throws {
        let folder = resources.appendingPathComponent("WeaponPaint")
        let wraps = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "wrap" }
        for kind in WeaponKind.allCases { XCTAssertTrue(wraps.contains { $0.lastPathComponent.hasPrefix(kind.rawValue + "_Skin") }, kind.rawValue) }
        for wrap in wraps {
            let shape = try XCTUnwrap(PaintWrap(Data(contentsOf: wrap)), wrap.lastPathComponent)
            let place = shape.unwrap(128), covered = place.filter { $0.x > PaintWrap.nowhere }.count
            // Ne' tutta ne' niente: un'arma coperta per intero sembrerebbe passata in un filtro di colore.
            XCTAssertGreaterThan(covered, 800, wrap.lastPathComponent)
            XCTAssertLessThan(covered, 128 * 128, wrap.lastPathComponent)
        }
    }

    func testPatternsHaveNoSeamAndAreNeverOneFlatColour() throws {
        for paint in WeaponPaint.allCases where paint != .original {
            let film = try XCTUnwrap(PaintFilm(resources.appendingPathComponent("WeaponPaint/pattern_\(paint.rawValue).jpg"), width: 512))
            var darkest: Float = 1, brightest: Float = 0, jump: Float = 0, usual: Float = 0
            for step in 0..<256 {
                let v = (Float(step) + 0.5) / 256
                XCTAssertLessThan(simd_length(film.tone(0.3, v) - film.tone(1.3, v)), 0.001)
                func change(_ u: Float) -> Float { simd_length(film.tone(u - 0.5 / 512, v) - film.tone(u + 0.5 / 512, v)) }
                jump += change(0)
                usual += (change(0.21) + change(0.47) + change(0.73) + change(0.9)) / 4
                let light = film.tone(v * 1.7, v).max()
                darkest = min(darkest, light)
                brightest = max(brightest, light)
            }
            XCTAssertLessThan(jump, usual * 2.5 + 1, paint.rawValue)
            XCTAssertGreaterThan(brightest - darkest, 0.1, paint.rawValue)
        }
    }

    func testMissingFilesPaintNothing() {
        let nowhere = URL(fileURLWithPath: "/dev/null")
        XCTAssertNil(PaintShop.coat(weapon: nowhere, skin: 0, guide: nowhere, wrap: nowhere, pattern: nowhere, paint: .gold))
        XCTAssertNil(PaintWrap(Data([1, 2, 3])))
        XCTAssertNil(PaintWrap(Data(repeating: 0, count: 60)))
    }
}
