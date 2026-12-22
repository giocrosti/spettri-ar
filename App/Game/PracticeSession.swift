import ARKit
import Combine
import RealityKit
import Foundation
import simd
import VectorARCore

struct DroneIndicator: Identifiable, Equatable {
    let id: Int
    let kind: DroneKind
    let bearing: Double
    let distance: Float
}

struct PracticeSnapshot: Equatable {
    var indicators: [DroneIndicator] = []
    var bossHealth: Float?
    var intermission: Float = 0
    var showWave = false
    var entryBlocked = false
    var boundaryWarning = false
    var active = false
    var paused = false
    var finished = false
    var canFire = false
    var hasTarget = false
    var score = 0
    var shots = 0
    var hits = 0
    var kills = 0
    var playerEnergy = 100
    var damageIntensity = 0.0
    var damageBearing = 0.0
    var droneEnergy = 100
    var droneState = "Generazione"
    var wave = 1
    var activeDrones = 0
    var remainingTime: Double?
    var weaponEnergy: Float = 100
    var heat: Float = 0
    var shield: Float = 0
    var weaponName = "LX-1 Laser"
    var spareName = ""
    var switching = false
    var canToggleBurst = false
    var reticleOffset = SIMD2<Float>.zero
    var modeName = "Allenamento"
    var isSurvival = false
    var reloadRemaining: Float = 0
    var ammo = 0
    var magazineCapacity = 0
    var reloadProgress = 1.0
    var needsReload = false
    var shotSequence = 0
    var onTarget = false
    var hitMarker = false
    var killMarker = false
    var shieldMarker = false
    var blockedMarker = false
    var damageIndicators: [DroneDamageIndicator] = []
    var incomingShots = 0
    var attackWarning = false
    var semiAutomatic = true
    var weaponMode = "Tiro singolo"
    var overheated = false
    var bonusName: String?
    var canUseBonus = false
    var accuracy = 0.0
    var combo = 0
    var bestStreak = 0
    var elapsed: Float = 0
    var charging = false
    var chargeProgress = 0.0
    var message = "Avvia una partita dopo la scansione."
    #if DEBUG && targetEnvironment(simulator)
    var staticTestReady = false
    #endif
    var shotCounts: [String: Int] = [:]
    var lastBlockGap: Float?
    var debugDrones: [String] = []
    var debugClearances: [String] = []
}

/// Single-player match presentation and integration with the live AR environment.
/// MatchRules alone decides combat statistics, weapon state, waves and victory/end conditions.
@MainActor
final class PracticeSession {
    private let safetyMargin: Float = 0.06
    private let audio = GameAudio()
    private let haptics = GameHaptics()
    private let effects = GameEffects()
    private let rig = WeaponRig()
    private let arrival = DroneArrival()
    private var aimedID: Int?
    private var stepIndex = 0
    private var geometryRevision: UInt64 = 0
    private var director = AttackDirector()
    private var cameraVelocity = SIMD3<Float>.zero
    private var heartbeatAt = 0.0
    private var pickup: SupplyDrop?
    private var nextPickup = 10.0
    private var pickupIndex = 0
    private var waveBannerEnd = 1.8
    private var previousCapsule: SIMD3<Float>?
    private var impactTime = -Double.infinity
    private var impactStrength = 0.0
    var aiming = false
    private let presentation = CombatPresentation()
    private var markerUntil = 0.0
    private let preferences = GamePreferences.shared
    private let onChange: @MainActor (PracticeSnapshot) -> Void
    private var state = PracticeSnapshot()
    private var lastPublished: PracticeSnapshot?
    private var metrics = GameplayMetrics()
    private var frameCosts = FrameProfile.Costs()
    private var previousFrame: (start: Double, count: Int, thermal: String, wave: Int, fps: Int)?
    private var nowMS: Double { ProcessInfo.processInfo.systemUptime * 1000 }
    private var settings = GameplayTuning()
    private var rules = MatchRules(configuration: MatchConfiguration())
    private weak var view: ARView?
    private var worker: ScanSessionDelegate?
    private var subscription: (any Cancellable)?
    private var clock = SimulationClock()
    private var world: (any WorldQueries)?
    private var navigationGrid: ScanOccupancyGrid? {
        (world as? VirtualRoom)?.grid ?? worker?.gridSnapshot
    }
    private var boundary: Float = 10
    private var warned = false
    private var blockedInput = false
    private var simulationTime = 0.0
    private var lastHUD = 0.0
    private var previousPlayerPosition: SIMD3<Float>?
    private var projectiles: [Int: EnemyProjectile] = [:]
    private var nextProjectileID = 0
    private var drones: [Int: ActiveDrone] = [:]
    private var epoch = 0
    private var search = EntrySearch()
    private var nextRefinement = 0.0
    private var nextSpawnTime = 0.0
    private var fireHeld = false
    private var accessibilityCharge = false
    private var historyRecorded = false
    private weak var debugRenderer: SceneDebugRenderer?
    private var debugShots: [DebugShotData] = []
    private var lastDebug = -Double.infinity
    private var clearanceInFlight = false
    private var lastDroneLabels: [String] = []
    private var lastClearances: [String] = []
    private var lastDiagnosticReport: GameDiagnosticReport?
    #if DEBUG && targetEnvironment(simulator)
    private var movingShotTest: Bool {
        world is VirtualRoom && ProcessInfo.processInfo.arguments.contains("-MovingShotTest")
    }

    private func aimMovingTest() {
        guard movingShotTest, let room = world as? VirtualRoom, let drone = drones.values.first else { return }
        room.aimForTest(at: drone.model.position(relativeTo: nil))
    }
    #endif

    init(onChange: @escaping @MainActor (PracticeSnapshot) -> Void) {
        self.onChange = onChange
    }

