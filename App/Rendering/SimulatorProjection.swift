#if targetEnvironment(simulator)
import RealityKit
import UIKit
import simd

/// The CI simulator can update a RealityKit scene while drawing only its background.
/// Project the actual animated parts as oriented boxes without a second simulation.
@MainActor
final class SimulatorProjection: UIView {
    weak var room: VirtualRoom?
    weak var sceneView: ARView?
    static var ghosts: [GhostVisual] = []
    static var hands: [HandModel] = []
    static var weapon: WeaponSilhouette?
    static var extraFaces: [(points: [SIMD3<Float>], light: Float)] = []
    /// Segni colorati: cerchi a terra e granate.
    static var signs: [(points: [SIMD3<Float>], color: SIMD3<Float>)] = []
    private typealias Point = SIMD3<Float>
    private struct Face {
        let depth: Float
        let color: UIColor
        let path: CGPath
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let sceneView, let room else { return }
        let inverse = room.cameraMatrix.inverse
        let focal = bounds.height * 0.5 / tan(65 * CGFloat.pi / 360)
        var faces: [Face] = []
        func visit(_ entity: Entity) {
            guard entity.isEnabled, entity.name != "ghostSurface", entity.name != "weaponAsset" || Self.weapon == nil else { return }
            if let model = entity.components[ModelComponent.self] {
                let box = model.mesh.bounds
                let matrix = inverse * entity.transformMatrix(relativeTo: nil)
                let material = model.materials.first
                let tint = (material as? PhysicallyBasedMaterial)?.baseColor.tint
                    ?? (material as? UnlitMaterial)?.color.tint ?? UIColor.lightGray
                var points: [Point] = []
                for i in 0..<8 {
                    let p = SIMD4<Float>(i & 1 == 0 ? box.min.x : box.max.x,
                                         i & 2 == 0 ? box.min.y : box.max.y,
                                         i & 4 == 0 ? box.min.z : box.max.z, 1)
                    let v = matrix * p
                    points.append([v.x, v.y, v.z])
                }
                let extent = box.max - box.min
                let shell = [extent.x, extent.y, extent.z].filter { $0 > 3 }.count >= 2
                let layer: Float = shell ? 100 : (max(extent.x, extent.y, extent.z) > 10 ? 50 : 0)
                for indices in [[0,2,3,1], [4,5,7,6], [0,4,6,2], [1,3,7,5], [0,1,5,4], [2,6,7,3]] {
                    let polygon = indices.map { points[$0] }
                    let n = simd_cross(polygon[1] - polygon[0], polygon[2] - polygon[0])
                    guard simd_dot(n, polygon[0]) < 0 else { continue }
                    let clipped = clip(polygon)
                    guard clipped.count >= 3 else { continue }
                    let path = CGMutablePath()
                    for (i,p) in clipped.enumerated() {
                        let point = CGPoint(x: bounds.midX - CGFloat(p.x / p.z) * focal,
                                            y: bounds.midY + CGFloat(p.y / p.z) * focal)
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    path.closeSubpath()
                    guard bounds.intersects(path.boundingBox) else { continue }
                    let light = simd_dot(simd_normalize(n), SIMD3<Float>(-0.4, 0.7, 0.55))
                    let intensity = material is UnlitMaterial ? 1 : 0.72 + 0.48 * CGFloat(light)
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
                    tint.getRed(&r, green: &g, blue: &b, alpha: &a)
                    let color = UIColor(red: min(1, r * intensity), green: min(1, g * intensity),
                                        blue: min(1, b * intensity), alpha: a)
                    let depth = layer - polygon.reduce(Float.zero) { $0 + $1.z } / 4
                    faces.append(Face(depth: depth, color: color, path: path))
                }
            }
            for child in entity.children { visit(child) }
        }
        for anchor in sceneView.scene.anchors { visit(anchor) }
        func add(_ corners: [Point], _ color: UIColor, _ nearer: Float) {
            let local = corners.map { inverse * SIMD4<Float>($0, 1) }
            guard local.allSatisfy({ $0.z < -0.035 }) else { return }
            let path = CGMutablePath()
            path.addLines(between: local.map {
                CGPoint(x: bounds.midX - CGFloat($0.x / $0.z) * focal, y: bounds.midY + CGFloat($0.y / $0.z) * focal)
            })
            path.closeSubpath()
            let depth = -local.reduce(Float.zero) { $0 + $1.z } / Float(local.count) - nearer
            faces.append(Face(depth: depth, color: color, path: path))
        }
        for ghost in Self.ghosts where ghost.root.scene != nil && ghost.root.isEnabled {
            let tone = ghost.tone
            for face in ghost.projectedFaces {
                let light = CGFloat(face.light)
                add(face.points, UIColor(red: CGFloat(tone.x) * light, green: CGFloat(tone.y) * light, blue: CGFloat(tone.z) * light, alpha: 1),
                    face.light == 0 ? 0.03 : 0)
            }
        }
        for sign in Self.signs {
            add(sign.points, UIColor(red: CGFloat(sign.color.x), green: CGFloat(sign.color.y), blue: CGFloat(sign.color.z), alpha: 1), 0)
        }
        for group in Self.hands.map(\.projectedFaces) + [Self.extraFaces] {
            for face in group { add(face.points, UIColor(white: CGFloat(face.light), alpha: 1), face.light == 0 ? 0.03 : 0) }
        }
        for face in Self.weapon?.projectedFaces ?? [] {
            add(face.points, UIColor(red: CGFloat(face.color.x), green: CGFloat(face.color.y), blue: CGFloat(face.color.z), alpha: 1), 0)
        }
        for face in faces.sorted(by: { $0.depth > $1.depth }) {
            context.addPath(face.path)
            context.setFillColor(face.color.cgColor)
            context.fillPath()
        }
    }

    private func clip(_ polygon: [Point]) -> [Point] {
        let near: Float = -0.035
        var output: [Point] = []
        var previous = polygon[3]
        for point in polygon {
            if (previous.z < near) != (point.z < near) {
                let t = (near - previous.z) / (point.z - previous.z)
                output.append(previous + (point - previous) * t)
            }
            if point.z < near { output.append(point) }
            previous = point
        }
        return output
    }
}
#endif
