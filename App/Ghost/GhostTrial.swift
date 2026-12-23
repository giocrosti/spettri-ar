import ARKit
import AVFoundation
import Combine
import RealityKit
import SwiftUI
import VectorARCore
import simd

struct GhostTrialState: Equatable {
    /// Una finestra aperta ferma il gioco.
    enum Panel: Equatable { case paused, backpack, shop }
    enum Stage: Equatable { case unavailable, scanning, firstEdge, secondEdge, crate, ready, playing, lost }
    var stage = Stage.scanning
    var message = "Inquadra lentamente il pavimento, le pareti e la porta."
    var canChoose = false
    var tracking = true
    var gates = 0
    var crates = 0
    var weapon = WeaponKind.p9
    var owned: [WeaponKind] = [.p9]
    /// Armi col caricatore e la scorta pieni: non c'e' niente da vendere.
    var stocked: Set<WeaponKind> = []
    var upgrades: [WeaponKind: Set<WeaponUpgrade>] = [:]
    var supplies: [WeaponKind: String] = [:]
    var ammo = 17
    var magazine = 17
    var reserve: Int?
    var reload: Float = 0
    var charge: Float = 0
    var health = 100
    var kills = 0
    var money = 0
    var wave = 0
    var remaining = 0
    /// Secondi alla prossima ondata; assente mentre si combatte.
    var countdown: Int?
    var nearCrate = false
    var panel: Panel?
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

/// La partita sul telefono: scansione, ingressi e casse, poi ondate finche' si resiste.
/// Le regole stanno in GhostMatch; qui si collegano a stanza, immagini e suoni.
@MainActor
final class GhostTrial: ObservableObject {
    @Published private(set) var state = GhostTrialState()
    @Published var gateKind = GhostGate.Kind.door
    @Published var level = GhostLevel.hard

    static let maxGates = 4
    static let maxCrates = 3

    let virtual: Bool
    private let capabilities = ScanCapabilities()
    private let audio = GameAudio()
    private let haptics = GameHaptics()
    private let rig = WeaponRig()
    private let effects = GameEffects()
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
    private var gates: [GhostGate] = []
    private var gateVisuals: [GhostGateVisual] = []
    private var crates: [GhostCrate] = []
    private var crateVisuals: [CrateVisual] = []
    private var match: GhostMatch?
    private var visuals: [GhostVisual] = []
    /// Quale fantasma sta mostrando ogni lenzuolo.
    private var shown: [Int] = []
    /// Un lenzuolo a riposo per ingresso, da copiare a ogni entrata.
    private var resting: [GhostCloth] = []
    private var screamVisual: ScreamVisual?
    private var trigger = false
    /// Un tocco piu' breve di un fotogramma deve sparare lo stesso.
    private var tapped = false
    private var chargeAnnounced = false
    #if DEBUG
    private var testTarget: (slot: Int, serial: Int)?
    #endif
    private var memory = FloorMemory()
    /// Le pareti riconosciute da ARKit, viste dall'alto.
    private var walls: [(a: SIMD2<Float>, b: SIMD2<Float>)] = []
    private var clothSteps = 0
    private var meter = FrameMeter()
    private var sharpness = Sharpness(scale: 3)
    private var nextMoan: TimeInterval = 0
    private var now: TimeInterval = 0
    private var draft = GhostTrialState()

    init(virtual: Bool) {
        self.virtual = virtual
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SingleGhost") {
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
            view.environment.sceneUnderstanding.options = [.occlusion, .collision]
            view.debugOptions.insert(.showSceneUnderstanding)
            ar = ARWorldQueries(view: view)
        }
        sharpness = Sharpness(scale: view.contentScaleFactor)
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
        clearLayout()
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
        // Rientrando nell'app non ci si deve ritrovare i fantasmi addosso.
        if draft.stage == .playing && draft.panel == nil { show(.paused) }
        audio.pause()
        if !virtual { view?.session.pause() }
    }

