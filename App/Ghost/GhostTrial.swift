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
    enum Stage: Equatable { case unavailable, relocating, preparing, scanning, firstEdge, secondEdge, crate, editing, ready, playing, lost }
    var stage = Stage.scanning
    var message = tr("Inquadra lentamente il pavimento, le pareti e la porta.", "Slowly point at the floor, the walls and the door.")
    var canChoose = false
    /// Metri quadri di pavimento visti finora.
    var area = 0
    /// La ricostruzione dal vivo e' spenta: si gioca sulla mappa.
    var frozen = false
    /// La casa com'e' adesso sta gia' sul telefono.
    var houseSaved = false
    /// Il nome della mappa salvata su cui si sta giocando.
    var mapName: String?
    var layout = HouseRecord.Layout()
    /// L'ingresso che si sta modificando.
    var selected: Int?
    /// Ingressi da cui, da dove sta chi gioca, nessuno potrebbe arrivare.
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
    /// L'occhio e' dentro l'ottica del fucile di precisione.
    var scoped = false
    /// Misure di fluidita' dell'ultima partita.
    var report = ""
    /// Anime guadagnate in questa partita, e se l'ondata raggiunta e' un primato.
    var souls = 0
    var record = false
    var onTarget = false
    var hitSequence = 0
    var hitWasHead = false
    var hitWasKill = false
    var slapSequence = 0
    /// Da che lato e' arrivato l'ultimo danno, in radianti: zero davanti, positivo a destra.
    var hurtAngle = 0.0
    /// Secondi di prova rimasti, quando si prova un'arma da sbloccare.
    var tasteLeft: Int?
    /// Da che parte girarsi: -1 a sinistra, 1 a destra. Assente se il fantasma e' inquadrato.
    var bearing: Double?
}

/// La partita sul telefono: scansione, ingressi e casse, poi ondate finche' si resiste.
/// Le regole stanno in GhostMatch; qui si collegano a stanza, immagini e suoni.
@MainActor
final class GhostTrial: ObservableObject {
    @Published private(set) var state = GhostTrialState()
    @Published var gateKind = GhostGate.Kind.door
    @Published var level = GhostLevel.hard

    static let maxGates = 8
    static let maxCrates = 5

    let virtual: Bool
    let map = MapFeed()
    let dark = DarkFeed()
    /// L'arma da provare per un minuto, prima di sbloccarla.
    let tasting: WeaponKind?
    /// La mappa salvata su cui si gioca: ha le stesse coordinate di questa, e ingressi e casse si aggiornano da soli.
    private var mapID: UUID?
    private let restoring: Bool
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
    /// Quanto della partita e' gia' finito nel profilo.
    private var banked = MatchTally()
    private var oldRecord = 0
    private var visuals: [GhostVisual] = []
    /// Quale fantasma sta mostrando ogni lenzuolo.
    private var shown: [Int] = []
    /// Un lenzuolo a riposo per ingresso, da copiare a ogni entrata.
    private var resting: [GhostCloth] = []
    /// Quello dei fantasmini, nel loro mondo ingrandito.
    private var restingMini: GhostCloth?
    private var screamVisual: ScreamVisual?
    private var throwVisual: ThrowVisual?
    private var holes: HoleVisual?
    private var shade: DarkRenderer?
    /// Il telefono non regge il buio vero: si passa alla sfumatura. Nel simulatore c'e' solo quella.
    private var plainDark = false
    private var darkWatch = DarkWatch()
    /// La luce della casa secondo ARKit, smorzata: seguirla a scatti farebbe pulsare il buio.
    private var ambient: Float?
    private var heart = Heartbeat()
    private var score = GhostScore()
    private var lastCamera = matrix_identity_float4x4
    private var trigger = false
    /// Un tocco piu' breve di un fotogramma deve sparare lo stesso.
    private var tapped = false
    private var chargeAnnounced = false
    private var spinning = false
    #if DEBUG
    private var testTarget: (slot: Int, serial: Int)?
    #endif
    /// Le pareti riconosciute da ARKit, viste dall'alto.
    private var walls: [FloorPlan.Wall] = []
    private var knownWalls: [FloorPlan.Wall] = []
    private var house: HouseMesh?
    private var houseView: HouseView?
    /// Gli ingressi lasciati liberi dalla copertura: cambiandoli va rifatta.
    private var covered: [GhostGate] = []
    private var plan: FloorPlan?
    private var routes: HouseRoutes?
    /// La pianta su cui si gioca: quella della casa, coi varchi che le mancavano.
    private var ground: FloorPlan?
    /// Dove si e' provato l'ultima volta a raggiungere chi gioca, e se il calcolo e' ancora in corso.
    private var sought: SIMD2<Float>?
    private var seeking = false
    /// La mappa di ARKit da riconoscere: resta finche' il telefono non si e' ritrovato.
    private var startMap: ARWorldMap?
    private var loading = false
    private var savedLayout = HouseRecord.Layout()
    private var searching: TimeInterval = 0
    private var nextCover: TimeInterval = 0
    /// Posti il cui fantasma e' in un'altra stanza: senza stoffa finche' non ricompare.
    private var away: Set<Int> = []
    private var clothSteps = 0
    private var meter = FrameMeter()
    private let load = MainLoad()
    private var sharpness = Sharpness(scale: 3)
    private var nextMoan: TimeInterval = 0
    /// Fin qui l'avviso del rosso non si copre: nelle ondate alte gli urlatori lo cancellerebbero subito.
    private var redNotice: TimeInterval = 0
    private var now: TimeInterval = 0
    private var draft = GhostTrialState()

