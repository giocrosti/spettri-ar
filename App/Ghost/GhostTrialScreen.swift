import RealityKit
import SwiftUI
import VectorARCore

private struct GhostCameraView: UIViewRepresentable {
    let trial: GhostTrial

    func makeCoordinator() -> GhostTrial { trial }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: !trial.virtual && ScanCapabilities().supported ? .ar : .nonAR,
                          automaticallyConfigureSession: false)
        // Passate a schermo intero che qui non si notano, e scaldano il telefono.
        view.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableHDR,
                                      .disableGroundingShadows, .disablePersonOcclusion, .disableFaceMesh])
        // Il collegamento aggiorna lo stato pubblicato: va fatto dopo la costruzione della vista.
        Task { @MainActor [weak view] in
            if let view { trial.connect(view) }
        }
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: GhostTrial) { coordinator.disconnect() }
}

struct GhostTrialScreen: View {
    @StateObject private var trial: GhostTrial
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var firing = false
    @State private var confirmReset = false
    @State private var confirmSave = false
    @State private var naming = false
    @State private var name = ""
    @State private var aimPress: (start: Date, wasAiming: Bool)?
    @State private var slapFlash = 0.0
    @State private var hitFlash = 0.0
    private let ice = Color(red: 0.72, green: 0.90, blue: 1)

    init(virtual: Bool, saved: HouseInfo? = nil, tasting: WeaponKind? = nil) {
        _trial = StateObject(wrappedValue: GhostTrial(virtual: virtual, saved: saved, tasting: tasting))
    }

    private var state: GhostTrialState { trial.state }

