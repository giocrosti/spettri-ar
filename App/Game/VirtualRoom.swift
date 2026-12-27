import CoreMotion
import RealityKit
import UIKit
import VectorARCore
import simd

/// A synthetic arena with the same collision mask and world-query contract as AR.
@MainActor
final class VirtualRoom: NSObject, WorldQueries {
    private struct Box {
        let center: SIMD3<Float>
        let size: SIMD3<Float>

        func verticalSpan(x: Float, z: Float, cellHalf: Float) -> ClosedRange<Float>? {
            let half = size * 0.5
            guard abs(x - center.x) <= half.x + cellHalf, abs(z - center.z) <= half.z + cellHalf else { return nil }
            return (center.y - half.y)...(center.y + half.y)
        }
    }

    private static let roomRadius: Float = 8
    static let floorY: Float = -1.55
    private static let ceilingY: Float = 2.45
    private static let roomShell: [Box] = {
        let height = ceilingY - floorY
        let centerY = (floorY + ceilingY) * 0.5
        let outerSize = roomRadius * 2 + 0.4
        let horizontal = [
            Box(center: [0, floorY - 0.10, 0], size: [outerSize, 0.20, outerSize]),
            Box(center: [0, ceilingY + 0.10, 0], size: [outerSize, 0.20, outerSize])
        ]
        return horizontal + ([-1 as Float, 1]).flatMap { side in
            [Box(center: [side * (roomRadius + 0.10), centerY, 0], size: [0.20, height, outerSize]),
             Box(center: [0, centerY, side * (roomRadius + 0.10)], size: [outerSize, height, 0.20])]
        }
    }()
    private static let tableTop = Box(center: [2.35, floorY + 0.88, -1.65], size: [2.2, 0.10, 1.18])
    private static let tableLegs: [Box] = {
        [-1 as Float, 1].flatMap { x in
            [-1 as Float, 1].map { z in
                Box(center: [2.35 + x * 0.85, floorY + 0.415, -1.65 + z * 0.43], size: [0.09, 0.83, 0.09])
            }
        }
    }()

    /// La stessa stanza come la darebbe il LiDAR: anche qui i fantasmi seguono la pianta della casa.
    static let chunks: [(vertices: [SIMD3<Float>], indices: [UInt32])] = {
        (roomShell + [tableTop] + tableLegs).map { box in
            var vertices: [SIMD3<Float>] = []
            for corner in 0..<8 {
                let side = SIMD3<Float>(corner & 1 == 0 ? -0.5 : 0.5, corner & 2 == 0 ? -0.5 : 0.5, corner & 4 == 0 ? -0.5 : 0.5)
                vertices.append(box.center + box.size * side)
            }
            let faces: [UInt32] = [0, 2, 3, 0, 3, 1, 4, 5, 7, 4, 7, 6, 0, 4, 6, 0, 6, 2,
                                   1, 3, 7, 1, 7, 5, 0, 1, 5, 0, 5, 4, 2, 6, 7, 2, 7, 3]
            return (vertices, faces)
        }
    }()

    private weak var view: ARView?
    private let anchor = AnchorEntity(world: SIMD3<Float>.zero)
    private let camera = PerspectiveCamera()
    private let queries: ARWorldQueries
    #if targetEnvironment(simulator)
    private let projection = SimulatorProjection()
    #endif
    private let motion = CMMotionManager()
    private var panGesture: UIPanGestureRecognizer?
    private var activeTouches = 0
    private var position = SIMD3<Float>(0, 0, 1.6)
    private var yaw: Float = 0
    private var pitch: Float = 0
    let grid: ScanOccupancyGrid
    let colliders: [CollisionMesh]

    var verticalFOV: Float { camera.camera.fieldOfViewInDegrees }
    var cameraMatrix: simd_float4x4 { camera.transform.matrix }

