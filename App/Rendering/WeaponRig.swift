import Foundation
import RealityKit
import UIKit
import VectorARCore
import simd
import os

/// Camera-relative weapon. A procedural model appears immediately while the
/// original USDZ is loaded asynchronously; both use the same animated nodes.
@MainActor
final class WeaponRig {
    private weak var view: ARView?
    private weak var room: VirtualRoom?
    private var anchor: AnchorEntity?
    private var model: WeaponModel?
    private var assetTask: Task<Void, Never>?
    var onBounce: ((SIMD3<Float>) -> Void)?
    private var ejection: WeaponEjection?
    private var previousCamera: Transform?
    private var aimingAmount: Float = 0
    private var recoil: Float = 0
    private var actionAmount: Float = 0
    /// Secondi dall'ultimo colpo: la pompa si tira dopo lo sparo, non insieme.
    private var sinceShot: Float = 9
    private var barrels: Float = 0
    private var actionLocked = false
    private var flashFrames = 0
    private var flashScale: Float = 1
    private var flashAngle: Float = 0
    private var sway = SIMD3<Float>.zero
    private var swayRotation = SIMD3<Float>.zero
    private var reloadAmount: Float = 0
    private var motion = ReloadMotion(.p9, progress: nil)
    private var magazineDropped = false
    // I guanti si scelgono nel menu: durante una partita non cambiano.
    private let rightHand = HandModel(left: false, style: ProfileStore.shared.profile.glove)
    private let leftHand = HandModel(left: true, style: ProfileStore.shared.profile.glove)
    private var wasReloading = false
    private var switchingAmount: Float = 0
    private var elapsed: Float = 0
    private var visible = true

    func connect(_ view: ARView, weapon: WeaponKind, upgrades: Set<WeaponUpgrade> = [], room: VirtualRoom? = nil) {
        guard self.view !== view || model?.kind != weapon || model?.upgrades != upgrades else { return }
        if self.view === view, let anchor {
            assetTask?.cancel()
            self.room = room
            model?.root.removeFromParent()
            resetWeaponMotion()
            let replacement = WeaponModel(kind: weapon, upgrades: upgrades)
            anchor.addChild(replacement.root)
            model = replacement
            takeHold(of: replacement)
            applyPose()
            loadAsset(for: replacement)
            return
        }
        disconnect()
        self.view = view
        self.room = room
        let cameraAnchor = room == nil ? AnchorEntity(.camera) : AnchorEntity(world: SIMD3<Float>.zero)
        if let room { cameraAnchor.transform = Transform(matrix: room.cameraMatrix) }
        let weaponModel = WeaponModel(kind: weapon, upgrades: upgrades)
        cameraAnchor.name = "playerWeapon"
        cameraAnchor.addChild(weaponModel.root)
        view.scene.addAnchor(cameraAnchor)
        anchor = cameraAnchor
        model = weaponModel
        takeHold(of: weaponModel)
        ejection = WeaponEjection(view: view)
        ejection?.onBounce = onBounce
        previousCamera = room == nil ? view.cameraTransform : cameraAnchor.transform
        cameraAnchor.isEnabled = visible
        applyPose()
        loadAsset(for: weaponModel)
    }

    /// Le mani passano da un'arma all'altra: crearle a ogni cambio costerebbe per niente.
    private func takeHold(of model: WeaponModel) {
        for hand in [rightHand, leftHand] {
            if let hand { model.root.addChild(hand.entity) }
        }
        if let rightHand, let place = HandModel.place(model.kind, "right") { rightHand.entity.transform = place }
        motion = ReloadMotion(model.kind, progress: nil)
        #if targetEnvironment(simulator)
        SimulatorProjection.hands = [rightHand, leftHand].compactMap { $0 }
        SimulatorProjection.weapon = nil
        #endif
    }

    private func loadAsset(for candidate: WeaponModel) {
        assetTask = Task { @MainActor [weak self, weak candidate] in
            guard let candidate else { return }
            let paint = ProfileStore.shared.profile.paint(candidate.kind)
            let asset = await WeaponModel.load(kind: candidate.kind)
            // Se la vernice non e' ancora pronta l'arma arriva in mano lo stesso, e si colora un attimo dopo:
            // aspettarla vorrebbe dire cominciare la partita a mani vuote.
            let ready = WeaponSkin.isReady(paint, kind: candidate.kind)
            if ready, let asset { await WeaponSkin.apply(paint, to: asset, kind: candidate.kind) }
            guard !Task.isCancelled, let self, self.model === candidate else { return }
            guard let asset else { candidate.showFallback(); return }
            guard candidate.install(asset: asset, paint: paint) else { candidate.showFallback(); return }
            self.applyPose()
            if !ready { await WeaponSkin.apply(paint, to: asset, kind: candidate.kind) }
        }
    }

    /// Da chiamare con l'arma scelta in vetrina, prima della conferma.
    static func preload(_ kind: WeaponKind) { Task { @MainActor in await WeaponModel.preload(kind) } }

