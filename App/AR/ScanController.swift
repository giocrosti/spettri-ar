import ARKit
import AVFoundation
import Combine
import RealityKit
import SwiftUI
import VectorARCore

struct ScanCameraView: UIViewRepresentable {
    let controller: ScanController

    func makeCoordinator() -> ScanController { controller }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(
            frame: .zero,
            cameraMode: !controller.virtual && controller.snapshot.hardwareSupported ? .ar : .nonAR,
            automaticallyConfigureSession: false
        )
        view.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField])
        controller.connect(view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: ScanController) {
        coordinator.disconnect(uiView)
    }
}

@MainActor
final class ScanController: ObservableObject {
    @Published private(set) var snapshot: ScanSnapshot
    @Published private(set) var practice = PracticeSnapshot()
    @Published var aiming = false { didSet { practiceSession.aiming = aiming } }
    @Published var showMesh = true {
        didSet { updateDisplay() }
    }

    private let capabilities = ScanCapabilities()
    private let preferences = GamePreferences.shared
    private let debugRenderer = SceneDebugRenderer()
    private weak var view: ARView?
    private var worker: ScanSessionDelegate?
    private var revision = 0
    private var paused = false
    private var permissionPending = false
    private var barriers: [ScanBarrier] = []
    private var markers: [AnchorEntity] = []
    private var history: [ScanSnapshot] = []
    private var lastLog = -Double.infinity
    private var captureFPS = 0
    private var lastDebugRequest = -Double.infinity
    private var debugRequestRevision: Int?
    private lazy var practiceSession = PracticeSession { [weak self] value in
        self?.practice = value
        self?.updateDisplay()
    }

    let virtual: Bool
    private var room: VirtualRoom?

    init(quickPlay: Bool = false, virtual: Bool = false) {
        self.virtual = virtual
        var initial = ScanSnapshot(quickPlay: quickPlay)
        if quickPlay { initial.arenaRadius = 10 }
        initial.hardwareSupported = capabilities.supported
        initial.capabilities = capabilities.labels
        initial.hasSavedEnvironment = ScanEnvironment.exists
        if !virtual && !initial.hardwareSupported {
            let message = "Serve un iPhone con LiDAR, ricostruzione mesh e profondità della scena."
            initial.suspend("Dispositivo non supportato", message)
            initial.errorMessage = message
        }
        snapshot = initial
    }

    fileprivate func connect(_ view: ARView) {
        self.view = view
        DroneVisual.prewarm()
        // La pistola e' l'arma con cui si comincia: modello e vernice devono essere pronti prima di "Inizia".
        WeaponRig.preload(.p9)
        debugRenderer.connect(view)
        if virtual {
            room = VirtualRoom(view: view)
            Task { @MainActor [weak self, weak view] in
                guard let self, let view, self.view === view else { return }
                self.snapshot.tracking = "Stanza virtuale"
                self.snapshot.isTrackingNormal = true
                self.snapshot.isReady = true
            }
            return
        }
        guard capabilities.supported else { return }
        view.environment.sceneUnderstanding.options = [.occlusion, .physics, .collision, .receivesLighting]
        Task { [weak self, weak view] in
            guard let self, let view, self.view === view else { return }
            self.resume()
        }
    }

    fileprivate func disconnect(_ view: ARView) {
        guard self.view === view else { return }
        stopPractice()
        debugRenderer.disconnect()
        revision += 1
        room?.disconnect()
        room = nil
        if !virtual {
            view.session.pause()
            view.session.delegate = nil
        }
        worker = nil
        self.view = nil
        markers.removeAll()
        barriers.removeAll()
    }

    func pause() {
        guard !virtual, capabilities.supported, !paused else { return }
        practiceSession.pauseForUnsafeTracking()
        paused = true
        revision += 1
        view?.session.pause()
        snapshot.suspend("In pausa", "Riprendi la scansione quando sei pronto.")
        debugRenderer.clear()
        updateDisplay()
    }