    func start(configuration: MatchConfiguration, view: ARView, worker: ScanSessionDelegate?, room: VirtualRoom?, debugRenderer: SceneDebugRenderer) {
        stop()
        self.view = view
        self.worker = worker
        self.debugRenderer = debugRenderer
        debugShots.removeAll(keepingCapacity: true)
        lastDroneLabels.removeAll()
        lastClearances.removeAll()
        lastDebug = -.infinity
        clearanceInFlight = false
        effects.connect(view)
        rig.onBounce = { [weak self] point in self?.audio.play(.casing, at: point) }
        rig.connect(view, weapon: configuration.weapon, room: room)
        aimedID = nil
        stepIndex = 0
        director.reset()
        impactTime = -.infinity
        heartbeatAt = 0
        waveBannerEnd = 1.8
        nextPickup = 10
        pickupIndex = 0
        markerUntil = 0
        aiming = false
        audio.start()
        settings = TuningStore.shared.tuning
        metrics = GameplayMetrics()
        previousFrame = nil
        rules = MatchRules(configuration: configuration, tuning: settings)
        rules.automaticReload = preferences.automaticReload
        rules.equipSpare(configuration.weapon.primary ? preferences.secondary : preferences.primary)
        historyRecorded = false
        state = PracticeSnapshot(active: true, message: "Cerco spazio libero verificato per i droni.")
        search = EntrySearch()
        nextRefinement = 0
        nextSpawnTime = 0
        if let room { world = room } else { world = ARWorldQueries(view: view) }
        #if DEBUG && targetEnvironment(simulator)
        if movingShotTest { rules.trainingDrone = .scout }
        #endif
        simulationTime = 0
        lastHUD = 0
        blockedInput = false
        clock = SimulationClock()
        previousPlayerPosition = nil
        previousCapsule = nil
        cameraVelocity = .zero
        nextProjectileID = 0
        publish()
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.frame(seconds: event.deltaTime) }
        }
    }

    func setBoundary(radius: Float, warning: Bool) {
        boundary = radius
        warned = warning
    }

    func stop() {
        if state.active {
            cancelInput()
            if !rules.isFinished { rules.finish() }
            recordResult()
            lastDiagnosticReport = diagnosticReport()
        }
        epoch += 1
        subscription?.cancel()
        subscription = nil
        world = nil
        removeProjectiles()
        presentation.clear()
        removeDrones(requeue: false)
        pickup?.remove()
        pickup = nil
        arrival.clear()
        rig.disconnect()
        effects.disconnect()
        debugRenderer?.clearGame()
        audio.stop()
        haptics.stop()
        view = nil
        worker = nil
        state = PracticeSnapshot()
        lastPublished = nil
        onChange(state)
    }

    func setPaused(_ paused: Bool, safeToResume: Bool = false) {
        guard state.active, !rules.isFinished else { return }
        if paused {
            guard !state.paused else { return }
            suspend(message: "Partita in pausa.")
        } else if safeToResume {
            state.paused = false
            state.message = ""
            clock = SimulationClock()
            blockedInput = false
            previousPlayerPosition = nil
            previousCapsule = nil
            cameraVelocity = .zero
            audio.start()
            publish()
        }
    }

    func pauseForUnsafeTracking() {
        guard state.active, !state.paused, !rules.isFinished else { return }
        metrics.record("pause.tracking")
        suspend(message: "Tracking o confini non sicuri. Fermati e riprendi quando l’ambiente è stabile.")
    }

    private func suspend(message: String) {
        previousFrame = nil
        epoch += 1
        cancelInput()
        previousPlayerPosition = nil
        previousCapsule = nil
        cameraVelocity = .zero
        effects.clear()
        debugRenderer?.clearGame()
        clearanceInFlight = false
        audio.pause()
        state.paused = true
        state.message = message
        publish()
    }

    func beginFire() {
        guard !blockedInput, state.active, !state.paused, !rules.isFinished, !fireHeld else { return }
        guard rules.switchRemaining == 0 else { return }
        if rules.needsReload { feedback(.emptyClick); return }
        fireHeld = true
        if rules.configuration.weapon == .lxc {
            rules.beginCharge()
            if rules.isCharging { feedback(.charging) }
            publish()
        } else {
            submitShot()
        }
    }

    func endFire() {
        let held = fireHeld
        if rules.burstRemaining == 0 { haptics.stopAutomatic() }
        fireHeld = false
        guard held, rules.configuration.weapon == .lxc else { publish(); return }
        if rules.canFire { submitShot() }
        else { rules.cancelCharge(); state.message = "Carica LX-C interrotta."; publish() }
    }

    /// Also used by the accessibility action, which can charge LX-C without a hold gesture.
    func fire() {
        guard state.active, !state.paused, !rules.isFinished else { return }
        guard !blockedInput, rules.switchRemaining == 0 else { return }
        if rules.needsReload { feedback(.emptyClick); return }
        if rules.configuration.weapon == .lxc && !rules.canFire {
            guard rules.canBeginCharge else { return }
            accessibilityCharge = true
            rules.beginCharge()
            if rules.isCharging { feedback(.charging) }
            publish()
        } else {
            submitShot()
        }
    }

    func switchWeapon() {
        guard state.active, !state.paused else { return }
        cancelInput()
        rules.switchWeapon()
        publish()
    }

    func toggleBurst() {
        guard state.active, !state.paused else { return }
        rules.toggleBurst()
        publish()
    }

    func reloadWeapon() {
        guard state.active, !state.paused, !rules.isFinished else { return }
        fireHeld = false
        accessibilityCharge = false
        rules.cancelCharge()
        let previous = rules.reloadRemaining
        rules.reload()
        if rules.reloadRemaining > previous { haptics.stopAutomatic(); feedback(.reload) }
        publish()
    }

    func activateBonus() {
        guard state.active, !state.paused, !rules.isFinished, let bonus = rules.availableBonus else { return }
        if rules.activateBonus() { state.message = "Bonus attivato: \(bonus.label)."; feedback(.bonus) }
        publish()
    }

    private func submitShot() {
        guard !blockedInput, state.active, !state.paused, !rules.isFinished, let world, let view else { return }
        #if DEBUG && targetEnvironment(simulator)
        aimMovingTest()
        #endif
        (world as? ARWorldQueries)?.refresh(view.session.currentFrame)
        let transform = (world as? VirtualRoom)?.cameraMatrix ?? view.cameraTransform.matrix
        let origin: SIMD3<Float>
        let forward: SIMD3<Float>
        if world is VirtualRoom {
            let c = transform.columns.3, z = transform.columns.2
            origin = [c.x, c.y, c.z]
            forward = -SIMD3(z.x, z.y, z.z)
        } else {
            guard let ray = view.ray(through: CGPoint(x: view.bounds.midX, y: view.bounds.midY)) else { return }
            origin = ray.origin
            forward = simd_normalize(ray.direction)
        }
        let aimedForward = recoilRay(forward: forward, matrix: transform)
        guard rules.fire(aiming: aiming) else { return }
        let weapon = rules.configuration.weapon
        let offset = transform * SIMD4<Float>(0.12, -0.10, -0.35, 1)
        let fallback = SIMD3(offset.x, offset.y, offset.z)
        let muzzle = rig.muzzlePosition ?? fallback
        let start = simd_length(simd_cross(muzzle - origin, forward)) > 0.025 ? muzzle : fallback
        state.shotSequence += 1
        rig.fire(empty: rules.needsReload)
        feedback(.weapon(weapon), at: start)
        let resolver = ShotResolver(view: view, world: world, drones: Array(drones.values), tuning: settings)
        let rotation = simd_quatf(transform)
        let shot = resolver.resolve(origin: origin, forward: aimedForward, spec: rules.spec, aiming: aiming,
            right: rotation.act([1,0,0]), up: rotation.act([0,1,0]), spread: rules.shotSpread)
        updateReticleOffset(origin: origin, forward: aimedForward, view: view)
        aimedID = shot.rays.first?.contact.targetID
        state.onTarget = aimedID != nil
        let impacts = shot.impacts
        for ray in shot.rays {
            let end = ray.endpoint
            let hit = ray.contact.distance != nil
            metrics.record("registration.\(ray.contact.registration)")
            if rules.spec.tracerInterval > 0 && state.shotSequence.isMultiple(of: rules.spec.tracerInterval) {
                effects.beam(origin: start, direction: end - start, distance: simd_distance(start, end), weapon: weapon)
            }
            if hit { effects.impact(at: end, blocked: ray.contact.targetID == nil) }
            noteDebugShot(DebugShotData(start: start, end: end, result: ray.result, hasImpact: hit))
        }
        let before = rules.drones
        let oldWave = rules.wave
        guard let resolution = rules.resolveShot(shot.result, impacts: impacts) else { return }
        if rules.wave != oldWave {
            waveBannerEnd = simulationTime + Double(rules.intermission) + 1.8
            nextPickup = simulationTime
            removeProjectiles()
            director.reset()
        }
        let outcome = metrics.recordShot(resolution, number: rules.stats.shots, probe: shot.probe, before: before, after: rules.drones)
        state.shotCounts = metrics.counters
        state.lastBlockGap = metrics.blockedShots.last?.gapMeters
        state.shieldMarker = outcome == .shield
        state.blockedMarker = outcome == .blocked
        state.killMarker = resolution == .destroyed
        markerUntil = outcome == .miss || outcome == .hidden ? simulationTime : simulationTime + Double(settings.markerDuration)
        if resolution == .hit || resolution == .destroyed {
            audio.confirmHit()
            haptics.play(state.killMarker ? .destroyed : .hit)
            for id in Set(impacts.map(\.targetID)) {
                guard let drone = drones[id], let prior = before.first(where: { $0.id == id }) else { continue }
                let logical = rules.drone(id: id)
                let damage = DamageFeedback(before: prior, after: logical, tuning: settings)
                let ray = shot.rays.first { $0.contact.targetID == id }
                let point = ray?.endpoint ?? drone.position
                presentation.record(id: id, feedback: damage, time: simulationTime, point: drone.position)
                drone.flashHit(at: point, laser: weapon == .lx1 || weapon == .lxc, shield: damage.shieldDamage > 0,
                               brokeShield: damage.brokeShield, reduced: effects.reduced, hullDamaged: damage.hullDamage > 0)
                if damage.hullDamage > 0 { audio.play(.hit, at: point) }
                if damage.shieldDamage > 0 { audio.play(damage.brokeShield ? .shieldBreak : .shieldImpact, at: point) }
                if logical != nil {
                    drone.autonomy.updateHealth(damage.hull + damage.shield, wasHit: true)
                    if rules.speedMultiplier > 0 {
                        drone.steering.queueHit(direction: ray?.direction ?? forward, distance: rules.spec.push,
                                               duration: settings.tiltDuration)
                    }
                } else {
                    audio.removeDrone(id: id)
                    drones[id] = nil
                    state.indicators.removeAll { $0.id == id }
                    presentation.retire(drone, now: simulationTime)
                    nextSpawnTime = simulationTime + Double(settings.fallDuration)
                }
            }
        }
        if rules.reloadRemaining > 0 { feedback(.reload) }
        publish()
    }

    private func updateReticleOffset(origin: SIMD3<Float>, forward: SIMD3<Float>, view: ARView) {
        if rules.pattern.offset == .zero { state.reticleOffset = .zero }
        else if let pixel = view.project(origin + forward * 3) {
            state.reticleOffset = SIMD2(Float(pixel.x - view.bounds.midX), Float(pixel.y - view.bounds.midY))
        }
    }

    private func recoilRay(forward: SIMD3<Float>, matrix: simd_float4x4) -> SIMD3<Float> {
        let rotation = simd_quatf(matrix)
        return Ballistics.direction(forward, right: rotation.act([1,0,0]), up: rotation.act([0,1,0]),
                                    angles: rules.pattern.offset)
    }

    private func cancelInput() {
        haptics.stopAutomatic()
        fireHeld = false
        accessibilityCharge = false
        rules.cancelCharge()
    }

    private func frame(seconds: Double) {
        guard state.active, !state.paused, !rules.isFinished, let view, let world else { return }
        let started = ProcessInfo.processInfo.systemUptime
        let tracking: Bool
        if let room = world as? VirtualRoom {
            room.update(seconds: seconds)
            tracking = true
        } else if let frame = view.session.currentFrame, case .normal = frame.camera.trackingState { tracking = true }
        else { tracking = false }
        let steps = clock.advance(seconds: seconds, tracking: tracking)
        guard tracking else {
            previousFrame = nil
            if !blockedInput { cancelInput(); blockedInput = true }
            if clock.lostTime > 2 {
                metrics.record("pause.tracking")
                suspend(message: "Tracking perso")
            }
            previousPlayerPosition = nil
            previousCapsule = nil
            cameraVelocity = .zero
            return
        }
        if let prior = previousFrame {
            metrics.frames.record(frameCosts, interval: (started - prior.start) * 1000, count: prior.count,
                                  thermal: prior.thermal, wave: prior.wave, fps: prior.fps)
        }
        frameCosts = .init()
        let thermalName = String(describing: DevicePerformance.thermal)
        let budget = tuning
        defer {
            if !state.paused && !rules.isFinished {
                previousFrame = (started, drones.count, thermalName, rules.wave, budget.preferredFPS)
            }
        }
        let transform = (world as? VirtualRoom)?.cameraMatrix ?? view.cameraTransform.matrix
        let c = transform.columns.3
        let camera = SIMD3(c.x, c.y, c.z)
        if max(abs(c.x), abs(c.z)) > boundary + 0.5 {
            metrics.record("pause.boundary")
            suspend(message: "Fuori arena. Rientra al centro.")
            return
        }
        blockedInput = false
        if let ar = world as? ARWorldQueries {
            ar.refresh(view.session.currentFrame)
            ar.observations = worker?.gridSnapshot
        }
        guard steps > 0 else { return }
        let forward = -SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        let previous = previousPlayerPosition ?? camera
        let dt = Float(SimulationClock.step)
        let measuringBurst = drones.count == 4 && fireHeld && rules.spec.mode == .auto &&
            !rules.burstMode && rules.reloadRemaining == 0 && rules.switchRemaining == 0
        geometryRevision = worker?.geometryRevision ?? 0
        for index in 0..<steps {
            let from = previous + (camera - previous) * (Float(index) / Float(steps))
            let to = previous + (camera - previous) * (Float(index + 1) / Float(steps))
            stepIndex += 1
            simulationTime += SimulationClock.step
            presentation.advance(now: simulationTime, dt: dt, world: world, tuning: settings, effects: effects, audio: audio)
            let previousWeapon = rules.configuration.weapon
            let releasingSlide = rules.reloadRemaining > 0 && rules.needsReload && rules.spec.round == .hitscan
            rules.update(deltaTime: dt)
            if previousWeapon != rules.configuration.weapon {
                rig.connect(view, weapon: rules.configuration.weapon, room: world as? VirtualRoom)
            }
            if releasingSlide && rules.reloadRemaining == 0 && previousWeapon == rules.configuration.weapon { feedback(.slide) }
            if rules.isFinished { finishMatch(); return }
            if rules.canFire && (rules.burstRemaining > 0 || (rules.spec.mode == .auto && !rules.burstMode && fireHeld)) {
                submitShot()
                if !fireHeld && rules.burstRemaining == 0 { haptics.stopAutomatic() }
            }
            if accessibilityCharge && rules.canFire { accessibilityCharge = false; submitShot() }
            if index == 0 {
                let t = nowMS
                spawn(seconds: seconds, camera: camera, forward: forward, view: view, world: world)
                frameCosts.spawn += nowMS - t
            }
            cameraVelocity += ((to - from) / dt - cameraVelocity) * 0.16
            var inputs: [EnemyAttackInput] = []
            let due = index == 0 ? drones.values.min {
                ($0.nextSight, $0.id) < ($1.nextSight, $1.id)
            } : nil
            for drone in drones.values {
                let movementStart = nowMS
                simulate(drone, camera: camera, dt: dt, world: world, line: drone.hasSight)
                frameCosts.movement += nowMS - movementStart
                let perceptionStart = nowMS
                if drone === due, started + 0.0005 >= drone.nextSight {
                    drone.nextSight = started + 0.1
                    drone.updateCover(camera: camera, world: world)
                    drone.canAttack = drone.hasSight && world.confirmedSight(camera: camera, target: drone.position)
                }
                defer { frameCosts.perception += max(0, nowMS - perceptionStart) }
                if index == 0, drone.recovery.update(seconds: seconds, occluded: !drone.visible,
                    attacking: director.isAttacking(drone.id),
                    camouflaged: rules.configuration.mode != .training && rules.isCamouflaged(id: drone.id)) {
                    removeDrone(drone.id, requeue: true)
                    continue
                }
                if !rules.attacksDisabled, simulationTime >= drone.attackAllowedAt, let logical = rules.drone(id: drone.id) {
                    inputs.append(EnemyAttackInput(id: drone.id, kind: drone.kind, position: drone.position,
                        radius: drone.radius, damage: logical.attackDamage,
                        lineOfSight: drone.canAttack,
                        visible: drone.visible, blinked: drone.justBlinked))
                } else { drone.clearAttack() }
                drone.justBlinked = false
            }
            if index == 0, let partial = drones.values.filter({ $0.partialCover }).min(by: {
                ($0.nextMask, $0.id) < ($1.nextMask, $1.id)
            }), started >= partial.nextMask {
                let t = nowMS
                partial.nextMask = started + 0.2
                partial.updateMask(depth: (world as? ARWorldQueries)?.depth)
                frameCosts.mask += nowMS - t
            }
            updateAttacks(inputs: inputs, dt: dt, player: to, view: view)
            let capsule = to - forward * 0.10
            advanceProjectiles(delta: dt, previous: previousCapsule ?? capsule, camera: capsule, world: world)
            previousCapsule = capsule
            if rules.playerHealth < 30 && !rules.isFinished && simulationTime >= heartbeatAt {
                heartbeatAt = simulationTime + 0.84
                audio.play(.heartbeat)
            }
            if rules.isFinished { return }
        }
        metrics.population(active: drones.count, hidden: drones.values.filter { !$0.visible }.count,
                           limit: budget.maxActiveDrones, thermal: thermalName)
        previousPlayerPosition = camera
        let rendered = ProcessInfo.processInfo.systemUptime
        metrics.recordSimulation(milliseconds: (rendered - started) * 1000, fourDronesFiring: measuringBurst)
        rig.update(deltaTime: dt * Float(steps), aiming: aiming, reloadProgress: rules.reloadProgress,
                   reloading: rules.reloadRemaining > 0, switching: rules.switchProgress)
        updatePickup(view: view, camera: camera, forward: forward, world: world)
        audio.updateListener(transform)
        audio.setWave(rules.wave)
        let detail = tuning.preferredFPS == 60
        for drone in drones.values {
            audio.updateDrone(id: drone.id, kind: drone.kind, at: drone.position)
            drone.renderFrame(deltaTime: dt * Float(steps), camera: camera, elapsed: rules.stats.elapsed,
                now: simulationTime, detailed: detail && simd_distance(camera, drone.position) < 5.5, reduced: effects.reduced)
        }
        #if DEBUG && targetEnvironment(simulator)
        aimMovingTest()
        #endif
        let hudStart = nowMS
        if simulationTime - lastHUD >= 0.05 - 1e-8 {
            let reticleMatrix = (world as? VirtualRoom)?.cameraMatrix ?? transform
            let reticleAxis = reticleMatrix.columns.2
            let reticleRay = world is VirtualRoom ? nil : view.ray(through: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
            let reticleOrigin = reticleRay?.origin ?? camera
            let centerForward = simd_normalize(reticleRay?.direction ?? -SIMD3(reticleAxis.x, reticleAxis.y, reticleAxis.z))
            let reticleForward = recoilRay(forward: centerForward, matrix: reticleMatrix)
            updateReticleOffset(origin: reticleOrigin, forward: reticleForward, view: view)
            let weapon = rules.configuration.weapon
            let resolver = ShotResolver(view: view, world: world, drones: Array(drones.values), tuning: settings)
            let reticleAim = resolver.aimDirection(origin: reticleOrigin, forward: reticleForward, weapon: weapon, aiming: aiming)
            var reticleProbe = GameplayMetrics.ShotProbe()
            aimedID = resolver.contact(origin: reticleOrigin, direction: reticleAim,
                                      range: rules.spec.range, probe: &reticleProbe).targetID
            state.onTarget = aimedID != nil
            lastHUD = simulationTime
            let inverse = reticleMatrix.inverse
            state.indicators = drones.values.compactMap { drone in
                guard drone.visible else { return nil }
                let local = inverse * SIMD4<Float>(drone.position, 1)
                if local.z < 0, let point = view.project(drone.position),
                   view.bounds.insetBy(dx: 10, dy: 10).contains(point) { return nil }
                let angle = local.z > 0 ? atan2(local.x, -local.z) : atan2(local.x, local.y)
                return DroneIndicator(id: drone.id, kind: drone.kind, bearing: Double(angle),
                                      distance: simd_distance(camera, drone.position))
            }.sorted { $0.id < $1.id }
            if let worker { refreshGameDebug(now: simulationTime, worker: worker, epoch: epoch) }
            publish()
        }
        frameCosts.hud += nowMS - hudStart
        metrics.recordRendering(milliseconds: (ProcessInfo.processInfo.systemUptime - rendered) * 1000)
    }

    private func updatePickup(view: ARView, camera: SIMD3<Float>, forward: SIMD3<Float>, world: any WorldQueries) {
        guard rules.configuration.mode == .survival else { return }
        if let pickup {
            pickup.update(now: simulationTime, camera: camera)
            let close = simd_distance(camera, pickup.position) < 0.55
            let observed = navigationGrid?.isFreeSweep(from: pickup.position, to: pickup.position, radius: 0.14) == true
            guard close || !observed || simulationTime >= pickup.expires else { return }
            if close && observed && world.clear(camera, pickup.position) {
                rules.collect(pickup.kind)
                feedback(.bonus, at: pickup.position)
            }
            pickup.remove()
            self.pickup = nil
            nextPickup = simulationTime + 15
            return
        }
        guard simulationTime >= nextPickup, let grid = navigationGrid else { return }
        nextPickup = simulationTime + 1
        let horizontal = SIMD3<Float>(forward.x, 0, forward.z)
        guard simd_length(horizontal) > 0.15 else { return }
        let axis = simd_normalize(horizontal)
        let side = SIMD3<Float>(-axis.z, 0, axis.x)
        for offset: Float in [0, -0.35, 0.35] {
            let point = camera + axis * 1.2 + side * offset - SIMD3<Float>(0, 0.16, 0)
            guard max(abs(point.x), abs(point.z)) < boundary - 0.75,
                  grid.isFreeSweep(from: camera, to: point, radius: 0),
                  grid.isFreeSweep(from: point, to: point, radius: 0.18),
                  !world.blocked(from: camera, to: point, radius: 0.36),
                  !world.overlaps(point, radius: 0.55) else { continue }
            let kinds = MatchRules.Pickup.allCases
            pickup = SupplyDrop(view: view, point: point, kind: kinds[pickupIndex % kinds.count], now: simulationTime)
            pickupIndex += 1
            return
        }
    }

    private func spawn(seconds: Double, camera: SIMD3<Float>, forward: SIMD3<Float>, view: ARView, world: any WorldQueries) {
        let eligible = drones.count < min(settings.maxActiveDrones, tuning.maxActiveDrones)
        search.advance(seconds: seconds, kinds: eligible ? rules.entryKinds : [])
        state.entryBlocked = search.stage == .live
        guard search.kind != nil, simulationTime >= nextSpawnTime else { return }
        let room = world as? VirtualRoom
        let grid = navigationGrid
        let matrix = room?.cameraMatrix ?? view.cameraTransform.matrix
        let axes = simd_quatf(matrix)
        let distances = search.distances(tuning: settings)
        let fan = EntrySearch.fan
        let live = search.stage == .live
        let count = live ? fan.count : fan.count * distances.count
        for _ in 0..<EntrySearch.budget {
            guard let kind = search.kind else { return }
            let radius = kind.configuration.radius
            let final = live && search.cursor == count
            let index = final ? (search.best?.index ?? 0) : search.cursor
            if !final { search.next() }
            defer {
                if final || (search.cursor >= count && (!live || search.best == nil)) { search.nextKind() }
            }
            let offset = fan[index % fan.count]
            var direction = simd_normalize(forward + axes.act([offset.x, offset.y, 0]))
            var distance: Float
            if live {
                let mesh = world.raycast(origin: camera, direction: direction, length: 5)
                let measured = room == nil ? (world as? ARWorldQueries)?.depth?.range(direction) : (mesh ?? 8)
                guard let d = EntrySearch.liveDistance(depth: measured, mesh: mesh, radius: radius) else {
                    rejectEntry(measured == nil ? "depth" : "tooClose"); continue
                }
                distance = d
            } else {
                distance = distances[index / fan.count]
            }
            #if DEBUG && targetEnvironment(simulator)
            // The registration tests require a fixed range even if a slow
            // simulator frame advances the search to the next stage.
            if let room, movingShotTest || ProcessInfo.processInfo.arguments.contains("-StaticShotTest") {
                direction = [0,0,-1]
                distance = movingShotTest ? 3.5 : 3
                room.aimForTest(at: camera + direction * distance)
            }
            #endif
            let point = camera + direction * distance
            guard drones.values.allSatisfy({ simd_distance(point, $0.position) > radius + $0.radius + 0.2 }) else {
                rejectEntry("separation"); continue
            }
            if let reason = entryFailure(point, radius: radius, camera: camera, grid: grid,
                                         view: view, world: world, live: live) {
                rejectEntry(reason); continue
            }
            if live && !final {
                search.consider(index: index, distance: distance)
                continue
            }
            guard let logical = rules.spawnDrone(preferred: kind) else { rejectEntry("quota"); return }
            let drone = ActiveDrone(logical: logical, position: point, view: view, tuning: settings)
            drone.attackAllowedAt = simulationTime + DroneSteering.attackDelay(at: distance)
            arrival.show(in: view, at: point, phantom: kind == .phantom)
            audio.play(.bonus, at: point)
            drones[drone.id] = drone
            drone.orient(toward: camera, previous: point, deltaTime: 1)
            frameCosts.spawned = true
            metrics.recordEntry(stage: search.stage, kind: kind, distance: distance, wait: search.waiting, wave: rules.wave)
            search = EntrySearch()
            state.entryBlocked = false
            nextSpawnTime = simulationTime + 0.45
            return
        }
        if simulationTime >= nextRefinement {
            nextRefinement = simulationTime + 0.45
            worker?.requestEntrySample()
            metrics.record("spawn.waitingForVisibleSpace")
        }
    }

    private func rejectEntry(_ reason: String) {
        metrics.record("spawn.reject." + search.stage.rawValue + "." + reason)
    }

    private func entryFailure(_ point: SIMD3<Float>, radius: Float, camera: SIMD3<Float>,
                              grid: ScanOccupancyGrid?, view: ARView, world: any WorldQueries, live: Bool) -> String? {
        let distance = simd_distance(point, camera)
        guard distance >= 1, distance <= 4.001 else { return "distance" }
        guard max(abs(point.x), abs(point.z)) + radius < boundary else { return "boundary" }
        if !live {
            guard let grid, DroneEntry.observed(camera: camera, center: point, radius: radius, grid: grid) else { return "grid" }
        }
        guard view.bounds.width > 0, view.bounds.height > 0 else { return "viewport" }
        let room = world as? VirtualRoom
        let matrix = room?.cameraMatrix ?? view.cameraTransform.matrix
        let inverse = matrix.inverse
        let axes = simd_quatf(matrix)
        let size = SIMD2<Float>(Float(view.bounds.width), Float(view.bounds.height))
        var reason = "viewport"
        func accepts(_ sample: SIMD3<Float>) -> Bool {
            let local = inverse * SIMD4<Float>(sample, 1)
            guard local.z < 0 else { return false }
            let uv: SIMD2<Float>
            if let room {
                let focal = size.y * 0.5 / tan(room.verticalFOV * .pi / 360)
                uv = SIMD2<Float>(repeating: 0.5) + SIMD2(local.x, -local.y) * (focal / -local.z) / size
            } else {
                guard let pixel = view.project(sample) else { return false }
                uv = SIMD2(Float(pixel.x - view.bounds.minX), Float(pixel.y - view.bounds.minY)) / size
            }
            guard DroneEntry.insideFrame(uv, inset: settings[.spawnInset]) else { return false }
            if let ar = world as? ARWorldQueries {
                let ray = sample - camera
                guard DroneEntry.depthConfirms(distance: simd_length(ray), margin: radius,
                                               measured: ar.depth?.range(ray)) else { reason = "depth"; return false }
                if !live && grid?.hasNoKnownBarrier(from: camera, to: sample) != true { reason = "grid"; return false }
            }
            guard world.clear(camera, sample), world.clear(sample, camera) else { reason = "wall"; return false }
            return true
        }
        let fits = distance < 2 ? accepts(point) : DroneEntry.fits(center: point, radius: radius,
            right: axes.act([1,0,0]), up: axes.act([0,1,0]), accepts: accepts)
        guard fits else { return reason }
        if let floor = world.floorHeight(below: point), point.y - radius <= floor { return "floor" }
        if let floor = world.floorHeight(below: camera), point.y - radius <= floor { return "floor" }
        return world.overlaps(point, radius: radius) ? "mesh" : nil
    }

    private func simulate(_ drone: ActiveDrone, camera: SIMD3<Float>, dt: Float, world: any WorldQueries, line: Bool) {
        guard let logical = rules.drone(id: drone.id) else { return }
        let distance = simd_distance(camera, drone.position)
        let wasHit = drone.autonomy.hitPending
        _ = drone.autonomy.update(now: simulationTime, distance: distance, lineOfSight: line)
        drone.updateVisibility(camouflaged: rules.configuration.mode != .training && rules.isCamouflaged(id: drone.id))
        drone.appearance.setShield(active: logical.shield > 0)
        let occupied = Set(drones.values.filter { $0 !== drone }.compactMap { $0.steering.slot })
        if stepIndex % 15 == drone.id % 15 {
            drone.floor = world.floorHeight(below: drone.position)
            let delta = drone.position - camera
            if simd_length(delta) > 0.001 {
                let surface = world.cameraSurface(origin: camera, direction: simd_normalize(delta), length: 8)
                drone.steering.orbitLimit = surface.map { max(1, $0 - drone.radius - 0.15) }
            }
        }
        if let retreat = drone.steering.retreat(from: camera, dt: dt) {
            if !world.blocked(from: drone.position, to: retreat, radius: drone.radius),
               drones.values.allSatisfy({ $0 === drone || simd_distance($0.position, retreat) > $0.radius + drone.radius }) {
                drone.steering.commit(to: retreat, deltaTime: dt)
            }
            return
        }
        guard rules.speedMultiplier > 0 else { return }
        let intent = drone.steering.plan(deltaTime: dt, player: camera, floorHeight: drone.floor,
            occupiedSlots: occupied, aimedAt: drone.id == aimedID, wasHit: wasHit, difficulty: rules.configuration.difficulty, attacking: director.isAttacking(drone.id), lineOfSight: line)
        if intent.slotChanged || intent.recovering { drone.autonomy.route.removeAll() }
        if let pushed = drone.steering.hitStep(deltaTime: dt) {
            if drone.steering.keepsDistance(to: pushed, player: camera), !world.blocked(from: drone.position, to: pushed, radius: drone.radius),
               drones.values.allSatisfy({ $0 === drone || simd_distance($0.position, pushed) > $0.radius + drone.radius }) {
                drone.steering.commit(to: pushed, deltaTime: dt)
            }
            return
        }
        if drone.steering.isHolding {
            drone.steering.commit(to: drone.position, deltaTime: dt)
            drone.wasStopped = false
            return
        }
        if line, let blink = intent.blinkTarget, let view, let grid = navigationGrid,
           drone.steering.keepsDistance(to: blink, player: camera),
           entryFailure(blink, radius: drone.radius, camera: camera, grid: grid, view: view, world: world, live: false) == nil,
           drones.values.allSatisfy({ $0 === drone || simd_distance($0.position, blink) > $0.radius + drone.radius }) {
            arrival.blink(in: view, model: drone.model, from: drone.position, to: blink)
            drone.steering.teleport(to: blink)
            drone.autonomy.route.removeAll()
            drone.justBlinked = true
            return
        }
        while let first = drone.autonomy.route.first, simd_distance(first, drone.position) < 0.18 {
            drone.autonomy.route.removeFirst()
        }
        let goal = drone.autonomy.route.first ?? intent.goal
        let due = drone.nextAvoidance ?? (simulationTime + Double(drone.id % 4) / 32)
        drone.nextAvoidance = due
        if simulationTime >= due {
            drone.nextAvoidance = due + (floor((simulationTime - due) * 8) + 1) / 8
            drone.avoidance = avoidance(for: drone, goal: goal, world: world)
        }
        let current = drone.position
        let speed = settings.flightMultiplier(difficulty: rules.configuration.difficulty, wave: rules.wave) * rules.speedMultiplier
        let proposal = drone.steering.proposedPosition(towards: goal, deltaTime: dt, speedMultiplier: speed,
            accelerationMultiplier: settings.droneAccelerationMultiplier, avoidance: drone.avoidance,
            otherDrones: obstacles(excluding: drone.id), attacking: director.isAttacking(drone.id))
        var next = proposal
        if !drone.steering.keepsDistance(to: proposal, player: camera) || drone.corridor.blocked(
            from: current, to: proposal, radius: drone.radius, step: stepIndex, geometry: geometryRevision,
            cast: { world.blocked(from: $0, to: $1, radius: $2) }) {
            next = current
            let direction = simd_normalize(camera - current + SIMD3<Float>(0, 0.01, 0))
            let lateral = SIMD3<Float>(-direction.z, 0, direction.x)
            for escape in [lateral, -lateral, SIMD3<Float>(0, 1, 0), direction] {
                let step = current + escape * dt * 0.7
                guard drone.steering.keepsDistance(to: step, player: camera), !world.blocked(from: current, to: step, radius: drone.radius),
                      drones.values.allSatisfy({ $0 === drone || simd_distance($0.position, step) > $0.radius + drone.radius }) else { continue }
                next = step
                break
            }
        }
        if next == current && !drone.wasStopped { metrics.record("drone.stopped.geometry") }
        drone.wasStopped = next == current
        drone.steering.commit(to: next, deltaTime: dt)
        if simulationTime >= drone.autonomy.nextPlanTime && !drone.isPlanning && drone.autonomy.route.isEmpty {
            drone.autonomy.nextPlanTime = simulationTime + 0.5
            if world.blocked(from: current, to: intent.goal, radius: drone.radius) {
                let worker = self.worker
                let synthetic = (world as? VirtualRoom).map { (grid: $0.grid, meshes: $0.colliders) }
                let destination = intent.goal
                drone.isPlanning = true
                Task { [weak self, weak drone] in
                    guard let drone else { return }
                    let radius = drone.radius
                    let path: [SIMD3<Float>]?
                    if let synthetic {
                        path = await Task.detached(priority: .utility) {
                            ArenaNavigation.path(from: current, to: destination, radius: radius,
                                margin: 0.04, meshes: synthetic.meshes, grid: synthetic.grid)
                        }.value
                    } else {
                        path = await worker?.planPath(from: current, to: destination, radius: radius)
                    }
                    drone.isPlanning = false
                    guard let self, self.drones[drone.id] === drone, let goal = drone.steering.goal,
                          simd_distance(destination, goal) < 0.8, let path else { return }
                    drone.autonomy.route = path
                }
            }
        }
    }

    private func avoidance(for drone: ActiveDrone, goal: SIMD3<Float>, world: any WorldQueries) -> SIMD3<Float> {
        let delta = goal - drone.position
        guard simd_length(delta) > 0.01 else { return .zero }
        let forward = simd_normalize(delta)
        let side = SIMD3<Float>(-forward.z, 0, forward.x)
        let up = SIMD3<Float>(0, 1, 0)
        var force = SIMD3<Float>.zero
        let grid = navigationGrid
        for offset in [SIMD3<Float>.zero, side, -side, up, -up] {
            let axis = simd_normalize(forward + offset * 0.7)
            if let distance = world.raycast(origin: drone.position, direction: axis, length: 1.25) {
                force -= axis * (1.25 - distance) * 4
            }
            if grid?.state(at: drone.position + axis * (drone.radius + 0.22)) == .occupied { force -= axis * 0.7 }
        }
        return force
    }

    private func updateAttacks(inputs: [EnemyAttackInput], dt: Float, player: SIMD3<Float>, view: ARView) {
        let events = director.update(deltaTime: dt, playerPosition: player, playerVelocity: cameraVelocity,
            drones: inputs, difficulty: rules.configuration.difficulty, tuning: settings)
        var validated = [Int: Bool]()
        for event in events {
            switch event {
            case let .chargeStarted(id, duration):
                guard let drone = drones[id] else { continue }
                drone.beginAttack(at: simulationTime, duration: Double(duration))
                audio.play(.charging, at: drone.position)
            case let .chargeEnded(id):
                drones[id]?.clearAttack()
            case let .projectile(intent):
                nextProjectileID += 1
                guard let drone = drones[intent.droneID], let world else { continue }
                if validated[drone.id] == nil {
                    validated[drone.id] = world.confirmedSight(camera: player, target: drone.position)
                }
                guard validated[drone.id] == true,
                      let projectile = EnemyProjectile(id: nextProjectileID, origin: intent.origin,
                        direction: intent.direction, speed: intent.speed, maxDistance: intent.maxDistance,
                        damage: intent.damage, view: view, kind: drone.kind, radius: intent.radius) else { continue }
                projectiles[projectile.id] = projectile
                audio.play(.enemy, at: intent.origin)
            }
        }
    }

    private func advanceProjectiles(delta: Float, previous: SIMD3<Float>, camera: SIMD3<Float>, world: any WorldQueries) {
        var changed = false
        for projectile in Array(projectiles.values) {
            let start = projectile.position
            let result = projectile.step(deltaTime: delta, playerFrom: previous, playerTo: camera, world: world)
            if let pass = projectile.takeNearMiss() { audio.play(.whistle, at: pass) }
            switch result {
            case .flying:
                continue
            case .hit:
                let initial = rules.playerHealth
                if rules.applyProjectileDamage(projectile.damage) {
                    impactTime = simulationTime
                    impactStrength = min(0.9, 0.26 + Double(initial - rules.playerHealth) * 0.035)
                    if let view {
                        let local = ((world as? VirtualRoom)?.cameraMatrix ?? view.cameraTransform.matrix).inverse * SIMD4<Float>(projectile.origin, 1)
                        state.damageBearing = Double(atan2(local.x, -local.z))
                    }
                    audio.play(.shield, at: projectile.position)
                    haptics.play(.enemy)
                    state.message = "Colpito! Schiva i proiettili in arrivo."
                    noteDebugShot(DebugShotData(start: start, end: projectile.position, result: .hit, hasImpact: true))
                }
            case .blocked:
                effects.impact(at: projectile.position, blocked: true)
                noteDebugShot(DebugShotData(start: start, end: projectile.position, result: .blocked, hasImpact: true))
            case .expired:
                break
            }
            projectiles.removeValue(forKey: projectile.id)?.remove()
            changed = true
            if rules.isFinished { finishMatch(); return }
        }
        if changed { publish() }
    }

    private func removeProjectiles() {
        for projectile in projectiles.values { projectile.remove() }
        projectiles.removeAll(keepingCapacity: true)
    }

    private func obstacles(excluding id: Int?) -> [DroneObstacle] {
        drones.values.filter { $0.id != id }.map {
            DroneObstacle(center: $0.position, radius: $0.radius + safetyMargin)
        }
    }

    private func removeDrone(_ id: Int, requeue: Bool) {
        audio.removeDrone(id: id)
        state.indicators.removeAll { $0.id == id }
        drones.removeValue(forKey: id)?.remove()
        if requeue {
            if aimedID == id { aimedID = nil }
            metrics.record("drone.removed.requeue")
            rules.discardDrone(id: id)
        }
    }

    private func removeDrones(requeue: Bool) {
        for id in Array(drones.keys) { removeDrone(id, requeue: requeue) }
    }

    private func finishMatch() {
        epoch += 1
        cancelInput()
        subscription?.cancel()
        subscription = nil
        world = nil
        removeProjectiles()
        presentation.clear()
        removeDrones(requeue: false)
        effects.clear()
        debugRenderer?.clearGame()
        audio.stop()
        pickup?.remove()
        pickup = nil
        arrival.clear()
        rig.disconnect()
        state.finished = true
        state.paused = false
        state.message = rules.playerHealth <= 0 ? "Energia esaurita. Partita conclusa." : "Tempo terminato. Partita conclusa."
        recordResult()
        publish()
    }

    private func recordResult() {
        guard !historyRecorded else { return }
        historyRecorded = true
        if rules.stats.elapsed > 0 || rules.stats.shots > 0 { MatchHistory.shared.record(rules.result) }
    }

    private func feedback(_ cue: SoundCue, at point: SIMD3<Float>? = nil) {
        audio.play(cue, at: point)
        haptics.play(cue)
    }

    private var tuning: PerformanceTuning { DevicePerformance.tuning(for: preferences.graphicsProfile) }

    private func noteDebugShot(_ shot: DebugShotData) {
        debugShots.append(shot)
        if debugShots.count > 6 { debugShots.removeFirst(debugShots.count - 6) }
    }

    private func refreshGameDebug(now: Double, worker: ScanSessionDelegate, epoch currentEpoch: Int) {
        let options = preferences.debugOptions
        guard now - lastDebug >= tuning.debugInterval else { return }
        lastDebug = now
        let ordered = drones.values.sorted { $0.id < $1.id }
        lastDroneLabels = ordered.map { "\($0.kind.label) #\($0.id): \($0.label), \($0.autonomy.route.count) punti" }
        state.debugDrones = options.aiStates ? lastDroneLabels : []
        if options.showsGameGeometry {
            let data = ordered.map { DebugDroneData(position: $0.position, radius: $0.radius, path: $0.autonomy.route) }
            debugRenderer?.renderGame(drones: data, shots: debugShots, options: options)
        } else { debugRenderer?.clearGame() }
        guard options.obstacleDistance, !ordered.isEmpty else { state.debugClearances = []; return }
        guard !clearanceInFlight else { return }
        clearanceInFlight = true
        let positions = ordered.map { (id: $0.id, kind: $0.kind, point: $0.position) }
        Task { [weak self] in
            var labels: [String] = []
            for drone in positions {
                let clearance = await worker.debugClearance(at: drone.point)
                labels.append("\(drone.kind.label) #\(drone.id): raggio libero \(String(format: "%.2f", clearance)) m")
            }
            guard let self, self.epoch == currentEpoch else { return }
            self.clearanceInFlight = false
            guard self.state.active, !self.state.paused, !self.rules.isFinished else { return }
            self.lastClearances = labels
            self.state.debugClearances = self.preferences.debugOptions.obstacleDistance ? labels : []
            self.publish()
        }
    }

    func diagnosticReport() -> GameDiagnosticReport? {
        guard state.active else { return lastDiagnosticReport }
        return GameDiagnosticReport(configuration: rules.configuration, statistics: rules.stats,
            playerEnergy: rules.playerHealth, shield: rules.playerShield, weaponEnergy: rules.weaponEnergy,
            heat: rules.heat, wave: rules.wave, droneStates: lastDroneLabels, clearances: lastClearances,
            recentShotResults: debugShots.map { $0.result.rawValue }, metrics: metrics)
    }

    private func publish() {
        let stats = rules.stats
        state.damageIntensity = impactStrength * max(0, 1 - (simulationTime - impactTime) / 0.55)
        state.hitMarker = simulationTime < markerUntil
        if let view, let world {
            state.damageIndicators = presentation.indicators(now: simulationTime, view: view, world: world,
                drones: drones, rules: rules, aimed: aimedID, tuning: settings)
        } else { state.damageIndicators = [] }
        state.boundaryWarning = warned
        state.finished = rules.isFinished
        state.hasTarget = !drones.isEmpty
        state.activeDrones = drones.count
        #if DEBUG && targetEnvironment(simulator)
        state.staticTestReady = false
        if movingShotTest {
            state.staticTestReady = !drones.isEmpty && rules.canFire
        } else if let room = world as? VirtualRoom, let drone = drones.values.first,
           rules.configuration.mode == .training, rules.configuration.trainingTarget == .staticTarget,
           rules.canFire {
            let local = room.cameraMatrix.inverse * SIMD4<Float>(drone.position, 1)
            state.staticTestReady = abs(local.z + 3) < 0.001 && abs(local.x) < 0.001 && abs(local.y) < 0.001
        }
        #endif
        if !preferences.debugOptions.aiStates { state.debugDrones = [] }
        if !preferences.debugOptions.obstacleDistance { state.debugClearances = [] }
        state.score = stats.score
        state.shots = stats.shots
        state.hits = stats.hits
        state.kills = stats.kills
        state.combo = stats.combo
        state.bestStreak = stats.bestStreak
        state.elapsed = rules.playerHealth < 30 ? stats.elapsed : stats.elapsed.rounded(.down)
        state.accuracy = Double(stats.precision)
        state.playerEnergy = Int(rules.playerHealth.rounded())
        state.shield = rules.playerShield
        state.weaponEnergy = rules.weaponEnergy
        state.heat = rules.heat
        state.weaponName = rules.configuration.weapon.label
        state.modeName = rules.configuration.mode.label
        state.isSurvival = rules.configuration.mode == .survival
        state.reloadRemaining = rules.reloadRemaining
        state.ammo = rules.ammoRemaining
        state.magazineCapacity = rules.magazineCapacity
        state.reloadProgress = Double(rules.reloadProgress)
        state.needsReload = rules.needsReload
        state.incomingShots = projectiles.count
        state.attackWarning = !projectiles.isEmpty || drones.values.contains { $0.attackDeadline != nil }
        state.spareName = rules.spare?.label ?? ""
        state.switching = rules.switchRemaining > 0
        state.canToggleBurst = rules.spec.burst != nil
        state.semiAutomatic = rules.spec.mode == .semi
        state.weaponMode = switch rules.spec.mode {
        case .semi: "Tiro singolo"
        case .auto: rules.burstMode ? "Raffica ×3" : "Automatico"
        case .charge: "Carica"
        case .burst(let count): "Raffica ×\(count)"
        }
        state.overheated = rules.isOverheated
        state.wave = rules.wave
        state.intermission = rules.intermission.rounded(.up)
        state.showWave = state.isSurvival && rules.intermission == 0 && simulationTime < waveBannerEnd
        state.bossHealth = rules.drones.first(where: { $0.isBoss }).map { $0.health / max(1, $0.maxHealth) }
        state.remainingTime = rules.remainingTime.map { Double($0.rounded(.down)) }
        state.bonusName = rules.availableBonus?.label
        state.canUseBonus = state.active && !state.paused && !rules.isFinished && rules.availableBonus != nil
        state.charging = rules.isCharging
        state.chargeProgress = Double(rules.charge / 100)
        state.canFire = state.active && !state.paused && !rules.isFinished && (fireHeld || rules.canFire || rules.isCharging || rules.canBeginCharge)
        if let first = drones.values.min(by: { $0.id < $1.id }), let logical = rules.drone(id: first.id) {
            state.droneEnergy = Int((logical.health / max(1, logical.maxHealth) * 100).rounded())
            state.droneState = rules.configuration.mode == .training && rules.configuration.trainingTarget == .staticTarget ? "Bersaglio statico" : first.label
        } else {
            state.droneEnergy = 0
            state.droneState = "In attesa"
        }
        guard lastPublished != state else { return }
        lastPublished = state
        onChange(state)
    }
}