    /// Dentro l'ottica resta tutto acceso, ma l'arma non si disegna.
    func setScoped(_ scoped: Bool) {
        guard let anchor, visible, anchor.isEnabled == scoped else { return }
        anchor.isEnabled = !scoped
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
        anchor?.isEnabled = visible
        if !visible {
            previousCamera = nil
            recoil = 0
            flashFrames = 0
            model?.flash.isEnabled = false
            model?.clearMuzzleParticles()
            ejection?.clear()
        }
    }

    private var cameraMatrix: simd_float4x4? { room?.cameraMatrix ?? view?.cameraTransform.matrix }

    /// Sample the animated muzzle against the latest camera pose.
    var muzzlePosition: SIMD3<Float>? {
        guard visible, let model, let cameraMatrix else { return nil }
        let pose = cameraMatrix * model.root.transform.matrix
        let p = pose * SIMD4<Float>(model.muzzleOffset, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    func fire(empty: Bool = false) {
        guard let model, visible else { return }
        let specification = TuningStore.shared.tuning.spec(model.kind)
        recoil = min(1.35, recoil + min(1.2, specification.recoil * 0.44))
        actionAmount = 1
        actionLocked = empty
        sinceShot = 0
        flashFrames = Int.random(in: 1...2)
        flashScale = Float.random(in: 0.75...1.27)
        flashAngle = Float.random(in: 0...(2 * .pi))
        applyPose()
        if !GamePreferences.shared.reduceEffects && !UIAccessibility.isReduceMotionEnabled {
            let budget = DevicePerformance.tuning(for: GamePreferences.shared.graphicsProfile).particleLimit
            model.emitMuzzleParticles(count: min(budget, model.kind == .lxc ? 10 : 6), smoke: specification.round == .hitscan && specification.rpm < 500)
            if specification.round == .hitscan, let cameraMatrix {
                let pose = cameraMatrix * model.root.transform.matrix
                let point = pose * SIMD4<Float>(model.ejectionOffset, 1)
                let direction = pose * SIMD4<Float>(0.95, 0.52, 0.16, 0)
                ejection?.eject(at: SIMD3(point.x, point.y, point.z),
                                direction: simd_normalize(SIMD3(direction.x, direction.y, direction.z)),
                                kind: model.kind)
            }
        }
    }

    func update(deltaTime: Float, aiming: Bool, reloadProgress: Float, reloading: Bool, switching: Float = 0,
                spin: Float = 0) {
        guard let view, let model, visible, deltaTime.isFinite, deltaTime > 0 else { return }
        let dt = min(deltaTime, 0.05)
        elapsed += dt
        ejection?.update(deltaTime: dt)
        let reducedMotion = UIAccessibility.isReduceMotionEnabled
        let camera = room.map { Transform(matrix: $0.cameraMatrix) } ?? view.cameraTransform
        if room != nil { anchor?.transform = camera }

        var targetSway = SIMD3<Float>.zero
        var targetRotation = SIMD3<Float>.zero
        if let previous = previousCamera, !reducedMotion {
            let turn = previous.rotation.inverse * camera.rotation
            let direction: Float = turn.real < 0 ? -1 : 1
            let angular = turn.imag * (direction * (1 / max(dt, 1 / 120)) * 0.018)
            let movement = camera.rotation.inverse.act(camera.translation - previous.translation)
            let linear = movement / max(dt, 1 / 120)
            targetSway = bounded(SIMD3(-angular.y - linear.x * 0.009,
                                       angular.x - linear.y * 0.009,
                                       -linear.z * 0.009), limit: 0.018)
            targetRotation = bounded(SIMD3(-angular.x * 5, -angular.y * 5, angular.y * 4), limit: 0.115)
        }
        previousCamera = camera
        sway += (targetSway - sway) * (1 - exp(-10 * dt))
        swayRotation += (targetRotation - swayRotation) * (1 - exp(-12 * dt))
        aimingAmount += ((aiming ? 1 : 0) - aimingAmount) * (1 - exp(-18 * dt))
        recoil *= exp(-21 * dt)
        actionAmount = max(0, actionAmount - dt / 0.095)
        sinceShot += dt
        barrels = (barrels + dt * 34 * spin).truncatingRemainder(dividingBy: 2 * .pi)
        switchingAmount = min(1, max(0, switching))

        let progress = reloading ? min(1, max(0, reloadProgress)) : 0
        motion = ReloadMotion(model.kind, progress: reloading && !reducedMotion ? progress : nil)
        reloadAmount = motion.lean
        if reloading {
            if !wasReloading { magazineDropped = false }
            if progress >= ReloadMotion.drop && !magazineDropped && !model.kind.loadsShells {
                // Cade dal punto in cui la mano lo lascia, non da dov'era nel fotogramma prima.
                applyPose()
                model.poseMagazine(offset: ReloadMotion.travel(model.kind))
                if !GamePreferences.shared.reduceEffects && !reducedMotion {
                    let worldPose = camera.matrix * model.root.transform.matrix * model.magazine.transformMatrix(relativeTo: model.root)
                    ejection?.dropMagazine(model.magazine, worldTransform: worldPose)
                }
                magazineDropped = true
            }
            if progress >= 0.87 { actionLocked = false }
        } else {
            if wasReloading { actionLocked = false }
            magazineDropped = false
        }
        wasReloading = reloading
        applyPose()
        // A shot remains visible for one or two rendered updates, including a
        // shot accepted during this update's fixed physics steps.
        if flashFrames > 0 { flashFrames -= 1 }
    }

    func disconnect() {
        assetTask?.cancel()
        assetTask = nil
        ejection?.disconnect()
        ejection = nil
        anchor?.removeFromParent()
        anchor = nil
        room = nil
        model = nil
        view = nil
        previousCamera = nil
        aimingAmount = 0
        sway = .zero
        swayRotation = .zero
        switchingAmount = 0
        elapsed = 0
        resetWeaponMotion()
    }

    private func resetWeaponMotion() {
        recoil = 0
        actionAmount = 0
        sinceShot = 9
        actionLocked = false
        flashFrames = 0
        reloadAmount = 0
        magazineDropped = false
        wasReloading = false
    }

    /// La corsa della pompa: indietro e avanti, coi due scatti che si sentono nello sparo.
    private var pump: Float { sin(.pi * min(1, max(0, (sinceShot - 0.30) / 0.30))) }

    private func poseLeftHand(_ kind: WeaponKind) {
        guard let leftHand else { return }
        guard let hand = motion.hand, let far = HandModel.place(kind, "magazine") else {
            leftHand.entity.isEnabled = false
            return
        }
        let near = HandModel.place(kind, "support") ?? far
        leftHand.entity.isEnabled = true
        leftHand.show(hand)
        leftHand.entity.orientation = simd_slerp(near.rotation, far.rotation, hand.reach)
        leftHand.entity.position = near.translation + (far.translation - near.translation) * hand.reach + hand.offset
        if kind == .sg12, let model { leftHand.entity.position.z += pump * model.profile.actionTravel * (1 - hand.reach) }
    }

    private func bounded(_ value: SIMD3<Float>, limit: Float) -> SIMD3<Float> {
        SIMD3(min(limit, max(-limit, value.x)), min(limit, max(-limit, value.y)), min(limit, max(-limit, value.z)))
    }

    private func applyPose() {
        guard let model else { return }
        let reducedMotion = UIAccessibility.isReduceMotionEnabled
        let long = model.profile.longGun
        let bullpup = model.kind == .pdw57
        var hip: SIMD3<Float> = bullpup ? [0.085, -0.080, -0.27] : long ? [0.084, -0.070, -0.33] : [0.070, -0.050, -0.33]
        // Chi ha le tacche alte si tiene piu' in basso, o dal fianco coprirebbe il centro dello schermo.
        if long { hip.y -= max(0, model.sightHeight - 0.065) }
        // Appesa sotto le mani: alla quota degli altri fucili si vedrebbero le mani e non le canne.
        if model.kind == .vx6 { hip = [0.150, -0.030, -0.47] }
        // La stanza virtuale inquadra il doppio della fotocamera: l'arma va tenuta piu' vicina
        // per occupare lo stesso spazio.
        if room != nil {
            let closer: SIMD3<Float> = long ? [1.1, 1.15, 0.8] : [1, 1, 0.62]
            hip *= closer
        }
        let ads = model.kind == .vx6 ? hip + [-0.05, 0.01, 0.02] : SIMD3<Float>(0, -model.sightHeight, long ? -0.43 : -0.46)
        // Ricaricando l'arma sale e si gira, o il caricatore resterebbe sotto lo schermo.
        let lift: SIMD3<Float> = bullpup ? [-0.055, 0.085, -0.17] : long ? [-0.03, 0.105, -0.09] : [-0.03, 0.115, -0.10]
        let aimStability = 1 - aimingAmount * 0.80
        let kick = recoil * (reducedMotion ? 0.22 : 1) * (model.upgrades.contains(.stock) ? 0.65 : 1)
        let idle = reducedMotion ? 0 : sin(elapsed * 2.4) * 0.0016 * aimStability
        model.root.position = hip + (ads - hip) * aimingAmount + sway * aimStability
            + lift * reloadAmount
            + SIMD3<Float>(0, idle - switchingAmount * 0.23, kick * 0.026 + switchingAmount * 0.06)
        // Le canne della minigun salgono verso il centro, sopra il corpo dell'arma.
        let rest: Float = model.kind == .vx6 ? 0.14 : (1 - aimingAmount) * 0.026
        let raise = rest + reloadAmount * (long && !bullpup ? 0.14 : 0.245)
        let pitch = simd_quatf(angle: swayRotation.x * aimStability + kick * 0.10 + raise - switchingAmount * 0.55,
                               axis: SIMD3(1, 0, 0))
        let turn: Float = (1 - aimingAmount) * (model.kind == .vx6 ? 0.035 : long ? 0.087 : 0.122) + reloadAmount * (long ? 0.42 : 0)
        let yaw = simd_quatf(angle: swayRotation.y * aimStability + turn,
                             axis: SIMD3(0, 1, 0))
        let roll = simd_quatf(angle: swayRotation.z * aimStability - reloadAmount * 0.49,
                              axis: SIMD3(0, 0, 1))
        model.root.orientation = yaw * pitch * roll
        model.poseMagazine(offset: motion.magazine)
        poseLeftHand(model.kind)
        // Solo chi ha un carrello o un otturatore resta aperto a vuoto.
        let open: Float = actionLocked && ![.sg12, .vx6, .sr8].contains(model.kind) ? 1 : 0
        let action = model.kind == .sg12 ? pump : model.kind == .sr8 ? max(actionAmount, pump) : max(open, actionAmount)
        model.poseAction(amount: action, triggerAmount: actionAmount, turn: model.kind == .vx6 ? barrels : 0)
        model.flash.isEnabled = flashFrames > 0
        if flashFrames > 0 {
            model.flash.scale = SIMD3(repeating: flashScale * (reducedMotion ? 0.6 : 1))
            model.flash.orientation = simd_quatf(angle: flashAngle, axis: SIMD3(0, 0, 1))
        }
    }
}

@MainActor
private struct WeaponProfile {
    let muzzle: SIMD3<Float>
    let magazine: SIMD3<Float>
    let trigger: SIMD3<Float>
    let ejection: SIMD3<Float>
    let width: Float
    let actionTravel: Float
    let sightHeight: Float
    let longGun: Bool
    let tint: UIColor
    let finish: UIColor

    init(_ kind: WeaponKind) {
        let white = UIColor(red: 1, green: 0.68, blue: 0.24, alpha: 1)
        let graphite = UIColor(red: 0.11, green: 0.14, blue: 0.16, alpha: 1)
        switch kind {
        case .p9:
            self = Self(muzzle: [0,0.004,-0.158], magazine: [0,-0.115,0.028], trigger: [0,-0.035,-0.030], ejection: [0.012,0.012,-0.050], width: 0.033, actionTravel: 0.030, sightHeight: 0.016, longGun: false, tint: white, finish: graphite)
        case .m45:
            self = Self(muzzle: [0,-0.012,-0.153], magazine: [0,-0.115,0.030], trigger: [0,-0.038,-0.026], ejection: [0.012,0.004,-0.040], width: 0.035, actionTravel: 0.036, sightHeight: 0.008, longGun: false, tint: white, finish: UIColor(white: 0.49, alpha: 1))
        case .smg9:
            self = Self(muzzle: [0,0.005,-0.300], magazine: [0,-0.030,-0.062], trigger: [0,-0.035,0.020], ejection: [0.022,0.030,-0.030], width: 0.051, actionTravel: 0.039, sightHeight: 0.087, longGun: true, tint: white, finish: graphite)
        case .pdw57:
            self = Self(muzzle: [0,-0.017,-0.293], magazine: [0,0.016,-0.062], trigger: [0,-0.030,-0.140], ejection: [0,-0.050,0.040], width: 0.064, actionTravel: 0.028, sightHeight: 0.092, longGun: true, tint: white, finish: graphite)
        case .ar556:
            self = Self(muzzle: [0,0.034,-0.420], magazine: [0,-0.030,-0.045], trigger: [0,-0.027,0.033], ejection: [0.022,0.040,-0.050], width: 0.055, actionTravel: 0.045, sightHeight: 0.097, longGun: true, tint: white, finish: graphite)
        case .ak762:
            self = Self(muzzle: [0,0.009,-0.528], magazine: [0,-0.030,-0.060], trigger: [0,-0.024,0.025], ejection: [0.022,0.028,-0.060], width: 0.055, actionTravel: 0.050, sightHeight: 0.055, longGun: true, tint: white, finish: UIColor(red: 0.28, green: 0.15, blue: 0.075, alpha: 1))
        case .lx1:
            self = Self(muzzle: [0,0,-0.152], magazine: [0,-0.115,0.040], trigger: [0,-0.029,-0.017], ejection: [0.020,0.012,-0.013], width: 0.059, actionTravel: 0.012, sightHeight: 0.023, longGun: false, tint: .cyan, finish: UIColor(white: 0.33, alpha: 1))
        case .lxc:
            self = Self(muzzle: [0,-0.016,-0.487], magazine: [0,-0.060,-0.080], trigger: [0,-0.027,0.048], ejection: [0.030,0,-0.030], width: 0.052, actionTravel: 0.018, sightHeight: 0.076, longGun: true, tint: .systemOrange, finish: UIColor(white: 0.41, alpha: 1))
        case .sg12:
            self = Self(muzzle: [0,0.008,-0.591], magazine: [0,-0.008,-0.115], trigger: [0,-0.020,0.033], ejection: [0.020,0.024,-0.060], width: 0.044, actionTravel: 0.085, sightHeight: 0.044, longGun: true, tint: white, finish: graphite)
        case .sr8:
            self = Self(muzzle: [0,0.028,-0.724], magazine: [0,-0.004,-0.086], trigger: [0,-0.030,-0.003], ejection: [0.026,0.030,-0.080], width: 0.052, actionTravel: 0.045, sightHeight: 0.112, longGun: true, tint: white, finish: graphite)
        case .mg5:
            self = Self(muzzle: [0,0.028,-0.643], magazine: [0,-0.060,-0.100], trigger: [0,-0.025,-0.018], ejection: [0.034,0.012,-0.060], width: 0.066, actionTravel: 0.04, sightHeight: 0.082, longGun: true, tint: white, finish: graphite)
        case .gl40:
            self = Self(muzzle: [0,0.058,-0.278], magazine: [0,0.048,-0.020], trigger: [0,-0.010,-0.003], ejection: [0.030,0.050,0], width: 0.055, actionTravel: 0.004, sightHeight: 0.1, longGun: true, tint: white, finish: graphite)
        case .tz9:
            self = Self(muzzle: [0,-0.050,-0.300], magazine: [0,-0.048,-0.127], trigger: [0,-0.080,0.020], ejection: [0.040,0,-0.100], width: 0.12, actionTravel: 0.006, sightHeight: 0.08, longGun: true, tint: .cyan, finish: graphite)
        case .vx6:
            self = Self(muzzle: [0,-0.169,-0.804], magazine: [0,-0.260,-0.110], trigger: [0,-0.040,0.042], ejection: [0.060,-0.200,-0.060], width: 0.12, actionTravel: 0, sightHeight: 0.1, longGun: true, tint: white, finish: graphite)
        }
    }

    private init(muzzle: SIMD3<Float>, magazine: SIMD3<Float>, trigger: SIMD3<Float>, ejection: SIMD3<Float>,
                 width: Float, actionTravel: Float, sightHeight: Float, longGun: Bool, tint: UIColor,
                 finish: UIColor) {
        self.muzzle = muzzle
        self.magazine = magazine
        self.trigger = trigger
        self.ejection = ejection
        self.width = width
        self.actionTravel = actionTravel
        self.sightHeight = sightHeight
        self.longGun = longGun
        self.tint = tint
        self.finish = finish
    }
}

@MainActor
private final class WeaponModel {
    private static let logger = Logger(subsystem: "it.vectorar.game", category: "WeaponAssets")
    private static var assets: [WeaponKind: Entity] = [:]
    private static var recent: [WeaponKind] = []
    let kind: WeaponKind
    let upgrades: Set<WeaponUpgrade>
    let profile: WeaponProfile
    let root = Entity()
    private let fallback = Entity()
    private var magazineRest = Transform()
    private var actionRest = Transform()
    private var triggerRest = Transform()
    private var action = Entity()
    private var trigger = Entity()
    private(set) var magazine = Entity()
    let flash = Entity()
    private let muzzleEmitter = Entity()
    private let smokeEmitter = Entity()
    private let muzzleTemplate: ParticleEmitterComponent
    private let smokeTemplate: ParticleEmitterComponent
    private(set) var muzzleOffset: SIMD3<Float>
    private(set) var ejectionOffset: SIMD3<Float>

    init(kind: WeaponKind, upgrades: Set<WeaponUpgrade>) {
        self.kind = kind
        self.upgrades = upgrades
        profile = WeaponProfile(kind)
        muzzleOffset = profile.muzzle
        ejectionOffset = profile.ejection
        sightHeight = profile.sightHeight
        muzzleTemplate = ParticleVisuals.sparks(color: profile.tint, size: 0.009, speed: 0.95, lifetime: 0.13)
        var smoke = ParticleEmitterComponent()
        smoke.emitterShape = .sphere
        smoke.emitterShapeSize = SIMD3(repeating: 0.009)
        smoke.birthDirection = .local
        smoke.emissionDirection = [0, 0.35, -1]
        smoke.particlesInheritTransform = false
        smoke.speed = 0.35
        smoke.speedVariation = 0.15
        smoke.isEmitting = false
        smoke.mainEmitter.birthRate = 0
        smoke.mainEmitter.size = 0.016
        smoke.mainEmitter.lifeSpan = 0.32
        smoke.mainEmitter.sizeMultiplierAtEndOfLifespan = 2.5
        smoke.mainEmitter.color = .evolving(start: .single(UIColor(white: 0.57, alpha: 0.45)), end: .single(.clear))
        smokeTemplate = smoke
        root.name = kind.rawValue + "Weapon"
        root.addChild(fallback)
        // Si vede solo se il modello vero non si carica: un lampo di scatole sarebbe peggio di niente.
        fallback.isEnabled = false
        makeFallback()
        makeFlash()
    }

    func showFallback() { fallback.isEnabled = true }

    /// Prepara un'arma prima che serva: all'acquisto deve comparire subito.
    static func preload(_ kind: WeaponKind) async {
        guard let asset = await load(kind: kind) else { return }
        await WeaponSkin.apply(ProfileStore.shared.profile.paint(kind), to: asset, kind: kind)
    }

    static func load(kind: WeaponKind) async -> Entity? {
        recent.removeAll { $0 == kind }
        recent.append(kind)
        // Ogni arma porta decine di megabyte di texture: restano pronte solo le ultime usate.
        while recent.count > 3 { assets[recent.removeFirst()] = nil }
        if let template = assets[kind] { return template.clone(recursive: true) }
        let name = kind.configuration.model
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Weapons")
                ?? Bundle.main.url(forResource: name, withExtension: "usdz") else {
            logger.error("Missing model: \(name, privacy: .public)")
            return nil
        }
        do {
            let template = try await Entity(contentsOf: url)
            guard !Task.isCancelled else { return nil }
            if recent.contains(kind) { assets[kind] = template }
            return template.clone(recursive: true)
        } catch {
            if !Task.isCancelled { logger.error("Could not load weapon \(name, privacy: .public): \(error.localizedDescription, privacy: .public)") }
            return nil
        }
    }

    func install(asset: Entity, paint: WeaponPaint) -> Bool {
        guard asset.findEntity(named: "Body") != nil,
              let magazine = asset.findEntity(named: "Magazine"),
              let trigger = asset.findEntity(named: "Trigger"),
              let action = asset.findEntity(named: "Slide") ?? asset.findEntity(named: "Bolt") else {
            Self.logger.error("Incomplete animated hierarchy: \(self.kind.rawValue, privacy: .public)")
            return false
        }
        root.addChild(asset)
        fallback.removeFromParent()
        #if targetEnvironment(simulator)
        asset.name = "weaponAsset"
        SimulatorProjection.weapon = WeaponSilhouette(kind: kind, asset: asset, paint: paint)
        #endif
        // I pezzi sono tutti nel modello: restano solo quelli comprati.
        for (upgrade, name) in [(WeaponUpgrade.sight, "AddSight"), (.stock, "AddStock"),
                                (.extendedMagazine, "AddExtended"), (.quickMagazine, "AddQuick")] {
            guard let part = asset.findEntity(named: name) else { continue }
            guard upgrades.contains(upgrade) else { part.removeFromParent(); continue }
            // Serbatoi e cartuccere stanno sull'arma: coi colpi in mano non si muovono.
            let still = kind == .sg12 || upgrade == .extendedMagazine && [.gl40, .sr8].contains(kind)
            if (upgrade == .extendedMagazine || upgrade == .quickMagazine) && !still {
                part.setParent(magazine, preservingWorldTransform: true)
            } else if upgrade == .sight && !profile.longGun {
                // Sulle pistole il punto rosso e' avvitato al carrello, e arretra con lui.
                part.setParent(action, preservingWorldTransform: true)
            }
        }
        // Le tacche aggiunte starebbero proprio davanti al punto rosso.
        if upgrades.contains(.sight) { asset.findEntity(named: "Irons")?.removeFromParent() }
        if let mark = asset.findEntity(named: upgrades.contains(.sight) ? "RedDot" : "Sight") {
            sightHeight = mark.position(relativeTo: root).y
        }
        self.magazine = magazine
        self.trigger = trigger
        self.action = action
        magazineRest = magazine.transform
        actionRest = action.transform
        triggerRest = trigger.transform
        // Empty marker Xforms are optional in imported USD hierarchies. Numeric
        // fallbacks correspond to the same authored meter-scale coordinates.
        if let muzzle = asset.findEntity(named: "Muzzle") { muzzleOffset = muzzle.position(relativeTo: root) }
        if let ejection = asset.findEntity(named: "Ejection") { ejectionOffset = ejection.position(relativeTo: root) }
        flash.position = muzzleOffset
        muzzleEmitter.position = muzzleOffset
        smokeEmitter.position = muzzleOffset
        return true
    }

    /// Assente: il caricatore e' gia' caduto e quello nuovo non e' ancora arrivato.
    func poseMagazine(offset: SIMD3<Float>?) {
        magazine.isEnabled = offset != nil
        if let offset { magazine.position = magazineRest.translation + offset }
    }

    /// Altezza dell'occhio mirando: tacche o punto rosso, dove li segna il modello.
    private(set) var sightHeight: Float

    func poseAction(amount: Float, triggerAmount: Float, turn: Float = 0) {
        if turn != 0 { action.orientation = simd_quatf(angle: turn, axis: [0, 0, 1]) * actionRest.rotation }
        action.position = actionRest.translation + SIMD3(0, 0, profile.actionTravel * amount)
        trigger.orientation = triggerRest.rotation * simd_quatf(angle: triggerAmount * 0.22, axis: [1, 0, 0])
    }

    private func makeFallback() {
        let shell = SimpleMaterial(color: profile.finish, roughness: 0.35, isMetallic: true)
        let graphite = SimpleMaterial(color: UIColor(white: 0.075, alpha: 1), roughness: 0.65, isMetallic: false)
        let alloy = SimpleMaterial(color: UIColor(white: 0.48, alpha: 1), roughness: 0.31, isMetallic: true)
        let grip = SimpleMaterial(color: UIColor(white: 0.045, alpha: 1), roughness: 0.85, isMetallic: false)
        let glow = UnlitMaterial(color: profile.tint)
        let width = profile.width
        let front = profile.muzzle.z
        let laser = kind.configuration.round == .beam
        func box(_ size: SIMD3<Float>, _ center: SIMD3<Float>, _ material: any Material, parent: Entity,
                 corner: Float = 0.003, pitch: Float = 0) {
            let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: corner), materials: [material])
            entity.position = center
            entity.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0])
            parent.addChild(entity)
        }
        func cylinder(_ radius: Float, _ length: Float, center: SIMD3<Float>, material: any Material) {
            let entity = ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [material])
            entity.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            entity.position = center
            fallback.addChild(entity)
        }
        box([width, 0.042, 0.145], [0, -0.005, -0.006], graphite, parent: fallback, corner: 0.007)
        fallback.addChild(action)
        if profile.longGun {
            box([width * 0.95, 0.032, 0.145], [0, 0.022, -0.016], shell, parent: fallback)
            box([0.008, 0.012, 0.038], [width * 0.50, 0.015, -0.012], alloy, parent: action)
            box([width * 0.90, 0.041, 0.11], [0, 0.006, front + 0.13], shell, parent: fallback, corner: 0.008)
            box([width * 0.71, 0.075, 0.10], [0, -0.008, 0.14], graphite, parent: fallback, corner: 0.009, pitch: -0.12)
        } else {
            box([width, 0.035, abs(front) * 0.80 + 0.035], [0, 0.021, front * 0.39], shell, parent: action, corner: 0.006)
            for i in 0..<5 {
                box([width + 0.001, 0.012, 0.002], [0, 0.025, 0.010 + Float(i) * 0.005], graphite, parent: action, corner: 0.0007)
            }
        }
        let gripZ: Float = profile.longGun && kind != .pdw57 ? 0.060 : profile.trigger.z + 0.035
        box([width * 0.66, 0.082, 0.039], [0, -0.059, gripZ], grip, parent: fallback, corner: 0.008, pitch: -0.20)
        for i in 0..<4 {
            box([width * 0.69, 0.003, 0.032], [0, -0.045 - Float(i) * 0.010, gripZ + Float(i) * 0.002], graphite, parent: fallback, corner: 0.0007)
        }
        box([0.012, 0.008, 0.046], [0, -0.054, profile.trigger.z - 0.004], graphite, parent: fallback)
        box([0.012, 0.031, 0.008], [0, -0.039, profile.trigger.z - 0.027], graphite, parent: fallback)
        fallback.addChild(trigger)
        trigger.position = profile.trigger
        box([0.007, 0.025, 0.007], [0, -0.012, 0], alloy, parent: trigger, corner: 0.002, pitch: 0.2)
        fallback.addChild(magazine)
        magazine.position = profile.magazine
        if kind == .pdw57 {
            box([width * 0.80, 0.025, 0.19], .zero, graphite, parent: magazine, corner: 0.005)
        } else if profile.longGun {
            box([width * 0.60, 0.105, 0.045], [0, -0.052, -0.012], graphite, parent: magazine, corner: 0.006, pitch: 0.20)
            box([width * 0.68, 0.008, 0.050], [0, -0.105, -0.023], shell, parent: magazine)
        } else {
            box([width * 0.69, 0.061, 0.033], [0, 0.030, -0.007], alloy, parent: magazine, corner: 0.003)
            box([width * 0.92, 0.011, 0.043], .zero, graphite, parent: magazine)
        }
        cylinder(laser ? 0.019 : 0.011, max(0.026, abs(front) - 0.069), center: [0, profile.muzzle.y, front * 0.5 - 0.027], material: alloy)
        cylinder(laser ? 0.027 : 0.014, 0.020, center: [0, profile.muzzle.y, front + 0.012], material: shell)
        cylinder(laser ? 0.015 : 0.006, 0.003, center: [0, profile.muzzle.y, front + 0.001], material: laser ? glow : graphite)
        for side in [-1, 1] as [Float] {
            box([0.008, 0.018, 0.016], [side * 0.012, profile.sightHeight - 0.007, 0.050], graphite, parent: fallback)
            if laser { box([0.004, 0.007, 0.085], [side * width * 0.52, 0.012, -0.050], glow, parent: fallback) }
        }
        box([0.006, 0.016, 0.012], [0, profile.sightHeight - 0.007, front + 0.032], graphite, parent: fallback)
        magazineRest = magazine.transform
        actionRest = action.transform
        triggerRest = trigger.transform
    }

    private func makeFlash() {
        root.addChild(flash)
        root.addChild(muzzleEmitter)
        root.addChild(smokeEmitter)
        flash.position = muzzleOffset
        muzzleEmitter.position = muzzleOffset
        smokeEmitter.position = muzzleOffset
        let laser = kind.configuration.round == .beam
        var halo = UnlitMaterial(color: profile.tint)
        halo.blending = .transparent(opacity: .init(floatLiteral: 0.32))
        let core = ModelEntity(mesh: .generateSphere(radius: 0.010), materials: [UnlitMaterial(color: .white)])
        core.scale = SIMD3(1, 1, laser ? 3.2 : 2.1)
        core.position.z = -0.012
        flash.addChild(core)
        let flare = ModelEntity(mesh: .generateSphere(radius: 0.020), materials: [halo])
        flare.scale = SIMD3(1, 1, laser ? 3.4 : 2.1)
        flare.position.z = -0.025
        flash.addChild(flare)
        for index in 0..<4 {
            let angle = Float(index) * .pi / 4
            let spike = ModelEntity(mesh: .generateBox(size: [0.003, 0.047, 0.006], cornerRadius: 0.001), materials: [halo])
            spike.orientation = simd_quatf(angle: angle, axis: [0, 0, 1])
            spike.position.z = -0.006
            flash.addChild(spike)
        }
        flash.isEnabled = false
    }

    func emitMuzzleParticles(count: Int, smoke: Bool) {
        ParticleVisuals.burst(muzzleTemplate, count: count, on: muzzleEmitter)
        if smoke { ParticleVisuals.burst(smokeTemplate, count: min(3, count), on: smokeEmitter) }
    }

    func clearMuzzleParticles() {
        muzzleEmitter.components.remove(ParticleEmitterComponent.self)
        smokeEmitter.components.remove(ParticleEmitterComponent.self)
    }
}