    func resume() {
        guard !virtual, capabilities.supported, let view else { return }
        let wasPaused = paused
        paused = false
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            if worker == nil {
                begin(in: view)
            } else if wasPaused, snapshot.errorMessage == nil {
                snapshot.suspend("Rilocalizzazione", "Inquadra una zona già scansionata.")
                let configuration = capabilities.configuration(profile: preferences.graphicsProfile)
                captureFPS = configuration.videoFormat.framesPerSecond
                snapshot.captureFPS = captureFPS
                configureWorker(resuming: true)
                view.session.run(configuration)
            }
        case .notDetermined:
            guard !permissionPending else { return }
            permissionPending = true
            Task { [weak self] in
                _ = await AVCaptureDevice.requestAccess(for: .video)
                guard let self else { return }
                self.permissionPending = false
                if !self.paused { self.resume() }
            }
        default:
            let message = "Consenti l’accesso alla fotocamera nelle Impostazioni di iOS per VECTOR AR."
            snapshot.suspend("Fotocamera non disponibile", message)
            snapshot.errorMessage = message
        }
    }

    func reset() {
        guard !virtual, capabilities.supported else { return }
        stopPractice()
        debugRenderer.clear()
        view?.session.pause()
        view?.session.delegate = nil
        worker = nil
        revision += 1
        replaceBarriers([])
        clearMeasurements(radius: snapshot.arenaRadius)
        if paused {
            snapshot.suspend("In pausa", "Riprendi per iniziare la nuova scansione.")
        } else {
            resume()
        }
    }

    private func clearMeasurements(radius: Float) {
        var initial = ScanSnapshot(quickPlay: snapshot.quickPlay)
        initial.hardwareSupported = capabilities.supported
        initial.capabilities = capabilities.labels
        initial.hasSavedEnvironment = ScanEnvironment.exists
        initial.arenaRadius = radius
        snapshot = initial
    }

    private func begin(in view: ARView, restoring map: ARWorldMap? = nil) {
        view.session.pause()
        view.session.delegate = nil
        debugRenderer.disconnect()
        debugRenderer.connect(view)
        lastDebugRequest = -.infinity
        debugRequestRevision = nil
        clearMeasurements(radius: snapshot.arenaRadius)
        let configuration = capabilities.configuration(profile: preferences.graphicsProfile)
        configuration.initialWorldMap = map
        captureFPS = configuration.videoFormat.framesPerSecond
        snapshot.captureFPS = captureFPS
        snapshot.preferredFPS = DevicePerformance.tuning(for: preferences.graphicsProfile).preferredFPS
        snapshot.profile = preferences.graphicsProfile.label
        if map != nil { snapshot.suspend("Rilocalizzazione", "Inquadra l’ambiente salvato.") }
        let delegate = ScanSessionDelegate(initial: snapshot, restoring: map != nil, profile: preferences.graphicsProfile) { [weak self] id, status in
            self?.receive(id: id, status: status)
        }
        worker = delegate
        configureWorker()
        view.session.delegateQueue = delegate.queue
        view.session.delegate = delegate
        updateDisplay()
        view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction])
    }

    private func configureWorker(resuming: Bool = false) {
        revision += 1
        snapshot.isReady = false
        snapshot.barrierCount = barriers.count
        worker?.configure(revision: revision, radius: snapshot.arenaRadius, barriers: barriers, resuming: resuming)
    }

    private func receive(id: Int, status: ScanSnapshot) {
        guard revision == id, !paused, view != nil else { return }
        let changed = status.tracking != snapshot.tracking
        var next = status
        next.hasSavedEnvironment = snapshot.hasSavedEnvironment
        next.captureFPS = captureFPS
        snapshot = next
        practiceSession.setBoundary(radius: next.arenaRadius, warning: next.boundaryWarning)
        updateDisplay()
        if next.errorMessage != nil { view?.session.pause() }
        if !next.isTrackingNormal { debugRenderer.clear() }
        let now = ProcessInfo.processInfo.systemUptime
        if changed || now - lastLog >= 1 {
            lastLog = now
            if history.count >= 120 { history.removeFirst() }
            history.append(next)
        }
        if adaptCaptureIfNeeded() { return }
        refreshDebugGeometry(at: now)
    }

    /// Downgrade capture on a thermal/power limit without changing world coordinates.
    /// Recovery is treated as a normal tracking pause. A later fresh session may upgrade again.
    private func adaptCaptureIfNeeded() -> Bool {
        let tuning = DevicePerformance.tuning(for: preferences.graphicsProfile)
        guard let view, snapshot.isTrackingNormal, snapshot.errorMessage == nil,
              captureFPS > tuning.preferredFPS else { return false }
        let configuration = capabilities.configuration(profile: preferences.graphicsProfile)
        let lowerFPS = configuration.videoFormat.framesPerSecond
        guard lowerFPS < captureFPS else { return false }
        practiceSession.pauseForUnsafeTracking()
        captureFPS = lowerFPS
        snapshot.captureFPS = lowerFPS
        snapshot.suspend("Rilocalizzazione", "Qualità adattata alla temperatura o al risparmio energetico.")
        debugRenderer.clear()
        configureWorker(resuming: true)
        updateDisplay()
        view.session.run(configuration)
        return true
    }

    private func refreshDebugGeometry(at now: Double) {
        let options = preferences.debugOptions
        guard options.showsEnvironmentGeometry, snapshot.isTrackingNormal else {
            debugRenderer.clearEnvironment(); return
        }
        let tuning = DevicePerformance.tuning(for: preferences.graphicsProfile)
        guard debugRequestRevision == nil, now - lastDebugRequest >= tuning.debugInterval,
              let worker, let transform = view?.session.currentFrame?.camera.transform else { return }
        lastDebugRequest = now
        let id = revision
        debugRequestRevision = id
        let p = transform.columns.3
        let center = SIMD3(p.x, p.y, p.z)
        Task { [weak self] in
            let data = await worker.debugGeometry(options: options, around: center)
            guard let self, self.debugRequestRevision == id else { return }
            self.debugRequestRevision = nil
            guard self.revision == id, self.snapshot.isTrackingNormal, !self.paused else { return }
            self.debugRenderer.renderEnvironment(data, options: self.preferences.debugOptions)
        }
    }

    private func updateDisplay() {
        guard let view else { return }
        if snapshot.isTrackingNormal && (practice.active || snapshot.quickPlay ? preferences.debugOptions.mesh : showMesh) {
            view.debugOptions.insert(.showSceneUnderstanding)
        } else {
            view.debugOptions.remove(.showSceneUnderstanding)
        }
        if snapshot.isTrackingNormal && preferences.debugOptions.colliders { view.debugOptions.insert(.showPhysics) }
        else { view.debugOptions.remove(.showPhysics) }
        for marker in markers { marker.isEnabled = snapshot.isTrackingNormal }
    }

    func setArenaRadius(_ meters: Float) {
        guard meters.isFinite else { return }
        let radius = min(max(meters, 1.5), 10)
        guard snapshot.arenaRadius != radius else { return }
        stopPractice()
        snapshot.arenaRadius = radius
        snapshot.freeVolume = 0
        snapshot.coverage = 0
        snapshot.freeCells = 0
        snapshot.occupiedCells = 0
        snapshot.totalCells = 0
        snapshot.canSaveEnvironment = false
        configureWorker()
    }

    func addBarrierInView() {
        guard !practice.active else { return }
        guard snapshot.isTrackingNormal, let camera = view?.session.currentFrame?.camera,
              case .normal = camera.trackingState,
              let barrier = ScanBarrier(camera: camera.transform) else { return }
        replaceBarriers(barriers + [barrier])
        configureWorker()
    }

    func clearBarriers() {
        guard !practice.active else { return }
        replaceBarriers([])
        configureWorker()
    }

    private func replaceBarriers(_ replacements: [ScanBarrier]) {
        markers.forEach { $0.removeFromParent() }
        markers.removeAll(keepingCapacity: true)
        barriers = replacements
        guard let view else { return }
        for barrier in barriers {
            let marker = AnchorEntity(world: barrier.position)
            let material = UnlitMaterial(color: .systemRed.withAlphaComponent(0.35))
            let box = ModelEntity(mesh: .generateBox(size: ScanBarrier.size), materials: [material])
            box.orientation = simd_quatf(angle: barrier.yaw, axis: SIMD3(0, 1, 0))
            box.generateCollisionShapes(recursive: false)
            box.collision = CollisionComponent(shapes: [.generateBox(size: ScanBarrier.size)],
                mode: .default, filter: CollisionFilter(group: .sceneUnderstanding, mask: []))
            marker.addChild(box)
            marker.isEnabled = snapshot.isTrackingNormal
            view.scene.addAnchor(marker)
            markers.append(marker)
        }
    }

    func saveEnvironment() async throws {
        guard snapshot.canSaveEnvironment, let view else { throw ScanStorageError.unavailable }
        let id = revision
        let data = try await ScanEnvironment.capture(session: view.session)
        guard id == revision, snapshot.canSaveEnvironment else { throw ScanStorageError.unavailable }
        let saved = ScanEnvironment(radius: snapshot.arenaRadius, barriers: barriers, mapData: data)
        try await Task.detached(priority: .utility) { try saved.save() }.value
        snapshot.hasSavedEnvironment = true
    }

    func loadEnvironment() async throws {
        guard capabilities.supported, !paused, let view, worker != nil else { throw ScanStorageError.unavailable }
        stopPractice()
        let id = revision
        let saved = try await Task.detached(priority: .utility) { try ScanEnvironment.read() }.value
        guard id == revision else { throw ScanStorageError.unavailable }
        guard let map = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: saved.mapData)
        else { throw ScanStorageError.invalid }
        snapshot.suspend("Rilocalizzazione", "Inquadra l’ambiente salvato.")
        snapshot.arenaRadius = saved.radius
        replaceBarriers(saved.barriers)
        begin(in: view, restoring: map)
    }

    func deleteEnvironment() throws {
        try ScanEnvironment.delete()
        snapshot.hasSavedEnvironment = false
    }

    func startPractice(config: MatchConfiguration = MatchConfiguration()) {
        guard snapshot.isTrackingNormal, snapshot.isReady, !paused, !practice.active,
              let view, worker != nil || room != nil else { return }
        practiceSession.setBoundary(radius: snapshot.arenaRadius, warning: snapshot.boundaryWarning)
        practiceSession.start(configuration: config, view: view, worker: worker, room: room, debugRenderer: debugRenderer)
    }

    func stopPractice() {
        aiming = false
        if practice.active { practiceSession.stop() }
    }

    func setPracticePaused(_ paused: Bool) {
        practiceSession.setPaused(paused, safeToResume: snapshot.isTrackingNormal && !self.paused)
    }

    func fire() {
        guard snapshot.isTrackingNormal else { return }
        practiceSession.fire()
    }

    func beginFire() {
        guard snapshot.isTrackingNormal else { return }
        practiceSession.beginFire()
    }

    func endFire() { practiceSession.endFire() }

    func switchWeapon() { practiceSession.switchWeapon() }
    func toggleBurst() { practiceSession.toggleBurst() }

    func reloadWeapon() { practiceSession.reloadWeapon() }

    func activateBonus() { practiceSession.activateBonus() }

    func exportDiagnostics() throws -> URL {
        struct Log: Encodable {
            let version = 2
            let meshEnabled: Bool
            let debugOptions: GameDebugOptions
            let current: ScanSnapshot
            let history: [ScanSnapshot]
            let game: GameDiagnosticReport?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let report = Log(meshEnabled: showMesh, debugOptions: preferences.debugOptions, current: snapshot,
                         history: history, game: practiceSession.diagnosticReport())
        let url = FileManager.default.temporaryDirectory.appending(path: "VECTOR-AR-diagnostica.json")
        try encoder.encode(report).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
