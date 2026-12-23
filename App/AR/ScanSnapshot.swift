import ARKit
import VectorARCore

struct ScanSnapshot: Encodable, Sendable {
    var quickPlay = false
    var tracking = "Avvio"
    var instruction = "Tieni fermo l’iPhone e inquadra l’ambiente."
    var hardwareSupported = false
    var isTrackingNormal = false
    var isReady = false
    var anchorCount = 0
    var triangleCount = 0
    var freeVolume = 0.0
    var coverage = 0.0
    var fps = 0.0
    var frameTimeMS = 0.0
    var thermalState = "In attesa"
    var captureFPS = 0
    var preferredFPS = 60
    var profile = "Bilanciato"
    var capabilities: [String] = []
    var errorMessage: String?
    var barrierCount = 0
    var surfaces: [String] = []
    var arenaRadius: Float = 3
    var boundaryWarning = false
    var unobservedSectors: [String] = []
    var canSaveEnvironment = false
    var hasSavedEnvironment = false
    var freeCells = 0
    var occupiedCells = 0
    var totalCells = 0
    var geometryFresh = false

    var safety: ArenaSafety {
        ArenaSafety(trackingNormal: isTrackingNormal, scanReady: isReady, nearBoundary: boundaryWarning)
    }

    mutating func suspend(_ state: String, _ guidance: String) {
        tracking = state
        instruction = guidance
        isTrackingNormal = false
        isReady = false
        geometryFresh = false
        canSaveEnvironment = false
        boundaryWarning = false
        fps = 0
        frameTimeMS = 0
    }
}

struct ScanCapabilities {
    private let tracking = ARWorldTrackingConfiguration.isSupported
    private let mesh = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
    private let classified = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
    private let depth = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    private let smoothed = ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)

    var supported: Bool { tracking && (classified || mesh) && (depth || smoothed) }

    var labels: [String] {
        var result: [String] = []
        if tracking { result += ["Tracking 3D", "Piani orizzontali", "Piani verticali"] }
        if mesh { result.append("Mesh LiDAR") }
        if classified { result.append("Mesh classificata") }
        if depth { result.append("Profondità") }
        if smoothed { result.append("Profondità filtrata") }
        return result
    }

    func configuration(profile: GraphicsProfile) -> ARWorldTrackingConfiguration {
        let config = ARWorldTrackingConfiguration()
        config.environmentTexturing = .automatic
        config.wantsHDREnvironmentTextures = true
        config.sceneReconstruction = classified ? .meshWithClassification : .mesh
        // On iOS 18 these plane options are part of world tracking, without separate probes.
        config.planeDetection = [.horizontal, .vertical]
        if depth { config.frameSemantics.insert(.sceneDepth) }
        if smoothed && ARWorldTrackingConfiguration.supportsFrameSemantics(
            config.frameSemantics.union(.smoothedSceneDepth)
        ) {
            config.frameSemantics.insert(.smoothedSceneDepth)
        }
        let tuning = DevicePerformance.tuning(for: profile)
        let formats = ARWorldTrackingConfiguration.supportedVideoFormats
        let matching = formats.filter { $0.framesPerSecond == tuning.preferredFPS }
        if let format = (profile == .high && tuning.preferredFPS == 60 ? matching.first : matching.last)
            ?? formats.filter({ $0.framesPerSecond <= tuning.preferredFPS }).max(by: { $0.framesPerSecond < $1.framesPerSecond }) {
            config.videoFormat = format
        }
        return config
    }

    /// Con la casa gia' mappata bastano posizione e luce: niente LiDAR, niente piani. Il formato resta
    /// a 60 immagini anche a telefono caldo: a 30 il gioco si vedeva a scatti per tutta la partita.
    func playing() -> ARWorldTrackingConfiguration {
        let config = ARWorldTrackingConfiguration()
        config.environmentTexturing = .automatic
        config.wantsHDREnvironmentTextures = false
        let calm = DevicePerformance.thermal == .critical || ProcessInfo.processInfo.isLowPowerModeEnabled
        if let format = ARWorldTrackingConfiguration.supportedVideoFormats.last(where: { $0.framesPerSecond == (calm ? 30 : 60) }) {
            config.videoFormat = format
        }
        return config
    }
}