    init(view: ARView) {
        self.view = view
        queries = ARWorldQueries(view: view)
        grid = Self.makeGrid()
        colliders = (Self.roomShell + [Self.tableTop] + Self.tableLegs).map {
            CollisionMesh.box(center: $0.center, size: $0.size, yaw: 0)
        }
        super.init()

        view.environment.background = .color(UIColor(red: 0.11, green: 0.15, blue: 0.20, alpha: 1))
        buildRoom()
        camera.name = "virtualCamera"
        camera.camera.fieldOfViewInDegrees = 65
        anchor.addChild(camera)
        updateCamera()
        view.scene.addAnchor(anchor)
        #if targetEnvironment(simulator)
        projection.room = self
        projection.sceneView = view
        projection.frame = view.bounds
        projection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        projection.contentMode = .redraw
        projection.isUserInteractionEnabled = false
        projection.isOpaque = false
        // The instrumented ten-shot run measures scene queries, not the CPU
        // illustration. Keep RealityKit, controls and normal screenshot tests live.
        #if DEBUG
        if !ProcessInfo.processInfo.arguments.contains("-StaticShotTest") && !ProcessInfo.processInfo.arguments.contains("-MovingShotTest") { view.addSubview(projection) }
        #else
        view.addSubview(projection)
        #endif
        #endif

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = false
        view.addGestureRecognizer(pan)
        panGesture = pan

        if motion.isGyroAvailable {
            motion.gyroUpdateInterval = 1.0 / 60
            motion.startGyroUpdates()
        }
    }

    func update(seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        // Polling on the game loop keeps device input and camera sampling on the
        // same actor and avoids a second asynchronous rendering loop.
        if let rate = motion.gyroData?.rotationRate {
            let dt = Float(min(seconds, 0.05))
            let look: GyroLook
            switch view?.window?.windowScene?.interfaceOrientation {
            case .landscapeLeft: look = .landscapeLeft
            case .landscapeRight: look = .landscapeRight
            default: look = .portrait
            }
            let turn = look.turn(rate: [Float(rate.x), Float(rate.y)])
            if turn.yaw.isFinite, turn.pitch.isFinite {
                yaw += turn.yaw * dt
                pitch += turn.pitch * dt
            }
        }
        updateCamera()
    }

    func disconnect() {
        #if targetEnvironment(simulator)
        projection.removeFromSuperview()
        #endif
        motion.stopGyroUpdates()
        if let panGesture { view?.removeGestureRecognizer(panGesture) }
        panGesture = nil
        activeTouches = 0
        anchor.removeFromParent()
        view = nil
    }