#if targetEnvironment(simulator)
/// Triangoli alleggeriti dell'arma, per le schermate di controllo: li' RealityKit non disegna.
@MainActor
final class WeaponSilhouette {
    private var parts: [(entity: Entity, points: [SIMD3<Float>], colors: [SIMD3<Float>])] = []

    init?(kind: WeaponKind, asset: Entity, paint: WeaponPaint) {
        let name = kind.rawValue + "_simulator"
        guard let url = Bundle.main.url(forResource: name, withExtension: "bin", subdirectory: "Weapons")
                ?? Bundle.main.url(forResource: name, withExtension: "bin"), let data = try? Data(contentsOf: url) else { return nil }
        let film = WeaponSkin.file("pattern_\(paint.rawValue)", "jpg").flatMap { PaintFilm($0, width: 256) }
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset + 20 <= raw.count {
                let label = String(decoding: raw[offset..<(offset + 16)].prefix { $0 != 0 }, as: UTF8.self)
                let count = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset + 16, as: UInt32.self)))
                offset += 20
                guard offset + count * 48 <= raw.count else { return }
                func vector(_ at: Int) -> SIMD3<Float> {
                    [raw.loadUnaligned(fromByteOffset: at, as: Float.self), raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                     raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self)]
                }
                var points: [SIMD3<Float>] = [], colors: [SIMD3<Float>] = []
                for face in 0..<count {
                    for corner in 0..<4 {
                        let value = vector(offset + face * 48 + corner * 12)
                        if corner < 3 { points.append(value) } else { colors.append(value) }
                    }
                }
                offset += count * 48
                // Le facce verniciabili hanno il rosso alzato di 8 da paint_maps.py.
                for face in colors.indices where colors[face].x >= 8 {
                    colors[face].x -= 8
                    guard let film else { continue }
                    let light = min(1.4, 0.6 + (colors[face].x + colors[face].y + colors[face].z) / 2)
                    let place = points[face * 3] / 0.56
                    colors[face] = simd_min(film.tone(place.z, (abs(place.x) - place.y) * 2) * light, SIMD3(repeating: 1))
                }
                if let entity = asset.findEntity(named: label) { parts.append((entity, points, colors)) }
            }
        }
    }

    var projectedFaces: [(points: [SIMD3<Float>], color: SIMD3<Float>)] {
        var faces: [(points: [SIMD3<Float>], color: SIMD3<Float>)] = []
        for part in parts where part.entity.scene != nil && part.entity.isEnabledInHierarchy {
            let pose = part.entity.transformMatrix(relativeTo: nil)
            let world = part.points.map { point -> SIMD3<Float> in
                let p = pose * SIMD4<Float>(point, 1)
                return [p.x, p.y, p.z]
            }
            for index in part.colors.indices { faces.append((Array(world[(index * 3)..<(index * 3 + 3)]), part.colors[index])) }
        }
        return faces
    }
}
#endif