    var body: some View {
        ZStack {
            // L'ingrandimento e' dell'immagine gia' disegnata, attorno al centro: la mira non cambia.
            GhostCameraView(trial: trial).scaleEffect(state.scoped ? 2.2 : 1).ignoresSafeArea()
            DarkOverlay(feed: trial.dark).scaleEffect(state.scoped ? 2.2 : 1).ignoresSafeArea().allowsHitTesting(false)
            if state.scoped { scope.ignoresSafeArea().allowsHitTesting(false) }
            blood.opacity(state.stage == .playing && state.health <= 50 ? 0.35 : 0).ignoresSafeArea().allowsHitTesting(false)
            // Sempre presente: messo dietro un `if` non comparirebbe mai, perche' uno e zero arrivano nello stesso aggiornamento.
            hurt.opacity(slapFlash).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(slapFlash == 0)
            if [.firstEdge, .secondEdge, .crate, .editing, .playing].contains(state.stage) && state.panel == nil { reticle.ignoresSafeArea().allowsHitTesting(false) }
            if let bearing = state.bearing { direction(bearing).allowsHitTesting(false) }
            VStack {
                top
                Spacer()
                controls
            }.padding(16)
            switch state.panel {
            case .shop: ArmoryView(trial: trial, shop: true)
            case .backpack: ArmoryView(trial: trial, shop: false)
            case .paused: pauseMenu
            case nil: EmptyView()
            }
        }
        .foregroundStyle(.white)
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden()
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { trial.resume() } else { trial.pause() }
        }
        .onChange(of: state.slapSequence) { _, _ in
            slapFlash = 1
            #if DEBUG
            // Un secondo e' meno di quanto ci mette la prova automatica a fotografarlo.
            if ProcessInfo.processInfo.arguments.contains("-HurtStays") { return }
            #endif
            withAnimation(.easeIn(duration: 1)) { slapFlash = 0 }
        }
        .onChange(of: state.hitSequence) { _, _ in
            hitFlash = 1
            withAnimation(.easeOut(duration: state.hitWasKill ? 0.5 : 0.28)) { hitFlash = 0 }
        }
    }

    private var blood: some View {
        RadialGradient(colors: [.clear, .red.opacity(0.75)], center: .center, startRadius: 90, endRadius: 460)
    }

    /// Il danno appena preso: arco attorno al mirino e rosso ai bordi, solo dal lato di chi ha colpito.
    private var hurt: some View {
        let turn = Angle.radians(state.hurtAngle)
        return ZStack {
            blood.mask {
                AngularGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.07), .init(color: .clear, location: 0.2),
                                        .init(color: .clear, location: 0.8), .init(color: .white, location: 0.93), .init(color: .white, location: 1)],
                                center: .center, angle: turn - .degrees(90))
            }
            Circle().trim(from: 0.66, to: 0.84).stroke(Color.red, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .frame(width: 168, height: 168).rotationEffect(turn).shadow(color: .black, radius: 3)
        }
        .accessibilityElement().accessibilityLabel(tr("Colpito", "Hit")).accessibilityIdentifier("ghost.hurt")
        // Vuoto quando non si vede: la prova automatica trova anche quello che e' trasparente.
        .accessibilityValue(slapFlash > 0 ? "\(Int(turn.degrees.rounded()))°" : "")
    }

    private var top: some View {
        HStack(alignment: .top) {
            if state.stage == .playing { MiniMap(feed: trial.map) }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }.accessibilityLabel(tr("Esci", "Exit")).accessibilityIdentifier("ghost.exit")
            if state.stage == .playing {
                corner("pause.fill", tr("Pausa", "Pause"), id: "ghost.pause") { trial.show(.paused) }
                if trial.tasting == nil {
                    corner("backpack.fill", tr("Zaino", "Backpack"), id: "ghost.backpack") { trial.show(.backpack) }
                }
            }
            Spacer()
            Text(state.tracking || state.stage == .relocating ? state.message : tr("Posizione persa. Muovi piano il telefono e inquadra la stanza.", "Tracking lost. Move the phone slowly and point it at the room."))
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("ghost.message")
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 12) {
                    BoneTag(amount: state.money, size: 17).foregroundStyle(.yellow)
                        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Ossa", "Bones"))
                        .accessibilityIdentifier("ghost.money").accessibilityValue("\(state.money)")
                    Label("\(state.health)", systemImage: "heart.fill")
                        .foregroundStyle(state.health <= 50 ? Color.red : Color.white)
                }
                HStack(spacing: 12) {
                    Text(state.tasteLeft.map { tr("Prova · \($0) s", "Trial · \($0) s") } ?? (state.countdown == nil ? tr("Ondata \(state.wave) · restano \(state.remaining)", "Wave \(state.wave) · \(state.remaining) left") : tr("Ondata \(state.wave)", "Wave \(state.wave)")))
                        .foregroundStyle(.white.opacity(0.85))
                        .accessibilityIdentifier("ghost.wave")
                    Label("\(state.kills)", systemImage: "scope").foregroundStyle(ice)
                        // Un elemento solo: icona e testo di Label erediterebbero entrambi l'identificatore.
                        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Fantasmi eliminati", "Ghosts banished"))
                        .accessibilityIdentifier("ghost.kills").accessibilityValue("\(state.kills)")
                }.font(.subheadline.weight(.semibold).monospacedDigit())
            }
            .font(.headline.monospacedDigit()).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            .opacity([.playing, .lost].contains(state.stage) ? 1 : 0)
        }
    }

    private func corner(_ icon: String, _ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.headline).frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle())
        }.accessibilityLabel(title).accessibilityIdentifier(id)
    }

    private var pauseMenu: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(tr("PAUSA", "PAUSED")).font(.system(size: 34, weight: .black, design: .serif))
                Text(tr("Ondata \(state.wave) · \(state.kills) fantasmi · \(state.money) ossa", "Wave \(state.wave) · \(state.kills) ghosts · \(state.money) bones"))
                    .font(.headline.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 14) {
                    action(tr("Riprendi", "Resume"), "play.fill", id: "pause.resume") { trial.closePanel() }
                    if trial.tasting == nil { action(tr("Zaino", "Backpack"), "backpack.fill", id: "pause.backpack", quiet: true) { trial.show(.backpack) } }
                    action(tr("Esci", "Exit"), "xmark", id: "pause.exit", quiet: true) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var controls: some View {
        switch state.stage {
        case .unavailable:
            EmptyView()
        case .relocating:
            action(tr("Mappa da capo", "Map again"), "arrow.counterclockwise", id: "ghost.over", quiet: true) { trial.startOver() }
        case .preparing:
            ProgressView().controlSize(.large).tint(.white).padding(20).background(.black.opacity(0.6), in: Circle())
        case .scanning:
            HStack {
                if !trial.virtual && state.area > 0 {
                    Label("\(state.area) m²", systemImage: "square.dashed").font(.headline.monospacedDigit())
                        .padding(.horizontal, 16).padding(.vertical, 14).background(.black.opacity(0.6), in: Capsule())
                        .accessibilityIdentifier("ghost.area")
                }
                if state.gates > 0 {
                    action(tr("Mappa finita", "Map done"), "checkmark", id: "ghost.mapped") { trial.finishScan() }
                } else {
                    action(tr("Scegli l’ingresso", "Pick the entrance"), "door.left.hand.open", id: "ghost.choose") { trial.addGate() }
                        .disabled(!state.canChoose).opacity(state.canChoose ? 1 : 0.45)
                }
                if trial.virtual {
                    action(tr("Usa stanza di prova", "Use the sample room"), "sparkles", id: "ghost.sample") { trial.useSampleLayout() }
                }
            }
        case .firstEdge, .secondEdge:
            HStack(spacing: 14) {
                Picker(tr("Tipo di ingresso", "Entrance type"), selection: $trial.gateKind) {
                    Text(tr("Porta", "Door")).tag(GhostGate.Kind.door)
                    Text(tr("Finestra", "Window")).tag(GhostGate.Kind.window)
                }.pickerStyle(.segmented).frame(width: 190)
                action(state.stage == .firstEdge ? tr("Segna sinistro", "Mark left") : tr("Segna destro", "Mark right"), "mappin", id: "ghost.mark") { trial.markEdge() }
                action(tr("Annulla", "Cancel"), "xmark", id: "ghost.cancel", quiet: true) { trial.cancelPlacement() }
            }
        case .crate:
            HStack(spacing: 14) {
                action(tr("Posa la cassa", "Place the crate"), "shippingbox.fill", id: "ghost.place") { trial.placeCrate() }
                action(tr("Annulla", "Cancel"), "xmark", id: "ghost.cancel", quiet: true) { trial.cancelPlacement() }
            }
        case .editing:
            // A sinistra e stretto: al centro resta in vista il vano che si sta cambiando.
            HStack(alignment: .bottom) {
                LayoutEditor(layout: state.layout, selected: state.selected,
                             select: { trial.select($0) }, replace: { trial.replaceGate($0, with: $1) },
                             removeGate: { trial.removeGate($0) }, removeCrate: { trial.removeCrate($0) },
                             aim: { trial.aimEdge($0, top: $1) })
                    .frame(width: 310, height: 250)
                    .padding(8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                Spacer()
                action(tr("Fatto", "Done"), "checkmark", id: "ghost.done") { trial.finishEditing() }
            }
        case .ready:
            VStack(spacing: 10) { setup; startRow(tr("Inizia", "Start"), id: "ghost.start") }
        case .playing:
            VStack(alignment: .leading, spacing: 12) {
                // Di lato: al centro coprirebbe chi si sta mirando.
                VStack(alignment: .leading, spacing: 8) {
                    if let seconds = state.countdown {
                        action(tr("Ondata \(state.wave + 1) tra \(seconds) s", "Wave \(state.wave + 1) in \(seconds) s"), "forward.fill", id: "ghost.next", quiet: true) { trial.skipPause() }
                    }
                    // La cassa sta sotto: il conto alla rovescia sparisce da solo, e se stesse li' il pulsante
                    // scivolerebbe via proprio mentre lo si tocca.
                    if state.nearCrate {
                        action(tr("Apri la cassa", "Open the crate"), "shippingbox.fill", id: "ghost.shop") { trial.openShop() }
                    }
                }
                HStack(alignment: .bottom) {
                    aimButton
                    round("arrow.clockwise", tr("Ricarica", "Reload"), id: "ghost.reload") { trial.reload() }
                    if state.owned.count > 1 {
                        round("arrow.left.arrow.right", tr("Cambia arma", "Switch weapon"), id: "ghost.switch") { trial.switchWeapon() }
                    }
                    Spacer()
                    ammunition
                    Spacer()
                    fireButton
                }
            }
        case .lost where trial.tasting != nil:
            HStack(spacing: 14) {
                action(tr("Torna all’armeria", "Back to the armory"), "chevron.left", id: "taste.back") { dismiss() }
                action(tr("Prova ancora", "Try it again"), "arrow.counterclockwise", id: "taste.again", quiet: true) { trial.start() }
            }
        case .lost:
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    if state.record { Label(tr("Nuovo record!", "New record!"), systemImage: "trophy.fill").foregroundStyle(.yellow) }
                    Text(tr("Ondata \(state.wave) · \(state.kills) fantasmi", "Wave \(state.wave) · \(state.kills) ghosts"))
                    HStack(spacing: 5) { Text("+"); SoulTag(amount: state.souls, size: 22) }
                        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Anime", "Souls"))
                        .accessibilityValue("\(state.souls)").accessibilityIdentifier("ghost.souls")
                }
                .font(.title3.weight(.bold).monospacedDigit()).padding(.horizontal, 22).padding(.vertical, 12)
                .background(.black.opacity(0.7), in: Capsule())
                #if SVILUPPO
                Text(state.report).font(.caption.monospacedDigit()).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule()).accessibilityIdentifier("ghost.report")
                #endif
                setup
                startRow(tr("Riprova", "Try again"), id: "ghost.again")
            }
        }
    }

    private var setup: some View {
        HStack {
            action(tr("Ingresso \(state.gates)/\(GhostTrial.maxGates)", "Entrance \(state.gates)/\(GhostTrial.maxGates)"), "plus", id: "ghost.gate", quiet: true) { trial.addGate() }
                .disabled(state.gates >= GhostTrial.maxGates).opacity(state.gates < GhostTrial.maxGates ? 1 : 0.45)
                .accessibilityLabel(tr("Aggiungi ingresso", "Add entrance"))
            action(tr("Cassa \(state.crates)/\(GhostTrial.maxCrates)", "Crate \(state.crates)/\(GhostTrial.maxCrates)"), "shippingbox", id: "ghost.crate", quiet: true) { trial.addCrate() }
                .disabled(state.crates >= GhostTrial.maxCrates).opacity(state.crates < GhostTrial.maxCrates ? 1 : 0.45)
                .accessibilityLabel(tr("Aggiungi cassa", "Add crate"))
            action(tr("Modifica", "Edit"), "slider.horizontal.3", id: "ghost.edit", quiet: true) { trial.edit() }
                .accessibilityLabel(tr("Modifica ingressi e casse", "Edit entrances and crates"))
            action(tr("Azzera", "Reset"), "trash", id: "ghost.reset", quiet: true) { confirmReset = true }
                // Solo il cestino: con cinque scritte la fila non starebbe sullo schermo.
                .labelStyle(.iconOnly)
            if state.frozen {
                action(tr("Amplia", "Expand"), "plus.viewfinder", id: "ghost.expand", quiet: true) { trial.expandMap() }
                    .accessibilityLabel(tr("Aggiungi stanze alla mappa", "Add rooms to the map"))
            }
        }
        .confirmationDialog(tr("Togliere tutti gli ingressi e le casse?", "Remove all entrances and crates?"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(tr("Togli tutto", "Remove all"), role: .destructive) { trial.resetLayout() }
            Button(tr("Annulla", "Cancel"), role: .cancel) {}
        }
    }

    private func startRow(_ title: String, id: String) -> some View {
        HStack {
            levelPicker
            if !trial.virtual && !state.houseSaved {
                action(tr("Salva mappa", "Save map"), "square.and.arrow.down", id: "ghost.save", quiet: true) {
                    if state.mapName == nil { askName() } else { confirmSave = true }
                }
                .confirmationDialog(tr("Come salvo la mappa ampliata?", "How should I save the expanded map?"), isPresented: $confirmSave, titleVisibility: .visible) {
                    Button(tr("Aggiorna “\(state.mapName ?? "")”", "Update “\(state.mapName ?? "")”")) { trial.saveHouse() }
                    Button(tr("Salva come nuova", "Save as new")) { askName() }
                    Button(tr("Annulla", "Cancel"), role: .cancel) {}
                }
                .alert(tr("Nome della mappa", "Map name"), isPresented: $naming) {
                    TextField(tr("Nome", "Name"), text: $name)
                    Button(tr("Annulla", "Cancel"), role: .cancel) {}
                    Button(tr("Salva", "Save")) { trial.saveHouse(as: name) }
                }
            }
            action(title, "moon.stars.fill", id: id) { trial.start() }
        }
    }

    private func askName() {
        name = HouseRecord.freeName()
        naming = true
    }

    private var ammunition: some View {
        VStack(spacing: 2) {
            Text(state.weapon.label).font(.caption.weight(.semibold)).foregroundStyle(ice)
                .accessibilityIdentifier("ghost.weapon")
            Text(state.reload > 0 ? tr("Ricarica…", "Reloading…") : state.charge > 0 ? tr("Carica \(Int(state.charge * 100))%", "Charge \(Int(state.charge * 100))%")
                : "\(state.ammo) / \(state.reserve.map(String.init) ?? "∞")")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(state.ammo == 0 && state.reserve == 0 ? Color.red : Color.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    private func round(_ icon: String, _ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.title2.weight(.bold)).frame(width: 64, height: 64)
                .background(.black.opacity(0.6), in: Circle())
        }.accessibilityLabel(title).accessibilityIdentifier(id)
    }

    private var levelPicker: some View {
        Menu {
            Picker(tr("Difficoltà", "Difficulty"), selection: $trial.level) {
                ForEach(GhostLevel.allCases, id: \.self) { level in Text(level.title).tag(level) }
            }
        } label: {
            Label(trial.level.title, systemImage: "flame.fill").font(.headline).lineLimit(1).fixedSize()
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(.black.opacity(0.6), in: Capsule())
        }
        .accessibilityLabel(tr("Difficoltà", "Difficulty")).accessibilityValue(trial.level.title)
        .accessibilityIdentifier("ghost.level")
    }

    /// Tenendo premuto si mira finche' non si lascia; un tocco breve blocca la mira.
    private var aimButton: some View {
        VStack(spacing: 3) {
            Image(systemName: "viewfinder").font(.system(size: 24, weight: .semibold))
            Text(tr("MIRA", "AIM")).font(.system(size: 11, weight: .heavy))
        }
        .frame(width: 80, height: 80)
        .background(.black.opacity(0.6), in: Circle())
        .overlay(Circle().strokeBorder(state.aiming ? ice : .white.opacity(0.4), lineWidth: state.aiming ? 3 : 2))
        .foregroundStyle(state.aiming ? ice : .white)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard aimPress == nil else { return }
                aimPress = (Date(), state.aiming)
                trial.setAiming(true)
            }
            .onEnded { _ in
                guard let press = aimPress else { return }
                aimPress = nil
                if press.wasAiming || Date().timeIntervalSince(press.start) > 0.3 { trial.setAiming(false) }
            })
        // A fine partita il pulsante sparisce sotto il dito, senza onEnded.
        .onDisappear { aimPress = nil }
        .accessibilityElement().accessibilityLabel(tr("Mira", "Aim")).accessibilityAddTraits(.isButton)
        .accessibilityValue(state.aiming ? tr("attiva", "on") : tr("spenta", "off")).accessibilityIdentifier("ghost.aim")
        .accessibilityAction { trial.setAiming(!state.aiming) }
    }

    /// Spara al contatto del dito, non al rilascio; tenendo premuto va a raffica chi ce l'ha.
    private var fireButton: some View {
        Image(systemName: "scope").font(.system(size: 38, weight: .semibold)).frame(width: 92, height: 92)
            .background((firing ? Color.red : .black).opacity(0.6), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 2))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !firing { firing = true; trial.setTrigger(true) } }
                .onEnded { _ in firing = false; trial.setTrigger(false) })
            .onDisappear { firing = false; trial.setTrigger(false) }
            .accessibilityElement().accessibilityLabel(tr("Spara", "Fire")).accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("ghost.fire").accessibilityValue("\(state.ammo)")
            .accessibilityAction { trial.setTrigger(true); trial.setTrigger(false) }
    }

    private func action(_ title: String, _ icon: String, id: String, quiet: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon).font(.headline).padding(.horizontal, 20).padding(.vertical, 14)
                .foregroundStyle(quiet ? Color.white : Color.black)
                .background(quiet ? Color.black.opacity(0.6) : ice, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    /// L'ottica: nero attorno, croce sottile al centro.
    private var scope: some View {
        GeometryReader { box in
            let radius = box.size.height * 0.46
            ZStack {
                Rectangle().fill(.black).mask {
                    ZStack {
                        Rectangle()
                        Circle().frame(width: radius * 2, height: radius * 2).blendMode(.destinationOut)
                    }.compositingGroup()
                }
                Circle().stroke(.black, lineWidth: 5).blur(radius: 3).frame(width: radius * 2, height: radius * 2)
                ForEach(0..<4) { index in
                    Rectangle().fill(.black.opacity(0.85)).frame(width: 1.5, height: radius - 26)
                        .offset(y: -(radius + 26) / 2).rotationEffect(.degrees(Double(index) * 90))
                }
            }.frame(width: box.size.width, height: box.size.height)
        }
        .accessibilityElement().accessibilityLabel(tr("Ottica", "Scope")).accessibilityIdentifier("ghost.scope")
    }

    private var reticle: some View {
        ZStack {
            // Mirando restano le tacche della pistola: l'anello e' il cono del tiro dal fianco.
            Circle().fill(state.onTarget ? Color.red : Color.white).frame(width: state.aiming ? 3 : 5, height: state.aiming ? 3 : 5)
            Circle().stroke(state.onTarget ? Color.red : Color.white.opacity(0.7), lineWidth: 1.5).frame(width: 30, height: 30)
                .opacity(state.aiming ? 0 : 1)
            // Caduto: rosso, piu' grande e con un anello. Colpito: le quattro tacche di sempre.
            ForEach(0..<4) { index in
                Capsule().fill(state.hitWasKill ? Color.red : state.hitWasHead ? Color.yellow : Color.white)
                    .frame(width: state.hitWasKill ? 5 : 3, height: state.hitWasKill ? 20 : 13)
                    .offset(y: state.hitWasKill ? -24 : -17).rotationEffect(.degrees(Double(index) * 90 + 45))
            }.opacity(hitFlash)
            if state.hitWasKill {
                Circle().stroke(Color.red, lineWidth: 3).frame(width: 50, height: 50).scaleEffect(1.5 - 0.5 * hitFlash).opacity(hitFlash)
            }
        }
        .shadow(color: .black, radius: 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func direction(_ bearing: Double) -> some View {
        HStack {
            Image(systemName: "chevron.left.2").opacity(bearing < 0 ? 1 : 0)
            Spacer()
            Image(systemName: "chevron.right.2").opacity(bearing > 0 ? 1 : 0)
        }
        .font(.system(size: 34, weight: .heavy)).foregroundStyle(ice).shadow(color: .black, radius: 3)
        .padding(.horizontal, 24).accessibilityHidden(true)
    }
}