    func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        queries.raycast(origin: origin, direction: direction, length: length)
    }

    func struck(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> (distance: Float, normal: SIMD3<Float>)? {
        queries.struck(origin: origin, direction: direction, length: length)
    }

    func blocked(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float) -> Bool {
        queries.blocked(from: from, to: to, radius: radius)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view else { return }
        let touches = gesture.numberOfTouches
        guard gesture.state == .changed, activeTouches == touches else {
            // Switching between one and two fingers must not jump the camera.
            activeTouches = touches
            gesture.setTranslation(.zero, in: view)
            return
        }
        let delta = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)
        if touches == 1 {
            yaw -= Float(delta.x) * 0.0048
            pitch -= Float(delta.y) * 0.0048
        } else if touches == 2 {
            walk(delta: delta)
        }
        updateCamera()
    }

    private func walk(delta: CGPoint) {
        let forward = SIMD3<Float>(-sin(yaw), 0, -cos(yaw))
        let right = SIMD3<Float>(cos(yaw), 0, -sin(yaw))
        var displacement = (right * Float(delta.x) - forward * Float(delta.y)) * 0.016
        let length = simd_length(displacement)
        guard length.isFinite, length > 0.0001 else { return }
        if length > 0.35 { displacement *= 0.35 / length }

        if canWalk(to: position + displacement) {
            position += displacement
        } else {
            // Follow the edge of a solid when a diagonal input reaches it.
            for step in [SIMD3<Float>(displacement.x, 0, 0), SIMD3<Float>(0, 0, displacement.z)] {
                if simd_length_squared(step) > 0.000001 && canWalk(to: position + step) { position += step }
            }
        }
    }

    private func canWalk(to target: SIMD3<Float>) -> Bool {
        guard max(abs(target.x), abs(target.z)) < Self.roomRadius - 0.34 else { return false }
        // Test the upright body as well as the camera against the table and walls.
        for height in [0, -0.5, -1.0] as [Float] {
            let offset = SIMD3<Float>(0, height, 0)
            if queries.blocked(from: position + offset, to: target + offset, radius: 0.28) { return false }
        }
        return true
    }

    #if DEBUG && targetEnvironment(simulator)
    func aimForTest(at target: SIMD3<Float>) {
        let v = target - position
        yaw = atan2(-v.x, -v.z)
        pitch = atan2(v.y, hypot(v.x, v.z))
        updateCamera()
    }
    #endif

    private func updateCamera() {
        #if targetEnvironment(simulator)
        projection.setNeedsDisplay()
        #endif
        yaw = yaw.truncatingRemainder(dividingBy: 2 * .pi)
        pitch = min(1.16, max(-1.16, pitch))
        camera.position = position
        camera.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0]) *
            simd_quatf(angle: pitch, axis: [1, 0, 0])
    }

    private func buildRoom() {
        let radius = Self.roomRadius
        let floor = Self.floorY
        let ceiling = Self.ceilingY
        let centerY = (floor + ceiling) * 0.5
        let height = ceiling - floor
        let slate = surface(UIColor(red: 0.20, green: 0.25, blue: 0.30, alpha: 1), roughness: 0.76)
        let wall = surface(UIColor(red: 0.39, green: 0.47, blue: 0.53, alpha: 1), roughness: 0.72)
        let ceilingFinish = surface(UIColor(red: 0.55, green: 0.59, blue: 0.62, alpha: 1), roughness: 0.85)
        let rail = surface(UIColor(red: 0.07, green: 0.12, blue: 0.17, alpha: 1), metallic: 0.55, roughness: 0.40)
        let accent = UnlitMaterial(color: UIColor(red: 0.20, green: 0.65, blue: 0.77, alpha: 1))
        let marking = UnlitMaterial(color: UIColor(red: 0.32, green: 0.39, blue: 0.43, alpha: 1))

        for (index, box) in Self.roomShell.enumerated() {
            addSolid(box, material: index == 0 ? slate : index == 1 ? ceilingFinish : wall)
        }
        for sign in [-1, 1] as [Float] {
            addDecoration(Box(center: [sign * (radius - 0.025), floor + 0.19, 0], size: [0.04, 0.36, 16]), material: rail)
            addDecoration(Box(center: [0, floor + 0.19, sign * (radius - 0.025)], size: [16, 0.36, 0.04]), material: rail)
            addDecoration(Box(center: [sign * (radius - 0.028), ceiling - 0.25, 0], size: [0.04, 0.045, 16]), material: accent)
            addDecoration(Box(center: [0, ceiling - 0.25, sign * (radius - 0.028)], size: [16, 0.045, 0.04]), material: accent)
        }

        // A low-contrast floor grid provides reliable depth cues while aiming.
        for coordinate in stride(from: -6 as Float, through: 6, by: 2) {
            addDecoration(Box(center: [coordinate, floor + 0.004, 0], size: [0.014, 0.006, 15.92]), material: marking)
            addDecoration(Box(center: [0, floor + 0.004, coordinate], size: [15.92, 0.006, 0.014]), material: marking)
        }
        for coordinate in [-5 as Float, 0, 5] {
            for side in [-1, 1] as [Float] {
                addDecoration(Box(center: [side * (radius - 0.035), centerY, coordinate], size: [0.055, height - 0.7, 0.13]), material: rail)
                addDecoration(Box(center: [coordinate, centerY, side * (radius - 0.035)], size: [0.13, height - 0.7, 0.055]), material: rail)
            }
        }

        let tabletop = surface(UIColor(red: 0.69, green: 0.49, blue: 0.32, alpha: 1), roughness: 0.48)
        addSolid(Self.tableTop, material: tabletop)
        for leg in Self.tableLegs { addSolid(leg, material: rail) }

        let lampMaterial = UnlitMaterial(color: UIColor(white: 0.95, alpha: 1))
        for x in [-4, 4] as [Float] {
            for z in [-4, 4] as [Float] {
                addDecoration(Box(center: [x, ceiling - 0.035, z], size: [2.3, 0.055, 0.22]), material: lampMaterial)
            }
        }
        let key = DirectionalLight()
        key.light.intensity = 4_500
        key.look(at: [0, floor, 0], from: [-5, ceiling, 4], relativeTo: nil)
        anchor.addChild(key)
        let fill = DirectionalLight()
        fill.light.color = UIColor(red: 0.74, green: 0.88, blue: 1, alpha: 1)
        fill.light.intensity = 2_500
        fill.look(at: [0, floor, 0], from: [5, ceiling, -5], relativeTo: nil)
        anchor.addChild(fill)
    }

    private func surface(_ color: UIColor, metallic: Float = 0.1, roughness: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        return material
    }

    private func addSolid(_ box: Box, material: any Material) {
        let entity = ModelEntity(mesh: .generateBox(size: box.size), materials: [material])
        entity.position = box.center
        let shape = ShapeResource.generateBox(size: box.size)
        entity.components.set(CollisionComponent(shapes: [shape], filter: CollisionFilter(group: .sceneUnderstanding, mask: .all)))
        entity.components.set(PhysicsBodyComponent(shapes: [shape], mass: 1, material: nil, mode: .static))
        anchor.addChild(entity)
    }

    private func addDecoration(_ box: Box, material: any Material) {
        let entity = ModelEntity(mesh: .generateBox(size: box.size), materials: [material])
        entity.position = box.center
        anchor.addChild(entity)
    }

    /// Simulate observations from the clear side of every known surface. Columns
    /// crossing the table are split into separate free intervals and solid cells.
    private static func makeGrid() -> ScanOccupancyGrid {
        let resolution: Float = 0.25
        var grid = ScanOccupancyGrid(resolution: resolution, halfExtent: [8.5, 2.75, 8.5])
        let table = [tableTop] + tableLegs
        let extent = Int(roomRadius / resolution)
        let verticalFloor = Int(floor(floorY / resolution))
        let verticalCeiling = Int(floor(ceilingY / resolution))

        for xi in -extent..<extent {
            let x = (Float(xi) + 0.5) * resolution
            for zi in -extent..<extent {
                let z = (Float(zi) + 0.5) * resolution
                let spans = table.compactMap { $0.verticalSpan(x: x, z: z, cellHalf: resolution * 0.5) }
                    .sorted { $0.lowerBound < $1.lowerBound }
                var previousTop = floorY
                for span in spans + [ceilingY...ceilingY] {
                    let startIndex = Int(floor(previousTop / resolution)) + 1
                    let endIndex = Int(floor(span.lowerBound / resolution))
                    if startIndex < endIndex {
                        let startY = (Float(startIndex) + 0.5) * resolution
                        grid.observe(camera: [x, startY, z], surface: [x, span.lowerBound, z])
                    }
                    previousTop = max(previousTop, span.upperBound)
                }
                grid.markOccupied(at: [x, floorY, z])
                grid.markOccupied(at: [x, ceilingY, z])
                for span in spans {
                    for yi in Int(floor(span.lowerBound / resolution))...Int(floor(span.upperBound / resolution)) {
                        grid.markOccupied(at: [x, (Float(yi) + 0.5) * resolution, z])
                    }
                }
            }
        }

        for index in -extent...extent {
            let coordinate = (Float(index) + 0.5) * resolution
            for yi in verticalFloor...verticalCeiling {
                let y = (Float(yi) + 0.5) * resolution
                grid.markOccupied(at: [-roomRadius, y, coordinate])
                grid.markOccupied(at: [roomRadius, y, coordinate])
                grid.markOccupied(at: [coordinate, y, -roomRadius])
                grid.markOccupied(at: [coordinate, y, roomRadius])
            }
        }
        return grid
    }
}