    func resume() {
        guard !running, let view, draft.stage != .unavailable else { return }
        if virtual { begin(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            let configuration = capabilities.configuration(profile: GamePreferences.shared.graphicsProfile)
            // Riflessi ad alta gamma e profondita' filtrata non servono alla stoffa, e pesano sulla scheda grafica.
            configuration.wantsHDREnvironmentTextures = false
            if configuration.frameSemantics.contains(.sceneDepth) { configuration.frameSemantics.remove(.smoothedSceneDepth) }
            view.session.run(configuration)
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

    func addGate() {
        guard draft.canChoose, gates.count < Self.maxGates else { return }
        clearMatch()
        firstEdge = nil
        view?.debugOptions.remove(.showSceneUnderstanding)
        draft.stage = .firstEdge
        draft.message = "Mira allo stipite sinistro, poi tocca Segna."
        publish()
    }

    func addCrate() {
        guard !gates.isEmpty, crates.count < Self.maxCrates else { return }
        clearMatch()
        draft.stage = .crate
        draft.message = "Mira al pavimento dove vuoi la cassa: raggiungibile, ma non davanti a un ingresso."
        publish()
    }

    /// Torna indietro senza aggiungere niente.
    func cancelPlacement() {
        firstEdge = nil
        marker?.removeFromParent()
        marker = nil
        if gates.isEmpty {
            draft.stage = .scanning
            draft.message = "Scegli da dove entreranno."
        } else {
            settle()
        }
        publish()
    }

    func resetLayout() {
        clearMatch()
        clearLayout()
        draft.stage = .scanning
        draft.message = "Scegli da dove entreranno."
        publish()
    }

    private func clearLayout() {
        for visual in gateVisuals { visual.remove() }
        for visual in crateVisuals { visual.remove() }
        gateVisuals = []
        crateVisuals = []
        gates = []
        crates = []
        draft.gates = 0
        draft.crates = 0
    }

    private func settle() {
        draft.stage = .ready
        draft.message = crates.isEmpty ? "Aggiungi una cassa per comprare armi, o altri ingressi."
            : "Tutto pronto. Libera lo spazio attorno a te e non correre."
    }

    func placeCrate() {
        guard draft.stage == .crate, let spot = crateSpot(), let ray = centerRay() else {
            draft.message = "Mira a un punto libero del pavimento, entro 4 metri."
            publish()
            return
        }
        install(GhostCrate(position: spot, yaw: atan2(ray.origin.x - spot.x, ray.origin.z - spot.z)))
        marker?.removeFromParent()
        marker = nil
        haptics.play(.slide)
        settle()
        publish()
    }

    /// Il punto di pavimento inquadrato, se niente gli sta davanti.
    private func crateSpot() -> SIMD3<Float>? {
        guard let floor = gates.first?.center.y, let ray = centerRay(), ray.direction.y < -0.05 else { return nil }
        let distance = (floor - ray.origin.y) / ray.direction.y
        guard distance > 0.4, distance < 4.5 else { return nil }
        if let surface = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: distance),
           surface < distance - 0.25 { return nil }
        let spot = ray.origin + ray.direction * distance
        guard gates.allSatisfy({ simd_distance($0.center, spot) > 0.7 }),
              crates.allSatisfy({ simd_distance($0.position, spot) > 0.7 }) else { return nil }
        return spot
    }

    private func install(_ crate: GhostCrate) {
        let visual = CrateVisual(crate: crate)
        if let view { visual.show(in: view) }
        crates.append(crate)
        crateVisuals.append(visual)
        draft.crates = crates.count
    }

    func markEdge() {
        // Tutti gli ingressi sullo stesso pavimento, anche se la stima si affina nel frattempo.
        guard let floor = gates.first?.center.y ?? floor, let ray = centerRay(),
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
            settle()
        }
        haptics.play(.slide)
        publish()
    }

    /// Porta, finestra e cassa pronte nella stanza virtuale, per provare senza scansione.
    func useSampleLayout() {
        guard virtual, let floor, gates.isEmpty else { return }
        var doors: [(kind: GhostGate.Kind, first: SIMD3<Float>, second: SIMD3<Float>)] = [
            (.door, [-0.5, floor + 1.2, -2.6], [0.5, floor + 1.2, -2.6]),
            (.window, [-2.9, floor + 1.5, 0.5], [-2.9, floor + 1.5, -0.5])
        ]
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SingleGhost") { doors.removeLast() }
        #endif
        for door in doors {
            if let gate = GhostGate(kind: door.kind, first: door.first, second: door.second, viewer: [0, 0, 1.6], floor: floor) {
                install(gate)
            }
        }
        install(GhostCrate(position: [1.15, floor, 0.9], yaw: -0.9))
        settle()
        publish()
    }

    private func install(_ gate: GhostGate) {
        firstEdge = nil
        marker?.removeFromParent()
        marker = nil
        let visual = GhostGateVisual(gate: gate, virtual: virtual)
        if let view { visual.show(in: view) }
        gates.append(gate)
        gateVisuals.append(visual)
        draft.gates = gates.count
    }

    // MARK: - Partita

    func start() {
        guard !gates.isEmpty, let view, [.ready, .lost].contains(draft.stage) else { return }
        clearMatch()
        var match = GhostMatch(level: level, gates: gates)
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-LateWave") { match = GhostMatch(level: level, gates: gates, money: 5_000, skipping: 4) }
        // La prova automatica misura i colpi: su un runner lento morirebbe prima di sparare.
        match.harmless = arguments.contains("-GhostTest")
        testTarget = nil
        #endif
        resting = gates.map { GhostVisual.restingCloth(pose: Ghost(gate: $0).pose, floor: $0.center.y) }
        guard let created = try? (0..<GhostHorde.capacity).map({ (_: Int) throws -> GhostVisual in
            try GhostVisual(cloth: resting[0], gate: gates[0])
        }) else {
            draft.message = "Impossibile creare i fantasmi su questo dispositivo."
            publish()
            return
        }
        for visual in created {
            visual.root.isEnabled = false
            view.scene.addAnchor(visual.root)
        }
        #if targetEnvironment(simulator)
        SimulatorProjection.ghosts = created
        #endif
        visuals = created
        shown = [Int](repeating: 0, count: created.count)
        screamVisual = ScreamVisual(view: view)
        self.match = match
        memory = FloorMemory()
        memory.explore(from: gates.map { gate in
            let inside = gate.center + gate.normal * Ghost.emergeDepth
            return [inside.x, inside.z]
        })
        clothSteps = 0
        meter = FrameMeter()
        draft.report = ""
        rig.setVisible(true)
        rig.connect(view, weapon: .p9, room: room)
        haptics.prepare(match.arsenal.current.kind)
        nextMoan = now + 0.4
        clock = SimulationClock()
        draft.stage = .playing
        draft.message = "Stanno arrivando…"
        publish()
    }

    private func clearMatch() {
        rig.disconnect()
        effects.disconnect()
        for visual in visuals { visual.remove() }
        visuals = []
        shown = []
        screamVisual?.remove()
        screamVisual = nil
        #if targetEnvironment(simulator)
        SimulatorProjection.ghosts = []
        #endif
        match = nil
        trigger = false
        tapped = false
        draft.aiming = false
        draft.bearing = nil
        draft.onTarget = false
        draft.panel = nil
        draft.nearCrate = false
    }

    func setAiming(_ aiming: Bool) {
        guard draft.stage == .playing || !aiming, draft.aiming != aiming else { return }
        draft.aiming = aiming
        if aiming { haptics.play(.slide) }
        publish()
    }

    func reload() {
        guard draft.stage == .playing, match?.arsenal.reload() == true else { return }
        audio.play(.reload)
        haptics.play(.reload)
    }

    func setTrigger(_ held: Bool) {
        guard draft.stage == .playing || !held else { return }
        if held && !trigger { tapped = true }
        // La vibrazione dell'ultimo colpo finisce da sola: troncarla la rendeva debole.
        trigger = held
    }

    func switchWeapon() {
        guard draft.stage == .playing, draft.owned.count > 1 else { return }
        match?.arsenal.next()
        showWeapon()
        publish()
    }

    func skipPause() { match?.skipPause() }

    // MARK: - Negozio

    /// Con la cassa aperta il gioco si ferma: comprare guardando un elenco mentre
    /// qualcosa arriva alle spalle non e' una scelta, e' una trappola.
    func openShop() {
        guard draft.nearCrate else { return }
        show(.shop)
        audio.play(.slide)
    }

    func show(_ panel: GhostTrialState.Panel) {
        guard draft.stage == .playing else { return }
        setTrigger(false)
        draft.aiming = false
        draft.panel = panel
        publish()
    }

    func closePanel() {
        draft.panel = nil
        clock = SimulationClock()
        publish()
    }

    func equip(_ kind: WeaponKind) {
        guard draft.panel != nil, match?.arsenal.equip(kind) == true else { return }
        showWeapon()
        publish()
    }

    func upgrade(_ kind: WeaponKind, with upgrade: WeaponUpgrade) {
        guard draft.panel == .shop, let outcome = match?.upgrade(kind, with: upgrade) else { return }
        if outcome == .bought {
            draft.message = "\(upgrade.title(kind)) montato"
            if match?.arsenal.current.kind == kind { showWeapon() } else { audio.play(.slide) }
        } else {
            haptics.play(.emptyClick)
        }
        publish()
    }

    func buy(_ kind: WeaponKind) {
        guard draft.panel == .shop, let outcome = match?.buy(kind) else { return }
        switch outcome {
        case .bought:
            draft.message = "\(kind.label) comprata"
            showWeapon()
        case .refilled:
            draft.message = "Munizioni al completo"
            audio.play(.reload)
        case .tooExpensive, .full:
            haptics.play(.emptyClick)
        }
        publish()
    }

    private func showWeapon() {
        guard let view, let gun = match?.arsenal.current else { return }
        let spec = gun.spec
        // Gli effetti dei laser si preparano qui, a gioco fermo, e non al primo sparo.
        if spec.round == .beam { effects.connect(view) }
        rig.connect(view, weapon: spec.id, upgrades: gun.upgrades, room: room)
        audio.play(.slide)
        haptics.play(.slide)
        haptics.prepare(spec.id)
    }

    // MARK: - Sparo

    private func shoot(_ match: inout GhostMatch) {
        guard var ray = centerRay() else { return }
        let started = ContinuousClock.now
        let kind = match.arsenal.current.kind
        let spec = match.arsenal.current.spec
        audio.play(.weapon(kind))
        haptics.play(.weapon(kind))
        rig.fire(empty: match.arsenal.current.ammo == 0)
        ray.direction = deviate(ray.direction, by: match.arsenal.deviation(aiming: draft.aiming) * (Float.pi / 180))
        let cover = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: spec.range)
        let hits = match.shoot(origin: ray.origin, direction: ray.direction, cover: cover)
        for hit in hits {
            let point = ray.origin + ray.direction * hit.distance
            visuals[hit.slot].shot(at: point, direction: ray.direction)
            if hit.killed {
                visuals[hit.slot].die()
                audio.play(.ghostDeath, at: point)
                haptics.play(.destroyed)
            }
        }
        if let first = hits.first {
            audio.confirmHit()
            draft.hitSequence += 1
            draft.hitWasHead = first.head
        }
        if spec.round == .beam, let muzzle = rig.muzzlePosition {
            let end = ray.origin + ray.direction * (hits.last?.distance ?? cover ?? 8)
            effects.beam(origin: muzzle, direction: end - muzzle, distance: simd_distance(muzzle, end), weapon: kind)
        }
        meter.add(shot: started.duration(to: .now))
    }