    init(virtual: Bool, saved: HouseInfo? = nil, tasting: WeaponKind? = nil) {
        self.virtual = virtual
        self.tasting = tasting
        restoring = saved != nil && !virtual
        mapID = virtual ? nil : saved?.id
        draft.mapName = virtual ? nil : saved?.name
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
            draft.message = tr("Stanza virtuale: un dito per mirare, due per spostarti.", "Virtual room: one finger to aim, two to move.")
        } else {
            guard capabilities.supported else {
                draft.stage = .unavailable
                draft.message = tr("Serve un iPhone Pro con LiDAR. Puoi comunque usare la stanza virtuale.", "You need an iPhone Pro with LiDAR. You can still use the virtual room.")
                publish()
                return
            }
            ar = ARWorldQueries(view: view)
            if restoring { loadHouse() } else { showReconstruction(in: view) }
        }
        sharpness = Sharpness(scale: view.contentScaleFactor)
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.frame(seconds: event.deltaTime) }
        }
        publish()
        resume()
        if tasting != nil {
            useSampleLayout()
            start()
        }
    }

    func disconnect() {
        subscription?.cancel()
        subscription = nil
        clearMatch()
        clearLayout()
        marker?.removeFromParent()
        marker = nil
        houseView?.remove()
        houseView = nil
        room?.disconnect()
        room = nil
        ar = nil
        if !virtual { view?.session.pause() }
        load.stop()
        audio.stop()
        haptics.stop()
        running = false
        view = nil
    }

    func pause() {
        guard running else { return }
        running = false
        // Da qui iOS puo' chiudere l'app senza avvisare: quel che si e' guadagnato va messo al sicuro.
        if let match { bank(match) }
        // Rientrando nell'app non ci si deve ritrovare i fantasmi addosso.
        if draft.stage == .playing && draft.panel == nil { show(.paused) }
        audio.pause()
        if !virtual { view?.session.pause() }
    }

    func resume() {
        guard !running, !loading, let view, draft.stage != .unavailable else { return }
        if virtual { begin(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            if let startMap {
                let configuration = capabilities.playing()
                configuration.initialWorldMap = startMap
                view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
            } else {
                view.session.run(draft.frozen ? capabilities.playing() : scanning())
            }
            begin()
        case .notDetermined:
            Task { [weak self] in
                _ = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, AVCaptureDevice.authorizationStatus(for: .video) != .notDetermined else { return }
                self.resume()
            }
        default:
            draft.message = tr("Consenti l’accesso alla fotocamera nelle Impostazioni di iOS.", "Allow camera access in iOS Settings.")
            publish()
        }
    }

    private func scanning() -> ARWorldTrackingConfiguration {
        let configuration = capabilities.configuration(profile: GamePreferences.shared.graphicsProfile)
        // Riflessi ad alta gamma e profondita' filtrata non servono alla stoffa, e pesano sulla scheda grafica.
        configuration.wantsHDREnvironmentTextures = false
        if configuration.frameSemantics.contains(.sceneDepth) { configuration.frameSemantics.remove(.smoothedSceneDepth) }
        return configuration
    }

    private func showReconstruction(in view: ARView) {
        view.environment.sceneUnderstanding.options = [.occlusion, .collision]
        view.debugOptions.insert(.showSceneUnderstanding)
    }

    // MARK: - Casa

    private func loadHouse() {
        guard let mapID else { return }
        loading = true
        draft.stage = .relocating
        draft.message = tr("Carico la casa salvata…", "Loading your saved home…")
        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { () -> (record: HouseRecord, mesh: HouseMesh, cover: HouseMesh, plan: FloorPlan, routes: HouseRoutes)? in
                guard let saved = try? HouseRecord.read(mapID) else { return nil }
                let plan = FloorPlan(mesh: saved.mesh, floor: saved.record.floor, walls: saved.record.walls)
                return (saved.record, saved.mesh, saved.mesh.cover(floor: saved.record.floor, gates: saved.record.gates), plan, HouseRoutes(plan: plan))
            }.value
            guard let self, let view = self.view else { return }
            let built = HouseView(view: view)
            guard let loaded,
                  let map = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: loaded.record.map),
                  (try? await built.build(loaded.mesh, cover: loaded.cover)) != nil else {
                built.remove()
                self.loading = false
                self.startOver(message: tr("La casa salvata non si legge più: va mappata di nuovo.", "The saved home can’t be read any more: map it again."))
                return
            }
            guard self.view === view else { built.remove(); return }
            self.houseView = built
            self.covered = loaded.record.gates
            self.house = loaded.mesh
            self.plan = loaded.plan
            self.routes = loaded.routes
            self.floor = loaded.record.floor
            self.knownWalls = loaded.record.walls
            self.savedLayout = HouseRecord.Layout(gates: loaded.record.gates, crates: loaded.record.crates)
            self.startMap = map
            self.loading = false
            self.draft.frozen = true
            self.draft.area = Int(loaded.record.area.rounded())
            self.draft.message = tr("Inquadra lentamente una stanza già mappata.", "Slowly point at a room you already mapped.")
            self.publish()
            self.resume()
        }
    }

    /// Il telefono si e' ritrovato nella casa salvata.
    private func relocated() {
        startMap = nil
        if let mapID { HouseRecord.touch(mapID) }
        draft.canChoose = true
        draft.houseSaved = true
        for gate in savedLayout.gates.prefix(Self.maxGates) { gates.append(gate) }
        for crate in savedLayout.crates.prefix(Self.maxCrates) { install(crate) }
        redrawGates()
        haptics.play(.bonus)
        if gates.isEmpty {
            draft.stage = .scanning
            draft.message = tr("Casa riconosciuta. Scegli da dove entreranno.", "Home recognised. Pick where they’ll come in.")
        } else {
            draft.stage = .ready
            draft.message = tr("Casa riconosciuta. Libera lo spazio attorno a te e non correre.", "Home recognised. Clear the space around you and don’t run.")
        }
    }

    /// Lascia perdere la casa salvata, che resta sul telefono, e mappa da capo.
    func startOver(message: String = tr("Inquadra lentamente il pavimento, le pareti e la porta.", "Slowly point at the floor, the walls and the door.")) {
        guard !virtual, !loading, let view else { return }
        clearMatch()
        clearLayout()
        houseView?.remove()
        houseView = nil
        house = nil
        plan = nil
        routes = nil
        floor = nil
        knownWalls = []
        walls = []
        startMap = nil
        mapID = nil
        draft.mapName = nil
        draft.frozen = false
        draft.houseSaved = false
        draft.canChoose = false
        draft.area = 0
        draft.stage = .scanning
        draft.message = message
        showReconstruction(in: view)
        if running {
            view.session.run(scanning(), options: [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction])
        }
        publish()
        resume()
    }

    /// Riaccende il LiDAR per aggiungere stanze a quelle gia' mappate.
    func expandMap() {
        guard draft.frozen, [.ready, .lost, .scanning].contains(draft.stage), let view else { return }
        clearMatch()
        draft.frozen = false
        draft.houseSaved = false
        draft.stage = .scanning
        draft.message = tr("Cammina piano nelle altre stanze, con le porte interne aperte.", "Walk slowly through the other rooms, with inside doors open.")
        showReconstruction(in: view)
        view.session.run(scanning())
        publish()
    }

    /// Finito di aggiungere stanze, con gli ingressi gia' scelti.
    func finishScan() {
        guard draft.stage == .scanning, !gates.isEmpty else { return }
        view?.debugOptions.remove(.showSceneUnderstanding)
        settle()
        publish()
    }

    /// Dalla ricostruzione alla mappa di gioco. Da qui in poi il LiDAR puo' riposare.
    private func freeze() async -> Bool {
        guard let view, let floor = gates.first?.center.y else { return false }
        let fresh: [(vertices: [SIMD3<Float>], indices: [UInt32])]
        if virtual {
            fresh = VirtualRoom.chunks
        } else {
            guard let frame = view.session.currentFrame else { return false }
            fresh = HouseView.chunks(frame.anchors)
        }
        let old = house
        let bases = knownWalls + walls, entries = gates
        let made = await Task.detached(priority: .userInitiated) { () -> (mesh: HouseMesh, cover: HouseMesh, plan: FloorPlan, routes: HouseRoutes) in
            var mesh = HouseMesh(chunks: fresh)
            if var known = old {
                known.merge(mesh)
                mesh = known
            }
            let plan = FloorPlan(mesh: mesh, floor: floor, walls: bases)
            return (mesh, mesh.cover(floor: floor, gates: entries), plan, HouseRoutes(plan: plan))
        }.value
        guard self.view === view, !made.mesh.isEmpty else { return false }
        if !virtual {
            let built = HouseView(view: view)
            guard (try? await built.build(made.mesh, cover: made.cover)) != nil, self.view === view else { built.remove(); return false }
            houseView?.remove()
            houseView = built
            covered = entries
            view.environment.sceneUnderstanding.options = []
            view.debugOptions.remove(.showSceneUnderstanding)
            if running { view.session.run(capabilities.playing()) }
            draft.frozen = true
            draft.area = Int(made.plan.freeArea.rounded())
        }
        house = made.mesh
        plan = made.plan
        routes = made.routes
        knownWalls = bases
        walls = []
        return true
    }

    /// Un ingresso aggiunto, spostato o tolto: davanti ai nuovi non deve restare niente che nasconda chi esce.
    private func recover() async -> Bool {
        guard let view, let house, let plan else { return false }
        let entries = gates, floor = plan.floor
        let cover = await Task.detached(priority: .userInitiated) { house.cover(floor: floor, gates: entries) }.value
        let built = HouseView(view: view)
        guard self.view === view, (try? await built.build(house, cover: cover)) != nil, self.view === view else { built.remove(); return false }
        houseView?.remove()
        houseView = built
        covered = entries
        return true
    }

    /// Con un nome nasce una mappa nuova; senza, si aggiorna quella su cui si gioca.
    func saveHouse(as name: String? = nil) {
        guard !virtual, !gates.isEmpty, [.ready, .lost].contains(draft.stage), let view else { return }
        clearMatch()
        draft.stage = .preparing
        draft.message = tr("Salvo la casa…", "Saving your home…")
        publish()
        Task { [weak self] in
            do {
                // Prima di spegnere il LiDAR: dopo, ARKit potrebbe giudicare la mappa meno completa.
                let map = try await ScanEnvironment.capture(session: view.session)
                guard let self else { return }
                if !self.draft.frozen { guard await self.freeze() else { throw ScanStorageError.unavailable } }
                guard let house = self.house, let plan = self.plan else { throw ScanStorageError.unavailable }
                let walls = self.knownWalls, gates = self.gates, crates = self.crates
                let target = name == nil ? self.mapID : nil
                let title = name ?? self.draft.mapName ?? ""
                let info = try await Task.detached(priority: .userInitiated) {
                    try HouseRecord(floor: plan.floor, area: plan.freeArea, walls: walls, gates: gates, crates: crates,
                                    mesh: house.encoded(), map: map).save(id: target, name: title)
                }.value
                self.mapID = info.id
                self.draft.mapName = info.name
                self.draft.houseSaved = true
                self.settle()
                self.draft.message = tr("“\(info.name)” salvata. La ritrovi nel menu, in Le mie mappe.", "“\(info.name)” saved. Find it in the menu, under Maps.")
                self.publish()
            } catch {
                guard let self, self.draft.stage == .preparing else { return }
                self.settle()
                self.draft.message = tr("Non ancora salvata: cammina qualche secondo inquadrando le stanze, poi riprova.", "Not saved yet: walk around for a few seconds pointing at the rooms, then try again.")
                self.publish()
            }
        }
    }

    /// Ingressi e casse di una casa salvata si aggiornano a ogni modifica.
    private func storeLayout() {
        guard let mapID else { return }
        HouseRecord.save(HouseRecord.Layout(gates: gates, crates: crates), id: mapID)
    }

    private func begin() {
        running = true
        load.start()
        clock = SimulationClock()
        audio.startDirected()
    }

    // MARK: - Scelta dell'ingresso

    func addGate() {
        guard draft.canChoose, gates.count < Self.maxGates else { return }
        clearMatch()
        firstEdge = nil
        view?.debugOptions.remove(.showSceneUnderstanding)
        draft.stage = .firstEdge
        draft.message = tr("Mira allo stipite sinistro, poi tocca Segna.", "Aim at the left side of the frame, then tap Mark.")
        publish()
    }

    func addCrate() {
        guard !gates.isEmpty, crates.count < Self.maxCrates else { return }
        clearMatch()
        draft.stage = .crate
        draft.message = tr("Mira al pavimento dove vuoi la cassa: raggiungibile, ma non davanti a un ingresso.", "Aim at the floor where you want the crate: within reach, but not in front of an entrance.")
        publish()
    }

    /// Torna indietro senza aggiungere niente.
    func cancelPlacement() {
        firstEdge = nil
        marker?.removeFromParent()
        marker = nil
        if gates.isEmpty {
            draft.stage = .scanning
            draft.message = tr("Scegli da dove entreranno.", "Pick where they’ll come in.")
        } else {
            settle()
        }
        publish()
    }

    func resetLayout() {
        clearMatch()
        clearLayout()
        storeLayout()
        draft.stage = .scanning
        draft.message = tr("Scegli da dove entreranno.", "Pick where they’ll come in.")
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
        draft.layout = HouseRecord.Layout()
        draft.selected = nil
    }

    // MARK: - Modifica di ingressi e casse

    func edit() {
        guard [.ready, .lost].contains(draft.stage), !gates.isEmpty || !crates.isEmpty else { return }
        clearMatch()
        draft.stage = .editing
        select(facing())
        draft.message = tr("Scegli un ingresso o una cassa. Quello acceso è l’ingresso scelto.", "Pick an entrance or a crate. The bright one is the chosen entrance.")
        publish()
    }

    /// L'ingresso piu' vicino al centro dello schermo: di solito e' quello che si vuole cambiare.
    private func facing() -> Int? {
        guard let ray = centerRay() else { return gates.isEmpty ? nil : 0 }
        return gates.indices.max {
            func aim(_ gate: GhostGate) -> Float { simd_dot(simd_normalize(gate.center + [0, 1, 0] - ray.origin), ray.direction) }
            return aim(gates[$0]) < aim(gates[$1])
        }
    }

    func select(_ index: Int?) {
        guard draft.stage == .editing else { return }
        draft.selected = index.flatMap { gates.indices.contains($0) ? $0 : nil }
        redrawGates()
        publish()
    }

    func replaceGate(_ index: Int, with gate: GhostGate) {
        guard draft.stage == .editing, gates.indices.contains(index), gate.isValid, gates[index] != gate else { return }
        gates[index] = gate
        redrawGates()
        storeLayout()
        publish()
    }

    /// Porta un bordo del vano alla quota inquadrata.
    func aimEdge(_ index: Int, top: Bool) {
        guard draft.stage == .editing, gates.indices.contains(index), let ray = centerRay() else { return }
        let gate = gates[index]
        guard let level = gate.level(origin: ray.origin, direction: ray.direction) else {
            draft.message = tr("Punta il mirino sull’ingresso acceso, all’altezza che vuoi.", "Point the crosshair at the bright entrance, at the height you want.")
            publish()
            return
        }
        // Spostando il bordo basso quello alto resta dov'e', e viceversa.
        let bottom = top ? gate.bottom : min(level, gate.top - GhostGate.heights.lowerBound)
        replaceGate(index, with: gate.shaped(bottom: max(0, bottom), height: (top ? level : gate.top) - max(0, bottom)))
        haptics.play(.slide)
    }

    func removeGate(_ index: Int) {
        guard draft.stage == .editing, gates.indices.contains(index) else { return }
        gates.remove(at: index)
        draft.selected = nil
        redrawGates()
        storeLayout()
        publish()
    }

    func removeCrate(_ index: Int) {
        guard draft.stage == .editing, crates.indices.contains(index) else { return }
        crates.remove(at: index)
        crateVisuals.remove(at: index).remove()
        draft.crates = crates.count
        draft.layout.crates = crates
        storeLayout()
        publish()
    }

    func finishEditing() {
        guard draft.stage == .editing else { return }
        draft.selected = nil
        redrawGates()
        cancelPlacement()
    }

    /// Le cornici non si deformano: cambiando una misura si rifanno, e sono poche barre.
    private func redrawGates() {
        for visual in gateVisuals { visual.remove() }
        gateVisuals = gates.indices.map { index in
            let look: GhostGateVisual.Look = draft.selected == index ? .chosen : .open
            let visual = GhostGateVisual(gate: gates[index], virtual: virtual, look: look, hue: ProfileStore.shared.profile.door)
            if let view { visual.show(in: view) }
            return visual
        }
        draft.gates = gates.count
        draft.layout.gates = gates
    }

    private func settle() {
        draft.stage = .ready
        draft.message = crates.isEmpty ? tr("Aggiungi una cassa per comprare armi, o altri ingressi.", "Add a crate to buy weapons, or more entrances.")
            : tr("Tutto pronto. Libera lo spazio attorno a te e non correre.", "All set. Clear the space around you and don’t run.")
    }

    func placeCrate() {
        guard draft.stage == .crate, let spot = crateSpot(), let ray = centerRay() else {
            draft.message = tr("Mira a un punto libero del pavimento, entro 4 metri.", "Aim at a clear spot on the floor, within 4 metres.")
            publish()
            return
        }
        install(GhostCrate(position: spot, yaw: atan2(ray.origin.x - spot.x, ray.origin.z - spot.z)))
        marker?.removeFromParent()
        marker = nil
        haptics.play(.slide)
        storeLayout()
        settle()
        publish()
    }

    /// Il punto di pavimento inquadrato, se niente gli sta davanti.
    private func crateSpot() -> SIMD3<Float>? {
        guard let floor = gates.first?.center.y, let ray = centerRay(), ray.direction.y < -0.05 else { return nil }
        let distance = (floor - ray.origin.y) / ray.direction.y
        guard distance > 0.4, distance < 4.5 else { return nil }
        if let surface = world?.surveyed(origin: ray.origin, direction: ray.direction, length: distance),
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
        draft.layout.crates = crates
    }

    func markEdge() {
        // Tutti gli ingressi sullo stesso pavimento, anche se la stima si affina nel frattempo.
        guard let floor = gates.first?.center.y ?? floor, let ray = centerRay(),
              let distance = world?.surveyed(origin: ray.origin, direction: ray.direction, length: virtual ? 12 : 5) else {
            draft.message = tr("Nessuna superficie. Mira alla cornice o al muro accanto, non al vetro.", "No surface. Aim at the frame or the wall beside it, not the glass.")
            publish()
            return
        }
        let point = ray.origin + ray.direction * distance
        if draft.stage == .firstEdge {
            firstEdge = point
            draft.stage = .secondEdge
            draft.message = tr("Ora mira allo stipite destro.", "Now aim at the right side of the frame.")
        } else if draft.stage == .secondEdge, let firstEdge {
            guard let gate = GhostGate(kind: gateKind, first: firstEdge, second: point, viewer: ray.origin, floor: floor) else {
                draft.message = tr("Ingresso non valido: serve una larghezza tra 35 cm e 3,5 m. Segna di nuovo lo stipite destro.", "Not a valid entrance: it must be 35 cm to 3.5 m wide. Mark the right side again.")
                publish()
                return
            }
            install(gate)
            storeLayout()
            draft.stage = .editing
            select(gates.count - 1)
            draft.message = tr("Regola l’altezza del vano, poi tocca Fatto.", "Adjust the height of the opening, then tap Done.")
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
        // Provando un'arma non si compra niente.
        if tasting == nil { install(GhostCrate(position: [1.15, floor, 0.9], yaw: -0.9)) }
        settle()
        publish()
    }

    private func install(_ gate: GhostGate) {
        firstEdge = nil
        marker?.removeFromParent()
        marker = nil
        gates.append(gate)
        redrawGates()
    }

    // MARK: - Partita

    func start() {
        guard !gates.isEmpty, [.ready, .lost].contains(draft.stage) else { return }
        clearMatch()
        let mapped = plan != nil && (virtual || draft.frozen)
        guard !mapped || (!virtual && covered != gates) else { launch(); return }
        draft.stage = .preparing
        draft.message = tr("Preparo la casa…", "Getting your home ready…")
        publish()
        Task { [weak self] in
            guard let self else { return }
            let ready = mapped ? await self.recover() : await self.freeze()
            if ready {
                self.launch()
            } else if self.draft.stage == .preparing {
                self.settle()
                self.draft.message = tr("Mappa non ancora pronta: inquadra la stanza e riprova.", "Map not ready yet: point at the room and try again.")
                self.publish()
            }
        }
    }

    private func launch() {
        guard let view, let plan else { return }
        // Ogni ingresso scelto deve funzionare, anche dove la mappa ha preso un pensile per un muro.
        let eye = (room?.cameraMatrix ?? view.cameraTransform.matrix).columns.3
        let joined = Self.join(plan.closing(gates), gates: gates, player: [eye.x, eye.z])
        ground = joined.plan
        routes = joined.routes
        sought = nil
        seeking = false
        // In una casa intera la cassa puo' essere due stanze piu' in la', e non si deve correre.
        let interval = plan.freeArea > 35 && !virtual ? GhostMatch.wavePause + 10 : GhostMatch.wavePause
        var match = GhostMatch(level: level, gates: gates, interval: interval)
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-LateWave") { match = GhostMatch(level: level, gates: gates, money: 60_000, skipping: 4) }
        // Da questa ondata il primo rosso entra senza dover prima eliminare nessuno.
        if arguments.contains("-RedWave") { match = GhostMatch(level: level, gates: gates, money: 60_000, skipping: 9) }
        // Per guardare le armi nuove bastano pochi fantasmi: con tanti il simulatore rallenta troppo.
        if arguments.contains("-Armory") { match = GhostMatch(level: level, gates: gates, money: 60_000, skipping: 0) }
        // La prova automatica misura i colpi: su un runner lento morirebbe prima di sparare.
        match.harmless = arguments.contains("-GhostTest")
        testTarget = nil
        #endif
        if let tasting {
            var seconds = GhostMatch.tasteTime
            #if DEBUG
            // Il simulatore va piu' lento del tempo vero: un minuto di gioco ne dura anche cinque.
            if ProcessInfo.processInfo.arguments.contains("-ShortTaste") { seconds = 8 }
            #endif
            match = .taste(tasting, gates: gates, seconds: seconds)
        }
        match.darkness.steady = effects.reduced
        resting = gates.map { GhostVisual.restingCloth(pose: Ghost(gate: $0).pose, floor: $0.center.y) }
        map.prepare(plan)
        let small = WaveRules(level: level, wave: 1).tuning(.mini).scale
        var tiny = GhostPose(position: gates[0].center)
        tiny.scale = small
        let mini = GhostVisual.restingCloth(pose: tiny.enlarged, floor: gates[0].center.y / small, small: true)
        restingMini = mini
        guard let created = try? (0..<GhostHorde.capacity).map({ (slot: Int) throws -> GhostVisual in
            slot < GhostHorde.big ? try GhostVisual(cloth: resting[0], gate: gates[0])
                : try GhostVisual(cloth: mini, gate: gates[0], scale: small)
        }) else {
            draft.message = tr("Impossibile creare i fantasmi su questo dispositivo.", "Can’t create the ghosts on this device.")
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
        throwVisual = ThrowVisual(view: view)
        // Tutto pronto prima della partita, per ogni arma: creato al primo sparo farebbe uno scatto.
        holes = HoleVisual(view: view)
        effects.connect(view)
        let ahead = (room?.cameraMatrix ?? view.cameraTransform.matrix) * SIMD4<Float>(0, 0.4, -3, 1)
        effects.warm(at: [ahead.x, ahead.y, ahead.z])
        heart = Heartbeat()
        score = GhostScore()
        var wanted = tasting == nil
        #if DEBUG
        // Le prove che non guardano il buio ne fanno a meno: il simulatore lo disegna a fatica.
        if ProcessInfo.processInfo.arguments.contains("-LightsOn") { wanted = false }
        #endif
        if wanted { startDark(in: view) }
        self.match = match
        banked = MatchTally()
        draft.souls = 0
        draft.record = false
        oldRecord = ProfileStore.shared.profile.records[level.rawValue] ?? 0
        clothSteps = 0
        meter = FrameMeter()
        draft.report = ""
        rig.setVisible(true)
        rig.connect(view, weapon: match.arsenal.current.kind, room: room)
        haptics.prepare(match.arsenal.current.kind)
        nextMoan = now + 0.4
        clock = SimulationClock()
        draft.stage = .playing
        if let tasting {
            draft.message = tr("Prova \(tasting.label): un minuto, senza rischi.", "Try the \(tasting.label): one minute, no risk.")
        } else {
            draft.message = virtual ? tr("Stanno arrivando…", "They’re coming…")
                : tr("Lascia la luce accesa: al buio ci pensiamo noi.", "Leave the lights on: we’ll take care of the dark.")
        }
        publish()
    }

    /// La casa vista dai fantasmi: da ogni ingresso si arriva a chi gioca.
    private nonisolated static func join(_ plan: FloorPlan, gates: [GhostGate], player: SIMD2<Float>) -> (plan: FloorPlan, routes: HouseRoutes) {
        let entries = gates.map(\.landing)
        let joined = plan.linked(entries + [player])
        return (joined, HouseRoutes(plan: joined, home: entries.first ?? player))
    }

    /// Chi gioca e' entrato dove la mappa non arriva: se c'e' lui ci si passa, e la mappa si corregge.
    private func seek(_ player: SIMD2<Float>) {
        guard !seeking, let ground, let routes, !routes.holds(player),
              sought.map({ simd_distance($0, player) > 0.4 }) ?? true else { return }
        seeking = true
        sought = player
        let gates = gates, visual = visuals.first
        Task { [weak self] in
            let joined = await Task.detached(priority: .userInitiated) { Self.join(ground, gates: gates, player: player) }.value
            // Nel frattempo la partita puo' essere finita e ricominciata.
            guard let self, self.visuals.first === visual else { return }
            self.seeking = false
            self.ground = joined.plan
            self.routes = joined.routes
        }
    }

    /// Versa nel profilo quel che non c'e' ancora. A ogni ondata, e non solo alla fine: chi esce a meta' non perde niente.
    private func bank(_ match: GhostMatch) {
        guard tasting == nil, match.tally != banked else { return }
        let before = banked
        draft.souls += ProfileStore.shared.change { $0.earn(match.tally, since: before, level: match.level, today: ProfileStore.today) }
        banked = match.tally
        draft.record = match.wave > max(1, oldRecord)
    }

    private func clearMatch() {
        if let match { bank(match) }
        ground = nil
        rig.disconnect()
        effects.disconnect()
        holes?.remove()
        holes = nil
        stopDark()
        audio.setScore(tension: 0, combat: 0)
        for visual in visuals { visual.remove() }
        visuals = []
        shown = []
        away = []
        screamVisual?.remove()
        screamVisual = nil
        throwVisual?.remove()
        throwVisual = nil
        #if targetEnvironment(simulator)
        SimulatorProjection.ghosts = []
        #endif
        match = nil
        trigger = false
        tapped = false
        draft.aiming = false
        draft.scoped = false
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
        audio.setScore(tension: 0, combat: 0)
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
            draft.message = tr("\(upgrade.title(kind)) montato", "\(upgrade.title(kind)) fitted")
            if match?.arsenal.current.kind == kind { showWeapon() } else { audio.play(.slide) }
        } else {
            haptics.play(.emptyClick)
        }
        publish()
    }

    func buy(_ kind: WeaponKind, dropping: WeaponKind? = nil) {
        // Chi ce l'ha gia' prende solo le munizioni.
        guard draft.panel == .shop, draft.owned.contains(kind) || ProfileStore.shared.profile.weapons.contains(kind),
              let outcome = match?.buy(kind, dropping: dropping) else { return }
        switch outcome {
        case .bought:
            draft.message = dropping.map { tr("\(kind.label) al posto di \($0.label)", "\(kind.label) instead of \($0.label)") } ?? tr("Comprata: \(kind.label)", "Bought: \(kind.label)")
            showWeapon()
        case .refilled:
            draft.message = tr("Munizioni al completo", "Ammo full")
            audio.play(.reload)
        case .tooExpensive, .full, .needsRoom:
            haptics.play(.emptyClick)
        }
        publish()
    }

    private func showWeapon() {
        guard let view, let gun = match?.arsenal.current else { return }
        let spec = gun.spec
        rig.connect(view, weapon: spec.id, upgrades: gun.upgrades, room: room)
        audio.play(.slide)
        haptics.play(.slide)
        haptics.prepare(spec.id)
    }

    // MARK: - Sparo

    private func shoot(_ match: inout GhostMatch) {
        guard let ray = centerRay() else { return }
        let started = ContinuousClock.now
        let kind = match.arsenal.current.kind
        let spec = match.arsenal.current.spec
        audio.play(.weapon(kind))
        haptics.play(.weapon(kind))
        rig.fire(empty: match.arsenal.current.ammo == 0)
        match.darkness.shot()
        let shots = match.arsenal.pattern(aiming: draft.aiming).map { angles -> (direction: SIMD3<Float>, wall: (distance: Float, normal: SIMD3<Float>)?) in
            let direction = deviate(ray.direction, by: angles * (Float.pi / 180))
            return (direction, world?.struck(origin: ray.origin, direction: direction, length: spec.range))
        }
        let rays = shots.map { (direction: $0.direction, cover: $0.wall?.distance) }
        let cover = rays[0].cover
        // Dove finisce un colpo che non prende nessuno.
        let far = ray.origin + rays[0].direction * min(cover ?? 9, 12)
        guard spec.round != .grenade else {
            // Parte dalla canna verso il punto mirato; con un muro addosso, dagli occhi, o ci nascerebbe dentro.
            let start = (cover ?? 9) > 0.9 ? rig.muzzlePosition ?? ray.origin : ray.origin
            let way = far - start
            match.launch(origin: start, direction: simd_length(way) > 0.1 ? simd_normalize(way) : ray.direction)
            meter.add(shot: started.duration(to: .now), of: kind)
            return
        }
        var hits = match.volley(origin: ray.origin, rays: rays)
        if spec.round == .arc, let first = hits.first {
            hits += match.arc(from: first) { world?.clear($0, $1) ?? true }
        }
        mark(hits, from: ray.origin, in: match)
        scar(shots, hits: hits, from: ray.origin, through: kind == .lxc)
        if let muzzle = rig.muzzlePosition {
            if spec.round == .beam {
                // Quello pesante passa oltre: il raggio si vede arrivare fino al muro.
                let end = kind == .lxc ? far : hits.last?.point ?? far
                effects.beam(origin: muzzle, direction: end - muzzle, distance: simd_distance(muzzle, end), weapon: kind)
            } else if spec.round == .arc {
                var from = muzzle
                for end in hits.isEmpty ? [far] : hits.map(\.point) {
                    effects.arc(from: from, to: end, weapon: kind)
                    from = end
                }
            }
        }
        meter.add(shot: started.duration(to: .now), of: kind)
    }

    /// Un foro, polvere e un suono per ogni colpo finito sulla parete invece che su un fantasma.
    private func scar(_ shots: [(direction: SIMD3<Float>, wall: (distance: Float, normal: SIMD3<Float>)?)],
                      hits: [GhostMatch.Hit], from origin: SIMD3<Float>, through: Bool) {
        guard let holes, let floor = gates.first?.center.y else { return }
        var sounded = false
        for shot in shots {
            guard let wall = shot.wall else { continue }
            // Il raggio pesante passa i fantasmi e arriva comunque al muro.
            let stopped = !through && hits.contains { hit in
                let way = hit.point - origin
                return simd_length(way) > 0.01 && simd_dot(simd_normalize(way), shot.direction) > 0.99999
            }
            guard !stopped else { continue }
            let point = origin + shot.direction * wall.distance
            let inside = point - wall.normal * 0.08
            let surface = HitSurface(at: point, normal: wall.normal, floor: floor, kind: floorKind([inside.x, inside.z]), panes: knownWalls + walls)
            holes.add(at: point, normal: wall.normal, surface: surface)
            effects.chip(at: point, normal: wall.normal, glass: surface == .glass)
            if !sounded { audio.play(.impact(surface), at: point) }
            sounded = true
        }
    }

    /// Fori, cadute e segni sullo schermo di quel che si e' preso.
    private func mark(_ hits: [GhostMatch.Hit], from origin: SIMD3<Float>, in match: GhostMatch) {
        for hit in hits {
            let way = hit.point - origin
            visuals[hit.slot].shot(at: hit.point, direction: simd_length(way) > 0.01 ? simd_normalize(way) : [0, 0, -1])
            if hit.killed {
                visuals[hit.slot].die()
                audio.play(.ghostDeath, at: hit.point)
                haptics.play(.destroyed)
            } else if let ghost = match.horde.slots[hit.slot] {
                visuals[hit.slot].wear(GhostWear(health: ghost.health, full: ghost.tuning.health))
            }
        }
        guard !hits.isEmpty else { return }
        draft.hitWasKill = hits.contains(where: \.killed)
        audio.confirmHit(kill: draft.hitWasKill)
        draft.hitSequence += 1
        draft.hitWasHead = hits.contains(where: \.head)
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
        for visual in gateVisuals { visual.turn(now) }
        let busy = load.take()
        let tracking: Bool
        if let room {
            // A gioco fermo la visuale resta dov'era: chi appoggia il telefono non deve ritrovarsi girato.
            if draft.panel == nil { room.update(seconds: seconds) }
            tracking = true
        } else if let frame = view.session.currentFrame, case .normal = frame.camera.trackingState {
            ar?.refresh(frame)
            if let estimate = frame.lightEstimate {
                let now = Float(estimate.ambientIntensity)
                ambient = ambient.map { $0 + (now - $0) * 0.02 } ?? now
            }
            tracking = true
            if draft.stage == .relocating { relocated() }
            if !draft.frozen && now >= nextSurvey {
                nextSurvey = now + 0.5
                survey(frame)
            }
        } else {
            tracking = false
            if draft.stage == .relocating {
                searching += seconds
                if searching > 20 {
                    draft.message = tr("Non la riconosco ancora. Accendi la luce e vai dove avevi iniziato la mappa.", "I don’t recognise it yet. Turn on the light and go where you started the map.")
                }
            }
        }
        draft.tracking = tracking
        if draft.stage == .playing && draft.panel == nil {
            meter.add(frame: seconds, main: busy)
            if !virtual, sharpness.add(frame: seconds) { view.contentScaleFactor = sharpness.scale }
            if !plainDark, shade != nil, match?.darkness.light ?? 1 < 0.95, darkWatch.add(frame: seconds) { usePlainDark() }
        }
        let steps = draft.panel != nil ? 0 : clock.advance(seconds: seconds, tracking: tracking)
        guard tracking else { publish(); return }

        let camera = room?.cameraMatrix ?? view.cameraTransform.matrix
        lastCamera = camera
        audio.updateListener(camera)
        if [.firstEdge, .secondEdge, .crate].contains(draft.stage) { updateMarker(in: view) }
        if now >= nextCover {
            nextCover = now + 0.5
            houseView?.update(player: [camera.columns.3.x, camera.columns.3.y, camera.columns.3.z])
        }
        if steps > 0 { advance(steps: steps, camera: camera) }
        if let match { shroud(match, camera: camera) }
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
        match.darkness.steady = effects.reduced
        let started = ContinuousClock.now
        seek([player.x, player.z])
        routes?.aim(at: [player.x, player.z])
        let paths = routes
        for _ in 0..<steps {
            let events = match.update(dt, player: player, sight: { world.clear($0, player) },
                                      reach: { world.raycast(origin: $0, direction: $1, length: $2) ?? $2 },
                                      wall: { floorKind($0) == .wall },
                                      visible: { simd_distance($0, player) < HouseView.sight && world.clear(player, $0) },
                                      guide: { paths?.next(from: $0) },
                                      blocked: { point in
                if crates.contains(where: { hypot($0.position.x - point.x, $0.position.z - point.y) < 0.45 }) { return true }
                return floorKind(point) != .free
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
            if gun.spin > 0 && !spinning { audio.play(.spinup); haptics.play(.spinup) }
            spinning = gun.spin > 0
        }
        let moved = ContinuousClock.now

        // Chi e' appena entrato prende in prestito un lenzuolo gia' pronto.
        let horde = match.horde
        let newcomer = visuals.indices.contains { horde.slots[$0] != nil && shown[$0] != horde.serials[$0] }
        for slot in visuals.indices {
            guard let ghost = horde.slots[slot] else {
                visuals[slot].root.isEnabled = false
                away.remove(slot)
                continue
            }
            let entered = shown[slot] != horde.serials[slot]
            shown[slot] = horde.serials[slot]
            if ghost.remote {
                away.insert(slot)
                visuals[slot].root.isEnabled = false
                continue
            }
            guard entered || away.contains(slot) else { continue }
            away.remove(slot)
            let origin = gates.firstIndex { $0.center == ghost.gate.center } ?? 0
            let base = ghost.kind == .mini ? restingMini ?? resting[origin] : resting[origin]
            var cloth = base.carried(to: ghost.pose.enlarged)
            cloth.desynchronize(Float(horde.serials[slot] * 3 + slot) * 2.3)
            visuals[slot].recast(cloth: cloth, gate: ghost.phase == .emerging ? ghost.gate : nil, floor: floor, kind: ghost.kind)
            visuals[slot].root.isEnabled = true
        }
        // La stoffa avanza un passo ogni due: meta' dei fantasmi per fotogramma, a turno.
        // Chi e' ancora fuori o gia' svanito non costa niente.
        let before = clothSteps
        clothSteps += steps
        let moving = visuals.indices.filter { slot in horde.slots[slot].map { $0.phase != .gone && !$0.remote } ?? false }
        let due = moving.filter { (clothSteps + $0) / 2 > (before + $0) / 2 }
        for group in [due.filter { $0 < GhostHorde.big }, due.filter { $0 >= GhostHorde.big }] {
            let poses = group.compactMap { horde.slots[$0]?.pose }
            guard let scale = poses.first?.scale else { continue }
            let enlarged = poses.map(\.enlarged)
            var cloths = group.map { visuals[$0].cloth }
            if scale < 1 { for index in cloths.indices { cloths[index].lift(toward: enlarged[index]) } }
            GhostCloth.stepAll(&cloths, dt: GhostCloth.tick, poses: enlarged, floor: floor / scale)
            for (cloth, index) in zip(cloths, group) { visuals[index].replaceCloth(cloth) }
        }
        let draped = ContinuousClock.now

        for slot in moving {
            guard let ghost = horde.slots[slot] else { continue }
            visuals[slot].render(ghost: ghost, blend: Float((clothSteps + slot) % 2) * 0.5, elapsed: elapsed)
        }
        screamVisual?.show(match.screams)
        throwVisual?.show(horde, grenades: match.grenades)
        map.update(now: now, camera: camera, horde: horde, crates: crates.map(\.position))
        self.match = match
        if draft.stage == .playing {
            meter.add(movement: started.duration(to: moved), cloth: moved.duration(to: draped),
                      drawing: draped.duration(to: .now))
        }
        let present = horde.slots.compactMap { $0 }.filter(\.alive)
        holes?.update(elapsed)
        score.update(elapsed, living: present.count, red: present.contains { $0.kind == .crimson }, entered: newcomer,
                     fighting: match.phase == .fighting && draft.stage == .playing)
        audio.setScore(tension: score.tension, combat: score.combat)
        if draft.stage == .playing, heart.update(elapsed, health: match.health.value) { audio.play(.heartbeat) }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-GhostTest") { aimForTest(horde, player: player) }
        #endif

        let gun = match.arsenal.current
        rig.update(deltaTime: elapsed, aiming: draft.aiming && !gun.reloading, reloadProgress: gun.reloadProgress,
                   reloading: gun.reloading, switching: match.arsenal.switching, spin: gun.spin)
        // Con l'occhio nell'ottica l'arma non si vede: coprirebbe il centro.
        draft.scoped = draft.aiming && gun.kind.scoped && !gun.reloading && match.arsenal.switching == 0
        rig.setScoped(draft.scoped)
        if let voice = present.randomElement(), now >= nextMoan {
            nextMoan = now + Double.random(in: 4.5...7.5)
            let cue: SoundCue = switch voice.kind {
            case .crimson: .crimsonMoan
            case .mini: .miniGiggle
            default: .ghostMoan
            }
            audio.play(cue, at: voice.pose.position + [0, voice.kind == .mini ? 0.4 : 1.5, 0])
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
            let urgent = (ghost.kind == .screamer || ghost.casting) && ghost.phase == .windingUp
            // Chi e' in un'altra stanza si segnala solo se qui non c'e' nessuno.
            let distance = urgent ? 0 : hypot(local.x, local.z) + (ghost.remote ? 100 : 0)
            if abs(angle) > 0.5, distance < hidden?.distance ?? .infinity { hidden = (angle, distance) }
        }
        draft.bearing = hidden.map { $0.angle < 0 ? -1 : 1 }
        draft.onTarget = onTarget(match)
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Resta sullo stesso fantasma finche' non cade: cambiare a meta' falserebbe il conto dei colpi.
    private func aimForTest(_ horde: GhostHorde, player: SIMD3<Float>) {
        // Un urlatore passa davanti a tutti, e a stanza vuota si guarda la cassa: le schermate servono a vederli.
        if let special = horde.slots.compactMap({ $0 }).first(where: { $0.alive && ($0.kind == .crimson || $0.kind == .screamer) }) {
            room?.aimForTest(at: special.pose.world([0, 0.95, 0]))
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
            // Provando un'arma il messaggio resta quello della prova.
            if tasting == nil { draft.message = tr("Ondata \(wave): \(count) fantasmi", "Wave \(wave): \(count) ghosts") }
            haptics.play(.bonus)
        case .waveCleared(let wave, let bonus):
            draft.message = crates.isEmpty ? tr("Ondata \(wave) superata: +\(bonus) ossa", "Wave \(wave) cleared: +\(bonus) bones")
                : tr("Ondata \(wave) superata: +\(bonus) ossa. Vai a una cassa.", "Wave \(wave) cleared: +\(bonus) bones. Go to a crate.")
            audio.play(.bonus)
            bank(match)
        case .screamHit(let place):
            guard draft.stage == .playing else { return }
            haptics.play(.enemy)
            hurt(from: place)
            if ProcessInfo.processInfo.systemUptime > redNotice { draft.message = tr("Urlo addosso! Spostati di lato quando parte l’onda.", "The scream hit you! Sidestep when the wave starts.") }
        case .light(let change):
            guard draft.stage == .playing else { return }
            switch change {
            case .flicker: audio.play(.lampFlicker)
            case .blackout:
                audio.play(.lampSwitch)
                haptics.play(.slide)
                draft.message = tr("È saltata la luce!", "The lights are out!")
            case .torch:
                audio.play(.torchClick)
                haptics.play(.emptyClick)
                draft.message = tr("Torcia accesa: illumina dove miri.", "Torch on: it lights up where you aim.")
            }
        case .tasted:
            finish()
            draft.message = tr("Tempo scaduto", "Time’s up")
            rig.setVisible(false)
        case .lost:
            bank(match)
            finish()
            draft.message = tr("Ti hanno preso all’ondata \(match.wave)", "They got you on wave \(match.wave)")
            rig.setVisible(false)
        case .blast(let place, let hits):
            audio.play(.explosion, at: place)
            haptics.play(.explosion)
            effects.blast(at: place)
            mark(hits, from: place, in: match)
        case .ghost(let slot, let event):
            guard let ghost = match.horde.slots[slot] else { return }
            react(to: event, from: ghost, in: match)
        }
    }

    /// Un danno preso: rosso solo dal lato di chi l'ha fatto.
    private func hurt(from place: SIMD3<Float>) {
        draft.hurtAngle = Double(DamageCompass.angle(from: place, camera: lastCamera))
        draft.slapSequence += 1
    }

    private func react(to event: GhostEvent, from ghost: Ghost, in match: GhostMatch) {
        let point = ghost.pose.position + [0, 1.4, 0]
        switch event {
        case .emerged where ghost.kind == .mini:
            audio.play(.miniLand, at: ghost.pose.position)
            audio.play(.miniGiggle, at: ghost.pose.position + [0, 0.4, 0])
        case .emerged:
            // Solo all'inizio: dopo coprirebbe gli avvisi che servono.
            if match.wave == 1 && match.kills == 0 {
                let health = match.horde.rules.tuning(.shroud).health
                let shots = Int((health / WeaponKind.p9.configuration.damage).rounded(.up))
                let count = min(4, max(1, shots)) - 1
                let words = tr(["Un colpo", "Due colpi", "Tre colpi", "Quattro colpi"][count], ["One shot", "Two shots", "Three shots", "Four shots"][count])
                draft.message = tr("\(words) l’uno. Se alza le braccia, fai un passo indietro.", "\(words) each. If it raises its arms, step back.")
            }
        case .windup:
            audio.play(ghost.kind == .screamer || ghost.casting ? .ghostInhale : ghost.kind == .mini ? .miniGiggle : .ghostAttack, at: point)
            if ghost.casting && draft.stage == .playing {
                draft.message = tr("Fantasma rosso! Lancia i fantasmini: guarda i cerchi a terra.", "Red ghost! It throws little ones: watch the circles on the floor.")
                redNotice = ProcessInfo.processInfo.systemUptime + 3
            }
            if ghost.kind == .screamer && draft.stage == .playing && ProcessInfo.processInfo.systemUptime > redNotice {
                draft.message = tr("Urlatore! Spostati di lato o riparati dietro un mobile.", "Screamer! Sidestep or take cover behind furniture.")
            }
        case .scream:
            audio.play(.ghostScream, at: point)
        case .cast:
            audio.play(.crimsonCast, at: point)
        case .slap:
            guard draft.stage == .playing else { return }
            audio.play(.ghostSlap, at: point)
            haptics.play(.enemy)
            hurt(from: ghost.pose.position)
        case .missed:
            if draft.stage == .playing { draft.message = tr("Schivata!", "Dodged!") }
        case .gone, .lost:
            break
        }
    }

    // MARK: - Buio

    private func startDark(in view: ARView) {
        darkWatch = DarkWatch()
        #if targetEnvironment(simulator)
        plainDark = true
        #else
        plainDark = false
        let renderer = DarkRenderer()
        guard renderer.ready else { plainDark = true; return }
        shade = renderer
        renderer.attach(to: view)
        #endif
    }

    private func usePlainDark() {
        plainDark = true
        #if !targetEnvironment(simulator)
        DarkRenderer.detach(from: view)
        #endif
    }

    private func stopDark() {
        #if !targetEnvironment(simulator)
        DarkRenderer.detach(from: view)
        #endif
        shade = nil
        plainDark = false
        dark.clear()
    }

    /// Porta il buio di questo istante a chi lo disegna, con quello che deve restare visibile.
    private func shroud(_ match: GhostMatch, camera: simd_float4x4) {
        guard tasting == nil, shade != nil || plainDark, let view, let floor = gates.first?.center.y else { return }
        var scene = DarkView()
        scene.light = Darkness.corrected(match.darkness.shown, ambient: ambient)
        scene.torch = match.darkness.torch
        scene.camera = camera
        scene.floor = floor
        let eye = SIMD3<Float>(camera.columns.3.x, camera.columns.3.y, camera.columns.3.z)
        let hue = ProfileStore.shared.profile.door.core
        for scream in match.screams {
            let turn = simd_quatf(from: [0, 0, 1], to: scream.direction)
            scene.signs.append(DarkSign(center: scream.center, across: turn.act([scream.radius, 0, 0]), up: turn.act([0, scream.radius, 0]),
                                        round: true, inner: 0.6, color: [0.80, 0.93, 1]))
        }
        for ghost in match.horde.slots.compactMap({ $0 }) where ghost.alive {
            guard let landing = ghost.landing else { continue }
            scene.signs.append(DarkSign(center: landing + [0, 0.015, 0], across: [0.31, 0, 0], up: [0, 0, -0.31], round: true, color: [1, 0.16, 0.10]))
        }
        for gate in gates {
            let side = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), gate.normal))
            // Appena davanti al muro, compreso l'alone della cornice.
            scene.signs.append(DarkSign(center: gate.center + [0, gate.bottom + gate.height / 2, 0] + gate.normal * 0.02,
                                        across: side * (gate.width / 2 + 0.06), up: [0, gate.height / 2 + 0.06, 0], color: hue))
        }
        for slot in visuals.indices {
            guard let ghost = match.horde.slots[slot], ghost.alive, !ghost.remote else { continue }
            // Di spalle gli occhi non si vedono, nemmeno al buio.
            let face = ghost.pose.world([0, 1.5, 0.2]) - ghost.pose.world([0, 1.5, 0])
            guard simd_dot(face, eye - ghost.pose.position) > 0 else { continue }
            scene.eyes += visuals[slot].gaze()
        }
        guard plainDark else { shade?.show(scene); return }
        let inverse = camera.inverse, bounds = view.bounds
        let focal = room.map { bounds.height / 2 / CGFloat(tan($0.verticalFOV * .pi / 360)) }
        // Qui la profondita' non c'e': senza guardare i fantasmi, porte e occhi si vedrebbero attraverso di loro.
        let sheets = match.horde.slots.compactMap { $0 }.filter { $0.alive && !$0.remote }.map(\.pose.position)
        dark.show(scene, height: focal ?? bounds.height * 1.2, screen: { point in
            let local = inverse * SIMD4<Float>(point, 1)
            guard local.z < -0.1 else { return nil }
            guard let focal else { return view.project(point) }
            return CGPoint(x: bounds.midX - CGFloat(local.x / local.z) * focal, y: bounds.midY + CGFloat(local.y / local.z) * focal)
        }, clear: { point in
            let way = point - eye, length = simd_length(way)
            guard length > 0.2 else { return true }
            let covered = sheets.contains { sheet in
                let ahead = simd_dot(sheet - eye, way / length)
                // Mezzo metro prima: gli occhi non li copre il lenzuolo su cui stanno.
                guard ahead > 0.3, ahead < length - 0.5 else { return false }
                let place = eye + way * (ahead / length)
                return simd_distance(SIMD2(place.x, place.z), SIMD2(sheet.x, sheet.z)) < 0.28 && place.y > sheet.y && place.y < sheet.y + 1.75
            }
            guard !covered else { return false }
            return world?.clear(eye, eye + way * ((length - 0.12) / length)) ?? true
        })
    }

    private func finish() {
        draft.stage = .lost
        draft.aiming = false
        draft.scoped = false
        trigger = false
        draft.report = meter.summary + (virtual ? "" : " · nitidezza \(sharpness.label)")
            + " · calore \(ProcessInfo.processInfo.thermalState.rawValue)/3"
            + (shade.map { " · \($0.summary)" } ?? "") + (plainDark && !virtual ? " · buio semplice" : "")
        if !virtual, let format = view?.session.configuration?.videoFormat {
            draft.report += " · camera \(format.framesPerSecond)"
        }
    }

    /// Cosa c'e' in un punto del pavimento, secondo la pianta. Davanti al proprio ingresso telaio e
    /// tende arrivano in alto, ma non sono un muro.
    private func floorKind(_ place: SIMD2<Float>) -> FloorKind {
        let kind = (ground ?? plan)?.kind(place) ?? .free
        guard kind == .wall else { return kind }
        let threshold = gates.contains { gate in
            let offset = SIMD3<Float>(place.x, gate.center.y, place.y) - gate.center
            let ahead = simd_dot(offset, gate.normal)
            return ahead > 0 && ahead < 0.95 && simd_length(offset - gate.normal * ahead) < gate.width / 2
        }
        return threshold ? .furniture : .wall
    }

    /// La base di una parete: gli estremi orizzontali del piano.
    private static func footprint(_ plane: ARPlaneAnchor) -> FloorPlan.Wall? {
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
        return FloorPlan.Wall(a: sorted[0], b: sorted[3])
    }

    /// Il contorno di un piano, non il rettangolo che lo contiene: in una casa a L sarebbe il doppio.
    private static func area(_ plane: ARPlaneAnchor) -> Float {
        let points = plane.geometry.boundaryVertices
        guard points.count > 2 else { return 0 }
        var sum: Float = 0
        for index in points.indices {
            let a = points[index], b = points[(index + 1) % points.count]
            sum += a.x * b.z - b.x * a.z
        }
        return abs(sum) / 2
    }

    /// Pavimento e quantita' di stanza ricostruita, due volte al secondo.
    private func survey(_ frame: ARFrame) {
        var meshes = 0
        var measured: Float?
        var found: [FloorPlan.Wall] = []
        var area: Float = 0
        for anchor in frame.anchors {
            if anchor is ARMeshAnchor {
                meshes += 1
            } else if let plane = anchor as? ARPlaneAnchor, plane.alignment == .horizontal, plane.classification == .floor {
                measured = min(measured ?? .infinity, plane.transform.columns.3.y)
                area += Self.area(plane)
            } else if let plane = anchor as? ARPlaneAnchor, plane.alignment == .vertical, [.wall, .window].contains(plane.classification),
                      var base = Self.footprint(plane) {
                if plane.classification == .window { base.glass = true }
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
        draft.area = Int(area.rounded())
        guard draft.stage == .scanning else { return }
        // Aggiungendo stanze gli ingressi ci sono gia', e il messaggio pure.
        guard gates.isEmpty else { draft.canChoose = true; return }
        draft.canChoose = meshes >= 3 && floor.map { c.y - $0 > 0.7 } == true
        draft.message = draft.canChoose ? tr("Stanza rilevata. Scegli l’ingresso, o continua nelle altre stanze con le porte interne aperte.", "Room found. Pick the entrance, or carry on into other rooms with inside doors open.")
            : tr("Inquadra lentamente il pavimento, le pareti e la porta.", "Slowly point at the floor, the walls and the door.")
    }

    private func updateMarker(in view: ARView) {
        if marker == nil {
            let created = AnchorEntity(world: SIMD3<Float>.zero)
            created.addChild(ModelEntity(mesh: .generateSphere(radius: 0.022),
                                         materials: [UnlitMaterial(color: UIColor(red: 0.95, green: 0.12, blue: 0.10, alpha: 1))]))
            view.scene.addAnchor(created)
            marker = created
        }
        var point: SIMD3<Float>?
        if draft.stage == .crate {
            point = crateSpot()
        } else if let ray = centerRay(),
                  let distance = world?.surveyed(origin: ray.origin, direction: ray.direction, length: virtual ? 12 : 5) {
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
            // Conta solo se si sta ricaricando: a passi piu' fini SwiftUI ridisegnerebbe per niente.
            draft.reload = gun.reloading ? 1 : 0
            draft.charge = (gun.charge * 10).rounded() / 10
            draft.health = Int(match.health.value.rounded(.up))
            draft.kills = match.kills
            draft.money = match.money
            draft.wave = match.wave
            draft.remaining = match.horde.remaining
            draft.countdown = match.phase == .pause && match.tasting == nil ? Int(match.countdown.rounded(.up)) : nil
            draft.tasteLeft = match.tasting.map { Int($0.rounded(.up)) }
        }
        if draft != state { state = draft }
    }
}
