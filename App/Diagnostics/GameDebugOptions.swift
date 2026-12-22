import Foundation

struct GameDebugOptions: Codable, Equatable, Sendable {
    var mesh = false
    var normals = false
    var colliders = false
    var voxels = false
    var navigable = false
    var shotRays = false
    var paths = false
    var impacts = false
    var aiStates = false
    var obstacleDistance = false
    var fps = false
    var frameTime = false
    var anchorCount = false
    var triangleCount = false
    var thermal = false
    var tracking = false

    var showsEnvironmentGeometry: Bool { normals || voxels || navigable }
    var showsGameGeometry: Bool { colliders || shotRays || paths || impacts }
}
