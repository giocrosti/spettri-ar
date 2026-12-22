import Foundation
import VectorARCore

struct DebugLine: Sendable {
    let start: SIMD3<Float>
    let end: SIMD3<Float>
}

struct EnvironmentDebugData: Sendable {
    var voxels: [DiagnosticVoxel] = []
    var navigable: [SIMD3<Float>] = []
    var normals: [DebugLine] = []
    var resolution: Float = 0.15
}

struct DebugDroneData: Sendable {
    let position: SIMD3<Float>
    let radius: Float
    let path: [SIMD3<Float>]
}

struct DebugShotData: Sendable {
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let result: ShotResult
    let hasImpact: Bool
}

struct GameDiagnosticReport: Encodable {
    let configuration: MatchConfiguration
    let statistics: MatchStatistics
    let playerEnergy: Float
    let shield: Float
    let weaponEnergy: Float
    let heat: Float
    let wave: Int
    let droneStates: [String]
    let clearances: [String]
    let recentShotResults: [String]
    var metrics: GameplayMetrics = GameplayMetrics()
}
