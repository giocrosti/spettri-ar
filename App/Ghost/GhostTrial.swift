import ARKit
import AVFoundation
import Combine
import RealityKit
import SwiftUI
import VectorARCore
import simd

struct GhostTrialState: Equatable {
    enum Stage: Equatable { case unavailable, scanning, firstEdge, secondEdge, ready, playing, won, lost }
    var stage = Stage.scanning
    var message = "Inquadra lentamente il pavimento, le pareti e la porta."
    var canChoose = false
    var tracking = true
    var ammo = 17
    var magazine = 17
    var reload: Float = 0
    var health = 100
    var kills = 0
    var total = 1
    var aiming = false
    /// Misure di fluidita' dell'ultima partita.
    var report = ""
    var onTarget = false
    var hitSequence = 0
    var hitWasHead = false
    var slapSequence = 0
    /// Radianti, positivo a destra. Assente se il fantasma e' inquadrato.
    var bearing: Double?
}

/// Prova giocabile con un gruppo di fantasmi: scansione, scelta dell'ingresso,
/// avvicinamento, manata e due colpi di pistola per eliminarlo.
@MainActor
final class GhostTrial: ObservableObject {
    @Published private(set) var state = GhostTrialState()
    @Published var gateKind = GhostGate.Kind.door
    @Published var groupSize = 3
    @Published var level = GhostLevel.hard

    let virtual: Bool
    private let capabilities = ScanCapabilities()
    private let audio = GameAudio()
    private let haptics = GameHaptics()
    private let rig = WeaponRig()
    private weak var view: ARView?
    private var room: VirtualRoom?
    private var ar: ARWorldQueries?
    private var subscription: (any Cancellable)?
    private var clock = SimulationClock()
    private var running = false
    private var floor: Float?
    private var nextSurvey: TimeInterval = 0
    private var firstEdge: SIMD3<Float>?
    private var marker: AnchorEntity?
    private var gate: GhostGate?
    private var gateVisual: GhostGateVisual?
    private var pack: GhostPack?
    private var visuals: [GhostVisual] = []
    private var memory = FloorMemory()
    private var clothSteps = 0
    private var meter = FrameMeter()
    private var gun = Sidearm()
    private var health = SurvivorHealth()
    private var nextMoan: TimeInterval = 0
    private var now: TimeInterval = 0
    private var draft = GhostTrialState()