    private func onTarget(_ match: GhostMatch) -> Bool {
        guard let ray = centerRay(),
              let hit = match.horde.intersections(origin: ray.origin, direction: ray.direction,
                                                  range: match.arsenal.current.spec.range).first else { return false }
        let surface = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: hit.distance)
        return surface.map { $0 >= hit.distance - 0.12 } ?? true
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
        let started = ContinuousClock.now
        defer { if draft.stage == .playing { meter.add(whole: started.duration(to: .now)) } }
        now += seconds
        let tracking: Bool
        if let room {
            // A gioco fermo la visuale resta dov'era: chi appoggia il telefono non deve ritrovarsi girato.
            if draft.panel == nil { room.update(seconds: seconds) }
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
        if draft.stage == .playing && draft.panel == nil {
            meter.add(frame: seconds)
            if !virtual, sharpness.add(frame: seconds) { view.contentScaleFactor = sharpness.scale }
        }
        let steps = draft.panel != nil ? 0 : clock.advance(seconds: seconds, tracking: tracking)
        guard tracking else { publish(); return }

        let camera = room?.cameraMatrix ?? view.cameraTransform.matrix
        audio.updateListener(camera)
        if [.firstEdge, .secondEdge, .crate].contains(draft.stage) { updateMarker(in: view) }
        if steps > 0 { advance(steps: steps, camera: camera) }
        publish()
    }

