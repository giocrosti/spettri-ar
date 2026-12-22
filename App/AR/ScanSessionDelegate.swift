import ARKit
import Foundation
import VectorARCore
import simd

/// ARKit callbacks and grid mutations share the scan queue. Mesh conversion is
/// budgeted on a worker and navigation consumes immutable snapshots.
final class ScanSessionDelegate: NSObject, ARSessionDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "it.vectorar.scan", qos: .userInitiated)
    private let meshQueue = DispatchQueue(label: "it.vectorar.mesh", qos: .userInitiated)
    private let navigationQueue = DispatchQueue(label: "it.vectorar.navigation", qos: .userInitiated)
    private let snapshotLock = NSLock()
    private var meshRevision: UInt64 = 0
    var geometryRevision: UInt64 { snapshotLock.withLock { meshRevision } }
    private var publishedEnvironment: EnvironmentSnapshot?
    var gridSnapshot: ScanOccupancyGrid? {
        snapshotLock.withLock { publishedEnvironment?.grid }
    }

    private struct EnvironmentSnapshot: Sendable {
        let grid: ScanOccupancyGrid
        let colliders: [CollisionMesh]
        let pathBudget: Int
    }

    /// Retains ARKit's anchor and its geometry until the single worker batch copies it.
    private struct PendingMeshUpdate: @unchecked Sendable {
        let anchor: ARMeshAnchor
        let requestedAt: TimeInterval
    }

    /// At most one frame is retained for deferred depth processing, on the scan queue.
    private struct DepthWork: @unchecked Sendable {
        let frame: ARFrame
        let step: Int
    }
    private let publish: @MainActor @Sendable (Int, ScanSnapshot) -> Void
    private let profile: GraphicsProfile
    private var tuning: PerformanceTuning
    private var revision = 0
    private var status: ScanSnapshot
    private var grid: ScanOccupancyGrid
    private var meshes: [UUID: WorldMesh] = [:]
    private var planes: [UUID: ARPlaneAnchor.Alignment] = [:]
    private var barrierCells: Set<SIMD3<Int>> = []
    private var barrierColliders: [CollisionMesh] = []
    private var lastMeshUpdate: [UUID: TimeInterval] = [:]
    private var pendingMeshUpdates: [UUID: PendingMeshUpdate] = [:]
    private var inFlightMeshes: [UUID: TimeInterval] = [:]
    private var meshJobRunning = false
    private var depthJobRunning = false
    private var lastGridPublish = -Double.infinity
    private var observedAngles: Set<Int> = []
    private var lastSample = -Double.infinity
    private var lastDepth = -Double.infinity
    private var lastReport = -Double.infinity
    private var fpsStart: TimeInterval?
    private var frameCount = 0
    private var interrupted = false
    private var recoveryStart: TimeInterval?
    private var recovering: Bool
    private var normalSince: TimeInterval?
    private var failed = false

    init(initial: ScanSnapshot, restoring: Bool, profile: GraphicsProfile,
         publish: @escaping @MainActor @Sendable (Int, ScanSnapshot) -> Void) {
        self.publish = publish
        self.profile = profile
        tuning = DevicePerformance.tuning(for: profile)
        self.status = initial
        self.recovering = restoring
        grid = Self.makeGrid(radius: initial.arenaRadius)
        super.init()
    }

    private static func makeGrid(radius: Float) -> ScanOccupancyGrid {
        ScanOccupancyGrid(halfExtent: SIMD3(radius, 1.8, radius))
    }

    func configure(revision: Int, radius: Float, barriers: [ScanBarrier], resuming: Bool) {
        queue.async { [self] in
            self.revision = revision
            status.isReady = false
            if radius != status.arenaRadius {
                status.arenaRadius = radius
                grid = grid.resized(halfExtent: SIMD3(radius, 1.8, radius))
                for mesh in meshes.values {
                    for point in mesh.vertices { grid.markOccupied(at: point) }
                }
                lastDepth = -.infinity
            }
            status.barrierCount = barriers.count
            barrierCells.removeAll(keepingCapacity: true)
            barrierColliders = barriers.map { CollisionMesh.box(center: $0.position, size: ScanBarrier.size, yaw: $0.yaw) }
            for barrier in barriers { indexBarrier(barrier) }
            if resuming {
                interrupted = false
                startRecovery()
            }
            lastGridPublish = -.infinity
            lastReport = -.infinity
        }
    }

    /// Keep artificial barriers out of the measured coverage denominator and numerator.
    private func indexBarrier(_ barrier: ScanBarrier) {
        let half = ScanBarrier.size * 0.5
        let step = grid.resolution / 2
        let rotation = simd_quatf(angle: barrier.yaw, axis: SIMD3(0, 1, 0))
        for x in stride(from: -half.x, through: half.x, by: step) {
            for y in stride(from: -half.y, through: half.y, by: step) {
                for z in [-half.z, 0, half.z] {
                    let p = (barrier.position + rotation.act(SIMD3(x, y, z))) / grid.resolution
                    guard simd_length_squared(p) < 1_000_000 else { continue }
                    barrierCells.insert(SIMD3(Int(floor(p.x)), Int(floor(p.y)), Int(floor(p.z))))
                }
            }
        }
    }

    private func startRecovery() {
        recovering = true
        recoveryStart = nil
        normalSince = nil
        fpsStart = nil
        lastDepth = -.infinity
        lastGridPublish = -.infinity
        snapshotLock.withLock { publishedEnvironment = nil }
        lastReport = -.infinity
        status.suspend("Rilocalizzazione", "Inquadra una zona già scansionata.")
    }

    func sessionWasInterrupted(_ session: ARSession) {
        interrupted = true
        status.suspend("Interruzione", "Scansione sospesa. Attendi il ritorno della fotocamera.")
        report()
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        interrupted = false
        startRecovery()
        report()
    }

    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        fail("Sessione AR non disponibile (codice \((error as NSError).code)). Reimposta la scansione.")
    }

    private func fail(_ message: String) {
        failed = true
        status.suspend("Scansione sospesa", message)
        status.errorMessage = message
        report()
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { update(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { update(anchors) }

    private func update(_ anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARMeshAnchor }) { snapshotLock.withLock { meshRevision &+= 1 } }
        guard !failed, !interrupted, !recovering else { return }
        let now = ProcessInfo.processInfo.systemUptime
        for anchor in anchors {
            if let mesh = anchor as? ARMeshAnchor {
                let id = anchor.identifier
                let requestedAt = pendingMeshUpdates[id]?.requestedAt ?? now
                pendingMeshUpdates[id] = PendingMeshUpdate(anchor: mesh, requestedAt: requestedAt)
            } else if let plane = anchor as? ARPlaneAnchor {
                planes[anchor.identifier] = plane.alignment
            }
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARMeshAnchor }) { snapshotLock.withLock { meshRevision &+= 1 } }
        for anchor in anchors {
            meshes.removeValue(forKey: anchor.identifier)
            lastMeshUpdate.removeValue(forKey: anchor.identifier)
            pendingMeshUpdates.removeValue(forKey: anchor.identifier)
            inFlightMeshes.removeValue(forKey: anchor.identifier)
            planes.removeValue(forKey: anchor.identifier)
        }
        // Historical occupied evidence stays blocked until a fresh scan.
    }

    private func processMeshBudget() {
        guard !meshJobRunning, !pendingMeshUpdates.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let budget = tuning.preferredFPS == 30 ? 2 : 5
        let eligible = pendingMeshUpdates.filter { now - (lastMeshUpdate[$0.key] ?? -.infinity) >= tuning.meshInterval }
            .sorted { $0.value.requestedAt < $1.value.requestedAt }
        let batch = eligible.prefix(budget).map { $0.value }
        guard !batch.isEmpty else { return }
        for request in batch {
            let id = request.anchor.identifier
            pendingMeshUpdates.removeValue(forKey: id)
            lastMeshUpdate[id] = now
            inFlightMeshes[id] = request.requestedAt
        }
        meshJobRunning = true
        meshQueue.async { [self] in
            let copies = batch.map { (id: $0.anchor.identifier, mesh: WorldMesh($0.anchor)) }
            queue.async { [self] in
                defer { meshJobRunning = false }
                for (id, copy) in copies {
                    // A removed anchor or a reset must never be restored by a late worker result.
                    guard inFlightMeshes.removeValue(forKey: id) != nil,
                          !failed, !interrupted, !recovering else { continue }
                    meshes[id] = copy
                    if let copy {
                        for vertex in copy.vertices { grid.markOccupied(at: vertex) }
                    }
                }
            }
        }
    }

    private var needsEntrySample = false

    func requestEntrySample() {
        queue.async { [weak self] in self?.needsEntrySample = true }
    }

    private func scheduleDepth(_ frame: ARFrame) {
        guard !depthJobRunning else { return }
        depthJobRunning = true
        let work = DepthWork(frame: frame, step: tuning.depthStep)
        queue.async { [self] in
            defer { depthJobRunning = false }
            guard !failed, !interrupted, !recovering, status.isTrackingNormal else { return }
            let c = work.frame.camera.transform.columns.3
            let camera = SIMD3(c.x, c.y, c.z)
            let protection = collisionMeshes
            // The profile's sparse grid may leave holes even with a stationary
            // camera. Refine the central area only while waiting for an entry.
            if needsEntrySample {
                needsEntrySample = false
                DepthSampler.sample(work.frame, step: 4, central: true) { point in
                    grid.observe(camera: camera, surface: point, timestamp: work.frame.timestamp, meshes: protection)
                    lastDepth = work.frame.timestamp
                }
            }
            DepthSampler.sample(work.frame, step: work.step) { point in
                grid.observe(camera: camera, surface: point, timestamp: work.frame.timestamp, meshes: protection)
                lastDepth = work.frame.timestamp
                let ray = point - camera
                guard ray.x * ray.x + ray.z * ray.z > 0.25 else { return }
                let angle = atan2(ray.x, -ray.z) / (Float.pi / 12)
                observedAngles.insert((Int(floor(angle)) + 27) % 24)
            }
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard !failed, !interrupted else { return }
        let now = frame.timestamp
        if recovering {
            if recoveryStart == nil { recoveryStart = now }
            if let recoveryStart, now - recoveryStart > 20 {
                fail("Rilocalizzazione non riuscita. Reimposta la scansione e inquadra di nuovo la stanza.")
                return
            }
        }
        switch frame.camera.trackingState {
        case .notAvailable:
            suspend("Non disponibile", "Attendi il ritorno del tracking.")
            return
        case .limited(let reason):
            switch reason {
            case .initializing: suspend("Avvio", "Muovi lentamente l’iPhone verso una superficie illuminata.")
            case .excessiveMotion: suspend("Movimento rapido", "Rallenta e tieni fermo l’iPhone.")
            case .insufficientFeatures: suspend("Pochi dettagli", "Inquadra oggetti ben illuminati e con dettagli visibili.")
            case .relocalizing:
                if !recovering { startRecovery(); report() }
                suspend("Rilocalizzazione", "Inquadra una zona già scansionata.")
            @unknown default: suspend("Tracking limitato", "Attendi il ritorno del tracking.")
            }
            return
        case .normal: break
        @unknown default:
            suspend("Non disponibile", "Attendi il ritorno del tracking.")
            return
        }
        if normalSince == nil { normalSince = now }
        if recovering {
            guard let normalSince, now - normalSince >= 1,
                  frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending else { return }
            recovering = false
            meshes.removeAll(keepingCapacity: true)
            lastMeshUpdate.removeAll(keepingCapacity: true)
            pendingMeshUpdates.removeAll(keepingCapacity: true)
            inFlightMeshes.removeAll(keepingCapacity: true)
            planes.removeAll(keepingCapacity: true)
            update(frame.anchors)
        }

        measureFPS(at: now)
        let thermal = ProcessInfo.processInfo.thermalState
        tuning = DevicePerformance.tuning(for: profile)
        if thermal == .critical {
            status.thermalState = "Critico"
            fail("Temperatura critica. Lascia raffreddare l’iPhone e reimposta la scansione.")
            return
        }
        processMeshBudget()
        let c = frame.camera.transform.columns.3
        if now - lastSample >= tuning.scanInterval && !depthJobRunning {
            lastSample = now
            scheduleDepth(frame)
        }
        if now - lastGridPublish >= 0.4 {
            publishEnvironment()
            lastGridPublish = now
        }
        guard now - lastReport >= 0.25 else { return }
        lastReport = now
        status.isTrackingNormal = true
        status.tracking = "Stabile"
        status.preferredFPS = tuning.preferredFPS
        status.profile = profile.label
        status.thermalState = switch thermal {
        case .nominal: "Normale"
        case .fair: "Moderato"
        case .serious: "Elevato"
        case .critical: "Critico"
        @unknown default: "Sconosciuto"
        }
        status.boundaryWarning = max(abs(c.x), abs(c.z)) >= status.arenaRadius - 0.4
        status.geometryFresh = isGeometryFresh
        summarize(hasDepth: now - lastDepth < 1, withinArena: max(abs(c.x), abs(c.z)) <= status.arenaRadius)
        status.canSaveEnvironment = status.geometryFresh && frame.worldMappingStatus == .mapped && status.triangleCount > 0 && now - lastDepth < 1
        report()
    }

    private func suspend(_ tracking: String, _ guidance: String) {
        normalSince = nil
        fpsStart = nil
        lastDepth = -.infinity
        lastReport = -.infinity
        guard status.tracking != tracking || status.instruction != guidance else { return }
        status.suspend(tracking, guidance)
        report()
    }

    private func measureFPS(at now: TimeInterval) {
        guard let start = fpsStart else { fpsStart = now; frameCount = 0; return }
        frameCount += 1
        let elapsed = now - start
        guard elapsed >= 1 else { return }
        status.fps = Double(frameCount) / elapsed
        status.frameTimeMS = 1_000 * elapsed / Double(frameCount)
        fpsStart = now
        frameCount = 0
    }

    private func summarize(hasDepth: Bool, withinArena: Bool) {
        let summary = grid.summary
        let blocked = barrierCells.lazy.filter { [self] cell in
            let center = (SIMD3<Float>(cell) + SIMD3<Float>(repeating: 0.5)) * grid.resolution
            return grid.state(at: center) == .free
        }.count
        status.freeCells = summary.freeCells - blocked
        status.occupiedCells = summary.occupiedCells + blocked
        status.totalCells = summary.totalCells
        status.freeVolume = Double(status.freeCells) * pow(Double(grid.resolution), 3)
        status.coverage = summary.observedFraction
        status.anchorCount = meshes.count
        status.triangleCount = meshes.values.reduce(0) { $0 + $1.triangleIndices.count / 3 }
        var surfaces = meshes.values.reduce(into: Set<String>()) { $0.formUnion($1.surfaces) }
        let horizontal = planes.values.contains(.horizontal)
        let vertical = planes.values.contains(.vertical)
        if horizontal { surfaces.insert("Piano orizzontale") }
        if vertical { surfaces.insert("Piano verticale") }
        status.surfaces = surfaces.sorted()
        let sectors = ["davanti", "destra", "dietro", "sinistra"]
        status.unobservedSectors = sectors.indices.compactMap { index in
            observedAngles.filter { $0 / 6 == index }.count < 3 ? sectors[index] : nil
        }

        status.isReady = false
        if status.quickPlay && withinArena {
            status.isReady = true
            status.instruction = status.boundaryWarning ? "Sei vicino al limite dell’arena. Controlla lo spazio." : "Rilevamento in tempo reale"
        } else if status.boundaryWarning {
            status.instruction = "Sei vicino al limite dell’arena o oltre. Fermati e controlla lo spazio."
        } else if !status.geometryFresh {
            status.instruction = "Geometria in aggiornamento. Attendi prima di giocare."
        } else if !hasDepth {
            status.instruction = "Inquadra una superficie opaca entro 5 metri."
        } else if !surfaces.contains("Pavimento") && !horizontal {
            status.instruction = "Inquadra il pavimento."
        } else if !surfaces.contains("Parete") && !vertical {
            status.instruction = "Scansiona le pareti."
        } else if !status.unobservedSectors.isEmpty {
            status.instruction = "Ruota lentamente l’iPhone e inquadra gli angoli della stanza."
        } else if status.triangleCount < 100 || status.freeVolume < 3 || status.coverage < min(0.05, 6 / (4 * pow(Double(status.arenaRadius), 2) * 3.6)) {
            status.instruction = "Completa la scansione delle zone senza mesh."
        } else {
            status.isReady = true
            status.instruction = "Ambiente pronto. Verifica gli ostacoli e i limiti dell’arena."
        }
    }

    private func report() {
        DispatchQueue.main.async { [publish, revision, status] in publish(revision, status) }
    }

    private var isGeometryFresh: Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let limit = max(0.35, tuning.meshInterval * 2.5)
        return pendingMeshUpdates.values.allSatisfy { now - $0.requestedAt <= limit }
            && inFlightMeshes.values.allSatisfy { now - $0 <= limit }
    }

    private var collisionMeshes: [CollisionMesh] {
        meshes.values.map(\.collider) + barrierColliders
    }

    private func publishEnvironment() {
        let snapshot = EnvironmentSnapshot(grid: grid, colliders: collisionMeshes, pathBudget: tuning.pathBudget)
        snapshotLock.withLock { publishedEnvironment = snapshot }
    }

    func debugGeometry(options: GameDebugOptions, around center: SIMD3<Float>) async -> EnvironmentDebugData {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard status.isTrackingNormal, !failed, !interrupted, !recovering else {
                    continuation.resume(returning: EnvironmentDebugData()); return
                }
                var result = EnvironmentDebugData(resolution: grid.resolution)
                if options.voxels || options.navigable {
                    let samples = grid.sampleDebug(around: center, halfExtent: 1.5,
                        maxCount: tuning.preferredFPS == 30 ? 90 : 180, includeUnknown: options.voxels)
                    if options.voxels { result.voxels = samples }
                    if options.navigable {
                        let colliders = collisionMeshes
                        result.navigable = samples.lazy.filter { $0.state == .free }.prefix(50).compactMap { voxel in
                            ArenaCollision.canMove(from: voxel.center, to: voxel.center, radius: 0.2, margin: 0.06,
                                                   meshes: colliders, grid: grid) ? voxel.center : nil
                        }
                    }
                }
                if options.normals {
                    for mesh in meshes.values {
                        let count = mesh.triangleIndices.count / 3
                        guard count > 0 else { continue }
                        let strideValue = max(1, count / 10)
                        for face in stride(from: 0, to: count, by: strideValue) {
                            let indices = mesh.triangleIndices
                            let i = face * 3
                            let a = Int(indices[i]), b = Int(indices[i + 1]), c = Int(indices[i + 2])
                            guard mesh.vertices.indices.contains(a), mesh.vertices.indices.contains(b), mesh.vertices.indices.contains(c) else { continue }
                            let p = mesh.vertices[a], q = mesh.vertices[b], r = mesh.vertices[c]
                            let centroid = (p + q + r) / 3
                            let normal = simd_cross(q - p, r - p)
                            guard simd_length_squared(normal) > 0.000001, simd_distance(centroid, center) <= 3 else { continue }
                            result.normals.append(DebugLine(start: centroid, end: centroid + simd_normalize(normal) * 0.12))
                            if result.normals.count >= 72 { break }
                        }
                        if result.normals.count >= 72 { break }
                    }
                }
                continuation.resume(returning: result)
            }
        }
    }

    func debugClearance(at position: SIMD3<Float>) async -> Float {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard status.isTrackingNormal, !failed, !interrupted, !recovering else { continuation.resume(returning: 0); return }
                continuation.resume(returning: ArenaCollision.verifiedClearance(at: position, meshes: collisionMeshes, grid: grid))
            }
        }
    }

    func planPath(from position: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float) async -> [SIMD3<Float>]? {
        guard let snapshot = snapshotLock.withLock({ publishedEnvironment }) else { return nil }
        return await withCheckedContinuation { continuation in
            navigationQueue.async {
                continuation.resume(returning: ArenaNavigation.path(from: position, to: goal, radius: radius,
                    margin: 0.04, meshes: snapshot.colliders, grid: snapshot.grid, maxExpandedNodes: snapshot.pathBudget))
            }
        }
    }
}