    init(virtual: Bool) {
        self.virtual = virtual
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SingleGhost") {
            groupSize = 1
            level = .normal
        }
        #endif
    }

    private var world: (any WorldQueries)? {
        if let room { return room }
        return ar
    }

    // MARK: - Ciclo di vita

    func connect(_ view: ARView) {
        self.view = view
        if virtual {
            room = VirtualRoom(view: view)
            floor = VirtualRoom.floorY
            draft.canChoose = true
            draft.message = "Stanza virtuale: un dito per mirare, due per spostarti."
        } else {
            guard capabilities.supported else {
                draft.stage = .unavailable
                draft.message = "Serve un iPhone Pro con LiDAR. Puoi comunque usare la stanza virtuale."
                publish()
                return
            }
            view.environment.sceneUnderstanding.options = [.occlusion, .collision, .physics, .receivesLighting]
            view.debugOptions.insert(.showSceneUnderstanding)
            ar = ARWorldQueries(view: view)
        }
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.frame(seconds: event.deltaTime) }
        }
        publish()
        resume()
    }

    func disconnect() {
        subscription?.cancel()
        subscription = nil
        clearMatch()
        gateVisual?.remove()
        gateVisual = nil
        marker?.removeFromParent()
        marker = nil
        room?.disconnect()
        room = nil
        ar = nil
        if !virtual { view?.session.pause() }
        audio.stop()
        haptics.stop()
        running = false
        view = nil
    }

    func pause() {
        guard running else { return }
        running = false
        audio.pause()
        if !virtual { view?.session.pause() }
    }

    func resume() {
        guard !running, let view, draft.stage != .unavailable else { return }
        if virtual { begin(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            view.session.run(capabilities.configuration(profile: GamePreferences.shared.graphicsProfile))
            begin()
        case .notDetermined:
            Task { [weak self] in
                _ = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined else { return }
                self.resume()
            }
        default:
            draft.message = "Consenti l’accesso alla fotocamera nelle Impostazioni di iOS."
            publish()
        }
    }

    private func begin() {
        running = true
        clock = SimulationClock()
        audio.start(music: false)
    }

    // MARK: - Scelta dell'ingresso

    func chooseGate() {
        guard draft.canChoose else { return }
        clearMatch()
        gateVisual?.remove()
        gateVisual = nil
        gate = nil
        firstEdge = nil
        view?.debugOptions.remove(.showSceneUnderstanding)
        draft.stage = .firstEdge
        draft.message = "Mira allo stipite sinistro, poi tocca Segna."
        publish()
    }

    func markEdge() {
        guard let floor, let ray = centerRay(),
              let distance = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: virtual ? 12 : 5) else {
            draft.message = "Nessuna superficie. Mira alla cornice o al muro accanto, non al vetro."
            publish()
            return
        }
        let point = ray.origin + ray.direction * distance
        if draft.stage == .firstEdge {
            firstEdge = point
            draft.stage = .secondEdge
            draft.message = "Ora mira allo stipite destro."
        } else if draft.stage == .secondEdge, let firstEdge {
            guard let gate = GhostGate(kind: gateKind, first: firstEdge, second: point, viewer: ray.origin, floor: floor) else {
                draft.message = "Ingresso non valido: serve una larghezza tra 35 cm e 3,5 m. Segna di nuovo lo stipite destro."
                publish()
                return
            }
            install(gate)
        }
        haptics.play(.slide)
        publish()
    }

    /// Un varco pronto in mezzo alla stanza virtuale, per provare senza scansione.
    func useSampleGate() {
        guard virtual, let floor,
              let gate = GhostGate(kind: gateKind, first: [-0.5, floor + 1.2, -2.6], second: [0.5, floor + 1.2, -2.6],
                                   viewer: [0, 0, 1.6], floor: floor) else { return }
        install(gate)
        publish()
    }

    private func install(_ gate: GhostGate) {
        self.gate = gate
        firstEdge = nil
        marker?.removeFromParent()
        marker = nil
        gateVisual?.remove()
        let visual = GhostGateVisual(gate: gate, virtual: virtual)
        if let view { visual.show(in: view) }
        gateVisual = visual
        draft.stage = .ready
        draft.message = "Ingresso pronto. Libera lo spazio attorno a te: puoi giocare anche da fermo."
    }

    // MARK: - Partita

    func startGhost() {
        guard let gate, let view, [.ready, .won, .lost].contains(draft.stage) else { return }
        clearMatch()
        let pack = GhostPack(gate: gate, count: groupSize, level: level)
        let resting = GhostVisual.restingCloth(pose: pack.members[0].pose, floor: gate.center.y)
        guard let created = try? pack.members.indices.map({ (index: Int) throws -> GhostVisual in
            var cloth = resting
            cloth.desynchronize(Float(index) * 2.3)
            return try GhostVisual(cloth: cloth, gate: gate)
        }) else {
            draft.message = "Impossibile creare il fantasma su questo dispositivo."
            publish()
            return
        }
        for (index, visual) in created.enumerated() {
            visual.root.isEnabled = index < pack.entered
            view.scene.addAnchor(visual.root)
        }
        #if targetEnvironment(simulator)
        SimulatorProjection.ghosts = created
        #endif
        self.pack = pack
        visuals = created
        gun = Sidearm()
        health = SurvivorHealth()
        memory = FloorMemory()
        clothSteps = 0
        meter = FrameMeter()
        draft.report = ""
        rig.connect(view, weapon: .p9, room: room)
        rig.setVisible(true)
        nextMoan = now + 0.4
        clock = SimulationClock()
        draft.stage = .playing
        draft.kills = 0
        draft.total = pack.members.count
        draft.message = "Qualcosa sta entrando…"
        publish()
    }

    private func clearMatch() {
        rig.disconnect()
        for visual in visuals { visual.remove() }
        visuals = []
        #if targetEnvironment(simulator)
        SimulatorProjection.ghosts = []
        #endif
        pack = nil
        draft.aiming = false
        draft.bearing = nil
        draft.onTarget = false
    }

    func setAiming(_ aiming: Bool) {
        guard draft.stage == .playing || !aiming, draft.aiming != aiming else { return }
        draft.aiming = aiming
        if aiming { haptics.play(.slide) }
        publish()
    }

    func reload() {
        guard draft.stage == .playing, gun.reload() else { return }
        audio.play(.reload)
        haptics.play(.reload)
    }

    func fire() {
        guard draft.stage == .playing, draft.tracking, pack != nil, var ray = centerRay() else { return }
        switch gun.fire() {
        case .busy: return
        case .empty:
            audio.play(.emptyClick)
            haptics.play(.emptyClick)
            reload()
            return
        case .fired: break
        }
        audio.play(.p9)
        haptics.play(.p9)
        rig.fire(empty: gun.ammo == 0)
        let angles = gun.deviation(aiming: draft.aiming) * (Float.pi / 180)
        ray.direction = deviate(ray.direction, by: angles)
        if let target = target(on: ray) {
            let point = ray.origin + ray.direction * target.distance
            let damage = gun.spec.damage * gun.spec.damageMultiplier(at: target.distance)
            let killed = pack?.hit(target.member, damage: damage, head: target.head) ?? false
            visuals[target.member].shot(at: point, direction: ray.direction)
            audio.confirmHit()
            draft.hitSequence += 1
            draft.hitWasHead = target.head
            if killed {
                visuals[target.member].die()
                audio.play(.ghostDeath, at: point)
                haptics.play(.destroyed)
                draft.kills += 1
                let left = draft.total - draft.kills
                draft.message = left == 0 ? "Eliminato" : left == 1 ? "Eliminato. Ne resta uno." : "Eliminato. Ne restano \(left)."
            }
        }
        if gun.ammo == 0 && GamePreferences.shared.automaticReload { reload() }
        publish()
    }

    private func target(on ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)) -> (member: Int, distance: Float, head: Bool)? {
        guard let hit = pack?.intersection(origin: ray.origin, direction: ray.direction,
                                                      range: gun.spec.range) else { return nil }
        let surface = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: hit.distance)
        // Piccola tolleranza: la mesh del LiDAR sborda di qualche centimetro.
        if let surface, surface < hit.distance - 0.12 { return nil }
        return hit
    }

    private func deviate(_ forward: SIMD3<Float>, by angles: SIMD2<Float>) -> SIMD3<Float> {
        let matrix = room?.cameraMatrix ?? view?.cameraTransform.matrix ?? matrix_identity_float4x4
        let x = matrix.columns.0, y = matrix.columns.1
        let side = SIMD3<Float>(x.x, x.y, x.z) * tan(angles.x)
        let rise = SIMD3<Float>(y.x, y.y, y.z) * tan(angles.y)
        return simd_normalize(forward + side + rise)
    }

    private func centerRay() -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        if let matrix = room?.cameraMatrix {
            let c = matrix.columns.3, z = matrix.columns.2
            return ([c.x, c.y, c.z], simd_normalize(-SIMD3<Float>(z.x, z.y, z.z)))
        }
        guard let view, let ray = view.ray(through: CGPoint(x: view.bounds.midX, y: view.bounds.midY)) else { return nil }
        return (ray.origin, simd_normalize(ray.direction))
    }

    // MARK: - Fotogramma

    private func frame(seconds: Double) {
        guard running, let view, seconds.isFinite, seconds > 0 else { return }
        now += seconds
        let tracking: Bool
        if let room {
            room.update(seconds: seconds)
            tracking = true
        } else if let frame = view.session.currentFrame, case .normal = frame.camera.trackingState {
            ar?.refresh(frame)
            tracking = true
            if now >= nextSurvey {
                nextSurvey = now + 0.5
                survey(frame)
            }
        } else {
            tracking = false
        }
        draft.tracking = tracking
        if draft.stage == .playing { meter.add(frame: seconds) }
        let steps = clock.advance(seconds: seconds, tracking: tracking)
        guard tracking else { publish(); return }

        let camera = room?.cameraMatrix ?? view.cameraTransform.matrix
        audio.updateListener(camera)
        if draft.stage == .firstEdge || draft.stage == .secondEdge { updateMarker(in: view) }
        if steps > 0 { advance(steps: steps, camera: camera) }
        publish()
    }

    private func advance(steps: Int, camera: simd_float4x4) {
        guard var pack, let world, let floor = gate?.center.y else { return }
        let started = ContinuousClock.now
        let dt = Float(SimulationClock.step)
        let player = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        for _ in 0..<steps {
            let events = pack.update(dt, player: player) { point in
                memory.blocked(point, now: now) { place in
                    // Due quote: sopra i tavolini bassi e all'altezza del petto.
                    world.overlaps([place.x, floor + 0.62, place.y], radius: 0.22) ||
                        world.overlaps([place.x, floor + 1.25, place.y], radius: 0.22)
                }
            }
            gun.update(dt)
            if draft.stage == .playing { health.update(dt) }
            for (member, event) in events { react(to: event, at: pack.members[member].pose.position + [0, 1.4, 0]) }
        }
        let moved = ContinuousClock.now

        // La stoffa avanza un passo ogni due: meta' dei fantasmi per fotogramma, a turno.
        // Chi e' ancora fuori o gia' svanito non costa niente.
        let before = clothSteps
        clothSteps += steps
        let moving = (0..<pack.entered).filter { pack.members[$0].phase != .gone }
        let due = moving.filter { (clothSteps + $0) / 2 > (before + $0) / 2 }
        var cloths = due.map { visuals[$0].cloth }
        GhostCloth.stepAll(&cloths, dt: GhostCloth.tick, poses: due.map { pack.members[$0].pose }, floor: floor)
        for (cloth, index) in zip(cloths, due) { visuals[index].replaceCloth(cloth) }
        let draped = ContinuousClock.now

        for index in 0..<pack.entered {
            let gone = pack.members[index].phase == .gone
            visuals[index].root.isEnabled = !gone
            if gone { continue }
            visuals[index].render(ghost: pack.members[index], blend: Float((clothSteps + index) % 2) * 0.5,
                                  elapsed: dt * Float(steps))
        }
        self.pack = pack
        meter.add(movement: started.duration(to: moved), cloth: moved.duration(to: draped),
                  drawing: draped.duration(to: .now))
        if pack.finished && draft.stage == .playing { finish(.won) }
        let present = pack.members.prefix(pack.entered).filter(\.alive)
        #if DEBUG && targetEnvironment(simulator)
        let nearest = present.min { simd_distance($0.pose.position, player) < simd_distance($1.pose.position, player) }
        if ProcessInfo.processInfo.arguments.contains("-GhostTest"), let nearest {
            room?.aimForTest(at: nearest.pose.world([0, 0.95, 0]))
        }
        #endif

        rig.update(deltaTime: dt * Float(steps), aiming: draft.aiming && !gun.reloading, reloadProgress: gun.reloadProgress, reloading: gun.reloading)
        if let voice = present.randomElement(), now >= nextMoan {
            nextMoan = now + Double.random(in: 4.5...7.5)
            audio.play(.ghostMoan, at: voice.pose.position + [0, 1.5, 0])
        }
        if draft.stage == .playing {
            // Freccia verso il piu' vicino fra quelli fuori dallo schermo: con piu'
            // fantasmi e' quello alle spalle a sorprendere.
            let toCamera = camera.inverse
            var hidden: (angle: Float, distance: Float)?
            for ghost in present {
                let local = toCamera * SIMD4<Float>(ghost.pose.world([0, 1.1, 0]), 1)
                let angle = atan2(local.x, -local.z)
                let distance = hypot(local.x, local.z)
                if abs(angle) > 0.5, distance < hidden?.distance ?? .infinity { hidden = (angle, distance) }
            }
            draft.bearing = hidden.map { Double($0.angle) }
            draft.onTarget = centerRay().flatMap { target(on: $0) } != nil
        } else {
            draft.bearing = nil
            draft.onTarget = false
        }
    }

    private func react(to event: GhostEvent, at point: SIMD3<Float>) {
        switch event {
        case .emerged:
            // Vale per il primo che entra: dopo coprirebbe il conto dei rimasti.
            if draft.kills == 0, let level = pack?.level {
                let shots = ["Un colpo", "Due colpi", "Tre colpi", "Quattro colpi"][min(4, max(1, level.shots)) - 1]
                draft.message = "\(shots) l’uno\(level.shots > 2 ? ", meno alla testa" : ""). Se alza le braccia, fai un passo indietro."
            }
        case .windup:
            audio.play(.ghostAttack, at: point)
        case .slap(let damage):
            guard draft.stage == .playing else { return }
            #if DEBUG && targetEnvironment(simulator)
            // La prova automatica misura i colpi: su un runner lento morirebbe prima di sparare.
            let harmless = ProcessInfo.processInfo.arguments.contains("-GhostTest")
            #else
            let harmless = false
            #endif
            if !harmless { health.take(damage) }
            audio.play(.ghostSlap, at: point)
            haptics.play(.enemy)
            draft.slapSequence += 1
            if health.dead {
                finish(.lost)
                draft.message = "Ti hanno preso"
                rig.setVisible(false)
            }
        case .missed:
            draft.message = "Schivata!"
        case .gone:
            break
        }
    }

    private func finish(_ stage: GhostTrialState.Stage) {
        draft.stage = stage
        draft.aiming = false
        draft.report = meter.summary(ghosts: draft.total)
    }

    /// Pavimento e quantita' di stanza ricostruita, due volte al secondo.
    private func survey(_ frame: ARFrame) {
        var meshes = 0
        var measured: Float?
        for anchor in frame.anchors {
            if anchor is ARMeshAnchor {
                meshes += 1
            } else if let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal, plane.classification == .floor {
                measured = min(measured ?? .infinity, plane.transform.columns.3.y)
            }
        }
        let c = frame.camera.transform.columns.3
        let below = world?.floorHeight(below: [c.x, c.y, c.z])
        // Senza un piano classificato vale la superficie piu' bassa vista finora,
        // o un tavolo sotto il telefono diventerebbe il pavimento.
        if let measured { floor = measured }
        else if let below { floor = min(floor ?? .infinity, below) }
        guard draft.stage == .scanning else { return }
        draft.canChoose = meshes >= 3 && floor.map { c.y - $0 > 0.7 } == true
        draft.message = draft.canChoose ? "Stanza rilevata. Continua a inquadrare o scegli l’ingresso."
            : "Inquadra lentamente il pavimento, le pareti e la porta."
    }

    private func updateMarker(in view: ARView) {
        if marker == nil {
            let created = AnchorEntity(world: SIMD3<Float>.zero)
            created.addChild(ModelEntity(mesh: .generateSphere(radius: 0.022),
                                         materials: [UnlitMaterial(color: UIColor(red: 0.55, green: 0.83, blue: 1, alpha: 1))]))
            view.scene.addAnchor(created)
            marker = created
        }
        if let ray = centerRay(),
           let distance = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: virtual ? 12 : 5) {
            marker?.position = ray.origin + ray.direction * distance
            marker?.isEnabled = true
        } else {
            marker?.isEnabled = false
        }
    }

    private func publish() {
        draft.ammo = gun.ammo
        draft.magazine = gun.spec.magazineCapacity
        draft.reload = (gun.reloadProgress * 20).rounded() / 20
        draft.health = Int(health.value.rounded(.up))
        // Un grado alla volta: SwiftUI non deve ridisegnare a ogni fotogramma.
        if let bearing = draft.bearing { draft.bearing = (bearing * 57).rounded() / 57 }
        if draft != state { state = draft }
    }
}

/// Quanto e' fluida una partita e dove va il tempo: gli scatti si vedono solo sul
/// telefono, e senza numeri si tirerebbe a indovinare.
private struct FrameMeter {
    private var frames = 0
    private var slow = 0
    private var total = 0.0
    private var updates = 0
    private var movement = 0.0
    private var cloth = 0.0
    private var drawing = 0.0

    mutating func add(frame seconds: Double) {
        frames += 1
        total += seconds
        if seconds > 1.0 / 40 { slow += 1 }
    }

    mutating func add(movement: Duration, cloth: Duration, drawing: Duration) {
        updates += 1
        self.movement += movement / .milliseconds(1)
        self.cloth += cloth / .milliseconds(1)
        self.drawing += drawing / .milliseconds(1)
    }

    func summary(ghosts: Int) -> String {
        guard frames > 0, total > 0, updates > 0 else { return "" }
        func average(_ value: Double) -> String { String(format: "%.1f", value / Double(updates)) }
        let rate = Int((Double(frames) / total).rounded())
        return "Fantasmi \(ghosts) · \(rate) fps · scatti \(slow * 100 / frames)% · "
            + "ms: movimento \(average(movement)), stoffa \(average(cloth)), disegno \(average(drawing))"
    }
}