    private func advance(steps: Int, camera: simd_float4x4) {
        let dt = Float(SimulationClock.step)
        let elapsed = dt * Float(steps)
        let player = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        var near = false
        for (crate, visual) in zip(crates, crateVisuals) {
            let close = draft.stage == .playing && crate.distance(to: player) < GhostCrate.reach
            visual.update(elapsed, near: close, player: player)
            near = near || close
        }
        draft.nearCrate = near

        guard var match, let world, let floor = gates.first?.center.y else { return }
        let started = ContinuousClock.now
        let ground: (SIMD2<Float>) -> FloorKind = { [self] in survey($0, floor: floor, world: world) }
        memory.refresh(limit: match.phase == .pause ? 40 : 16, now: now, query: ground)
        for _ in 0..<steps {
            let events = match.update(dt, player: player, sight: { world.clear($0, player) },
                                      reach: { world.raycast(origin: $0, direction: $1, length: $2) ?? $2 },
                                      wall: { memory.kind($0, now: now, query: ground) == .wall },
                                      blocked: { point in
                if crates.contains(where: { hypot($0.position.x - point.x, $0.position.z - point.y) < 0.45 }) { return true }
                return memory.kind(point, now: now, query: ground) != .free
            })
            for event in events { react(to: event, in: match) }
            guard draft.stage == .playing else { continue }
            let outcome = match.arsenal.update(dt, held: trigger || tapped)
            tapped = false
            switch outcome {
            case .fired: shoot(&match)
            case .empty:
                audio.play(.emptyClick)
                haptics.play(.emptyClick)
            case nil: break
            }
            let gun = match.arsenal.current
            if gun.ammo == 0, outcome != nil, outcome == .empty || GamePreferences.shared.automaticReload,
               match.arsenal.reload() {
                audio.play(.reload)
                haptics.play(.reload)
            }
            if gun.charge > 0 && !chargeAnnounced { audio.play(.charging) }
            chargeAnnounced = gun.charge > 0
        }
        let moved = ContinuousClock.now

        // Chi e' appena entrato prende in prestito un lenzuolo gia' pronto.
        let horde = match.horde
        for slot in visuals.indices {
            guard let ghost = horde.slots[slot] else { visuals[slot].root.isEnabled = false; continue }
            guard shown[slot] != horde.serials[slot] else { continue }
            shown[slot] = horde.serials[slot]
            let origin = gates.firstIndex { $0.center == ghost.gate.center } ?? 0
            var cloth = resting[origin]
            cloth.desynchronize(Float(horde.serials[slot] * 3 + slot) * 2.3)
            visuals[slot].recast(cloth: cloth, gate: ghost.gate, kind: ghost.kind)
            visuals[slot].root.isEnabled = true
        }
        // La stoffa avanza un passo ogni due: meta' dei fantasmi per fotogramma, a turno.
        // Chi e' ancora fuori o gia' svanito non costa niente.
        let before = clothSteps
        clothSteps += steps
        let moving = visuals.indices.filter { slot in horde.slots[slot].map { $0.phase != .gone } ?? false }
        let due = moving.filter { (clothSteps + $0) / 2 > (before + $0) / 2 }
        var cloths = due.map { visuals[$0].cloth }
        GhostCloth.stepAll(&cloths, dt: GhostCloth.tick, poses: due.compactMap { horde.slots[$0]?.pose }, floor: floor)
        for (cloth, index) in zip(cloths, due) { visuals[index].replaceCloth(cloth) }
        let draped = ContinuousClock.now

        for slot in moving {
            guard let ghost = horde.slots[slot] else { continue }
            visuals[slot].render(ghost: ghost, blend: Float((clothSteps + slot) % 2) * 0.5, elapsed: elapsed)
        }
        screamVisual?.show(match.screams)
        self.match = match
        if draft.stage == .playing {
            meter.add(movement: started.duration(to: moved), cloth: moved.duration(to: draped),
                      drawing: draped.duration(to: .now))
        }
        let present = horde.slots.compactMap { $0 }.filter(\.alive)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-GhostTest") { aimForTest(horde, player: player) }
        #endif

        let gun = match.arsenal.current
        rig.update(deltaTime: elapsed, aiming: draft.aiming && !gun.reloading, reloadProgress: gun.reloadProgress,
                   reloading: gun.reloading, switching: match.arsenal.switching)
        if let voice = present.randomElement(), now >= nextMoan {
            nextMoan = now + Double.random(in: 4.5...7.5)
            audio.play(.ghostMoan, at: voice.pose.position + [0, 1.5, 0])
        }
        guard draft.stage == .playing else {
            draft.bearing = nil
            draft.onTarget = false
            return
        }
        // Freccia verso il piu' vicino fra quelli fuori dallo schermo: con piu' fantasmi
        // e' quello alle spalle a sorprendere. Chi sta per urlare viene prima di tutti.
        let toCamera = camera.inverse
        var hidden: (angle: Float, distance: Float)?
        for ghost in present {
            let local = toCamera * SIMD4<Float>(ghost.pose.world([0, 1.1, 0]), 1)
            let angle = atan2(local.x, -local.z)
            let urgent = ghost.kind == .screamer && ghost.phase == .windingUp
            let distance = urgent ? 0 : hypot(local.x, local.z)
            if abs(angle) > 0.5, distance < hidden?.distance ?? .infinity { hidden = (angle, distance) }
        }
        draft.bearing = hidden.map { Double($0.angle) }
        draft.onTarget = onTarget(match)
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Resta sullo stesso fantasma finche' non cade: cambiare a meta' falserebbe il conto dei colpi.
    private func aimForTest(_ horde: GhostHorde, player: SIMD3<Float>) {
        // Un urlatore passa davanti a tutti, e a stanza vuota si guarda la cassa: le schermate servono a vederli.
        if let screamer = horde.slots.compactMap({ $0 }).first(where: { $0.alive && $0.kind == .screamer }) {
            room?.aimForTest(at: screamer.pose.world([0, 0.95, 0]))
            return
        }
        if horde.living == 0, let crate = crates.first {
            room?.aimForTest(at: crate.position + [0, 0.2, 0])
            return
        }
        if let target = testTarget, horde.serials[target.slot] == target.serial,
           let ghost = horde.slots[target.slot], ghost.alive {
            room?.aimForTest(at: ghost.pose.world([0, 0.95, 0]))
            return
        }
        let living = horde.slots.indices.filter { horde.slots[$0]?.alive == true }
        func distance(_ slot: Int) -> Float {
            horde.slots[slot].map { simd_distance($0.pose.position, player) } ?? .infinity
        }
        testTarget = living.min { distance($0) < distance($1) }.map { ($0, horde.serials[$0]) }
    }
    #endif

    private func react(to event: GhostMatch.Event, in match: GhostMatch) {
        switch event {
        case .waveStarted(let wave):
            let count = match.horde.rules.count
            draft.message = "Ondata \(wave): \(count) fantasmi"
            haptics.play(.bonus)
        case .waveCleared(let wave, let bonus):
            draft.message = crates.isEmpty ? "Ondata \(wave) superata: +\(bonus) €"
                : "Ondata \(wave) superata: +\(bonus) €. Vai a una cassa."
            audio.play(.bonus)
        case .screamHit:
            guard draft.stage == .playing else { return }
            haptics.play(.enemy)
            draft.slapSequence += 1
            draft.message = "Urlo addosso! Spostati di lato quando parte l’onda."
        case .lost:
            finish()
            draft.message = "Ti hanno preso all’ondata \(match.wave)"
            rig.setVisible(false)
        case .ghost(let slot, let event):
            guard let ghost = match.horde.slots[slot] else { return }
            react(to: event, from: ghost, in: match)
        }
    }

    private func react(to event: GhostEvent, from ghost: Ghost, in match: GhostMatch) {
        let point = ghost.pose.position + [0, 1.4, 0]
        switch event {
        case .emerged:
            // Solo all'inizio: dopo coprirebbe gli avvisi che servono.
            if match.wave == 1 && match.kills == 0 {
                let health = match.horde.rules.tuning(.shroud).health
                let shots = Int((health / WeaponKind.p9.configuration.damage).rounded(.up))
                let words = ["Un colpo", "Due colpi", "Tre colpi", "Quattro colpi"][min(4, max(1, shots)) - 1]
                draft.message = "\(words) l’uno. Se alza le braccia, fai un passo indietro."
            }
        case .windup:
            audio.play(ghost.kind == .screamer ? .ghostInhale : .ghostAttack, at: point)
            if ghost.kind == .screamer && draft.stage == .playing {
                draft.message = "Urlatore! Spostati di lato o riparati dietro un mobile."
            }
        case .scream:
            audio.play(.ghostScream, at: point)
        case .slap:
            guard draft.stage == .playing else { return }
            audio.play(.ghostSlap, at: point)
            haptics.play(.enemy)
            draft.slapSequence += 1
        case .missed:
            if draft.stage == .playing { draft.message = "Schivata!" }
        case .gone, .lost:
            break
        }
    }

    private func finish() {
        draft.stage = .lost
        draft.aiming = false
        trigger = false
        draft.report = meter.summary + (virtual ? "" : " · nitidezza \(sharpness.label)")
            + " · calore \(ProcessInfo.processInfo.thermalState.rawValue)/3"
    }

    /// Cosa c'e' in un punto del pavimento. Dove il LiDAR non ha visto niente sotto i piedi
    /// si e' fuori dalla stanza: li' un fantasma non deve poter camminare.
    private func survey(_ place: SIMD2<Float>, floor: Float, world: any WorldQueries) -> FloorKind {
        // Raggio stretto, o una porta di 70 cm sembrerebbe chiusa.
        func touches(_ height: Float) -> Bool { world.overlaps([place.x, floor + height, place.y], radius: 0.18) }
        // Davanti al proprio ingresso telaio e tende arrivano in alto, ma non sono un muro.
        let threshold = gates.contains { gate in
            let offset = SIMD3<Float>(place.x, gate.center.y, place.y) - gate.center
            let ahead = simd_dot(offset, gate.normal)
            return ahead > 0 && ahead < 0.95 && simd_length(offset - gate.normal * ahead) < gate.width / 2
        }
        // Sopra i mobili arrivano solo le pareti.
        let tall = touches(1.75)
        if tall && !threshold { return .wall }
        if !threshold {
            let around: [SIMD2<Float>] = [[0, 0], [0.25, 0], [-0.25, 0], [0, 0.25], [0, -0.25]]
            let grounded = around.contains { step in
                world.raycast(origin: [place.x + step.x, floor + 1.75, place.y + step.y], direction: [0, -1, 0], length: 2.2) != nil
            }
            if !grounded { return .wall }
        }
        // Due quote: sopra i tavolini bassi e all'altezza del petto.
        guard tall || touches(0.62) || touches(1.25) else { return .free }
        // Sotto uno specchio o una finestra la parete e' bassa e sembrerebbe un mobile.
        let lowWall = !threshold && walls.contains { wall in
            let along = wall.b - wall.a
            let t = min(1, max(0, simd_dot(place - wall.a, along) / max(simd_length_squared(along), 1e-6)))
            return simd_distance(place, wall.a + along * t) < 0.15
        }
        return lowWall ? .wall : .furniture
    }

    /// La base di una parete: gli estremi orizzontali del piano.
    private static func footprint(_ plane: ARPlaneAnchor) -> (a: SIMD2<Float>, b: SIMD2<Float>)? {
        let extent = plane.planeExtent
        let turn = simd_quatf(angle: extent.rotationOnYAxis, axis: [0, 1, 0])
        let corners = [(Float(-1), Float(-1)), (-1, 1), (1, -1), (1, 1)].map { x, z -> SIMD2<Float> in
            let local = plane.center + turn.act([x * extent.width / 2, 0, z * extent.height / 2])
            let world = plane.transform * SIMD4<Float>(local, 1)
            return [world.x, world.z]
        }
        let normal = plane.transform.columns.1
        let side = SIMD2<Float>(-normal.z, normal.x)
        guard simd_length(side) > 0.5 else { return nil }
        let sorted = corners.sorted { simd_dot($0, side) < simd_dot($1, side) }
        return (sorted[0], sorted[3])
    }

    /// Pavimento e quantita' di stanza ricostruita, due volte al secondo.
    private func survey(_ frame: ARFrame) {
        var meshes = 0
        var measured: Float?
        var found: [(a: SIMD2<Float>, b: SIMD2<Float>)] = []
        for anchor in frame.anchors {
            if anchor is ARMeshAnchor {
                meshes += 1
            } else if let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal, plane.classification == .floor {
                measured = min(measured ?? .infinity, plane.transform.columns.3.y)
            } else if let plane = anchor as? ARPlaneAnchor, plane.alignment == .vertical, plane.classification == .wall,
                      let base = Self.footprint(plane) {
                found.append(base)
            }
        }
        walls = found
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
        var point: SIMD3<Float>?
        if draft.stage == .crate {
            point = crateSpot()
        } else if let ray = centerRay(),
                  let distance = world?.cameraSurface(origin: ray.origin, direction: ray.direction, length: virtual ? 12 : 5) {
            point = ray.origin + ray.direction * distance
        }
        if let point { marker?.position = point }
        marker?.isEnabled = point != nil
    }

    private func publish() {
        if let match {
            let gun = match.arsenal.current
            draft.weapon = gun.kind
            draft.owned = match.arsenal.weapons.map(\.kind)
            draft.stocked = Set(match.arsenal.weapons.filter(\.full).map(\.kind))
            draft.upgrades = Dictionary(uniqueKeysWithValues: match.arsenal.weapons.map { ($0.kind, $0.upgrades) })
            draft.supplies = Dictionary(uniqueKeysWithValues: match.arsenal.weapons.map {
                ($0.kind, "\($0.ammo) / \($0.reserve.map(String.init) ?? "∞")")
            })
            draft.ammo = gun.ammo
            draft.magazine = gun.spec.magazineCapacity
            draft.reserve = gun.reserve
            draft.reload = (gun.reloadProgress * 20).rounded() / 20
            draft.charge = (gun.charge * 10).rounded() / 10
            draft.health = Int(match.health.value.rounded(.up))
            draft.kills = match.kills
            draft.money = match.money
            draft.wave = match.wave
            draft.remaining = match.horde.remaining
            draft.countdown = match.phase == .pause ? Int(match.countdown.rounded(.up)) : nil
        }
        // Un grado alla volta: SwiftUI non deve ridisegnare a ogni fotogramma.
        if let bearing = draft.bearing { draft.bearing = (bearing * 57).rounded() / 57 }
        if draft != state { state = draft }
    }
}
