import ARKit
import RealityKit
import simd
import VectorARCore

@MainActor
protocol WorldQueries: AnyObject {
    func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float?
    func cameraSurface(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float?
    func blocked(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float) -> Bool
    /// La superficie inquadrata per scegliere un punto della stanza, anche dove non copre nessuno.
    func surveyed(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float?
    func floorHeight(below point: SIMD3<Float>) -> Float?
    /// Dove finisce un colpo e come e' girata la superficie, per appoggiarci il foro.
    func struck(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> (distance: Float, normal: SIMD3<Float>)?
}

extension WorldQueries {
    func cameraSurface(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        raycast(origin: origin, direction: direction, length: length)
    }

    func surveyed(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        cameraSurface(origin: origin, direction: direction, length: length)
    }

    func unobstructed(from camera: SIMD3<Float>, to point: SIMD3<Float>) -> Bool {
        let delta = point - camera
        let length = simd_length(delta)
        if let grid = (self as? ARWorldQueries)?.observations,
           !grid.hasNoKnownBarrier(from: camera, to: point) { return false }
        return length < 0.001 || cameraSurface(origin: camera, direction: delta / length, length: length) == nil
    }

    /// Shooting needs positive evidence. An absent mesh hit by itself
    /// does not prove that the player is visible through a reconstruction gap.
    func confirmedSight(camera: SIMD3<Float>, target: SIMD3<Float>, margin: Float = 0) -> Bool {
        if let ar = self as? ARWorldQueries {
            let axis = target - camera
            guard DroneEntry.depthConfirms(distance: simd_length(axis), margin: margin,
                                          measured: ar.depth?.range(axis)),
                  ar.observations?.hasNoKnownBarrier(from: camera, to: target) == true else { return false }
        }
        return clear(camera, target) && clear(target, camera)
    }

    func overlaps(_ point: SIMD3<Float>, radius: Float) -> Bool {
        blocked(from: point, to: point + SIMD3(0, 0.001, 0), radius: radius)
    }

    func floorHeight(below point: SIMD3<Float>) -> Float? {
        raycast(origin: point, direction: [0, -1, 0], length: 5).map { point.y - $0 }
    }

    func clear(_ start: SIMD3<Float>, _ end: SIMD3<Float>) -> Bool {
        let delta = end - start
        let distance = simd_length(delta)
        return distance < 0.001 || raycast(origin: start, direction: delta / distance, length: distance) == nil
    }
}

@MainActor
final class ARWorldQueries: WorldQueries {
    var observations: ScanOccupancyGrid?
    private(set) var cameraPosition: SIMD3<Float>?
    private(set) var depth: DepthCoverFrame?

    func refresh(_ frame: ARFrame?) {
        guard let frame else { depth = nil; cameraPosition = nil; return }
        let c = frame.camera.transform.columns.3
        cameraPosition = SIMD3(c.x, c.y, c.z)
        if depth?.timestamp != frame.timestamp { depth = DepthCoverFrame(frame) }
    }

    func cameraSurface(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        let mesh = raycast(origin: origin, direction: direction, length: length)
        return CoverDepth.nearest(mesh: mesh, depth: depth?.range(direction), length: length)
    }

    private let scene: RealityKit.Scene
    private var spheres: [Float: ShapeResource] = [:]
    private let identity = simd_quatf(angle: 0, axis: [0, 1, 0])

    init(view: ARView) { scene = view.scene }

    func raycast(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        scene.raycast(origin: origin, direction: direction, length: length,
                      query: .nearest, mask: .sceneUnderstanding, relativeTo: nil).first?.distance
    }

    func struck(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> (distance: Float, normal: SIMD3<Float>)? {
        let mesh = scene.raycast(origin: origin, direction: direction, length: length,
                                 query: .nearest, mask: .sceneUnderstanding, relativeTo: nil).first
        guard let distance = CoverDepth.nearest(mesh: mesh?.distance, depth: depth?.range(direction), length: length) else { return nil }
        // Il sensore vede qualcosa che nella mappa non c'e': il verso non si sa, vale quello di chi spara.
        guard let mesh, distance >= mesh.distance - 0.05, simd_length(mesh.normal) > 0.5 else { return (distance, -direction) }
        let normal = simd_normalize(mesh.normal)
        return (distance, simd_dot(normal, direction) > 0 ? -normal : normal)
    }

    func surveyed(origin: SIMD3<Float>, direction: SIMD3<Float>, length: Float) -> Float? {
        let whole = scene.raycast(origin: origin, direction: direction, length: length,
                                  query: .nearest, mask: HouseView.survey, relativeTo: nil).first?.distance
        // Mentre si scansiona la mappa fatta manca, o non comprende la stanza nuova.
        return CoverDepth.nearest(mesh: whole, depth: cameraSurface(origin: origin, direction: direction, length: length), length: length)
    }

    func blocked(from: SIMD3<Float>, to: SIMD3<Float>, radius: Float) -> Bool {
        let sphere = spheres[radius] ?? ShapeResource.generateSphere(radius: radius)
        spheres[radius] = sphere
        return !scene.convexCast(convexShape: sphere, fromPosition: from, fromOrientation: identity,
                                 toPosition: to, toOrientation: identity, query: .any,
                                 mask: .sceneUnderstanding, relativeTo: nil).isEmpty
    }
}
