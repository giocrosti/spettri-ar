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

    init(virtual: Bool, saved: HouseInfo? = nil) {
        _trial = StateObject(wrappedValue: GhostTrial(virtual: virtual, saved: saved))
    }

    private var state: GhostTrialState { trial.state }

    var body: some View {
        ZStack {
            // L'ingrandimento e' dell'immagine gia' disegnata, attorno al centro: la mira non cambia.
            GhostCameraView(trial: trial).scaleEffect(state.scoped ? 2.2 : 1).ignoresSafeArea()
            if state.scoped { scope.ignoresSafeArea().allowsHitTesting(false) }
            RadialGradient(colors: [.clear, .red.opacity(0.75)], center: .center, startRadius: 90, endRadius: 460)
                .opacity(max(slapFlash, state.stage == .playing && state.health <= 50 ? 0.35 : 0))
                .ignoresSafeArea().allowsHitTesting(false)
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
            withAnimation(.easeOut(duration: 0.7)) { slapFlash = 0 }
        }
        .onChange(of: state.hitSequence) { _, _ in
            hitFlash = 1
            withAnimation(.easeOut(duration: 0.28)) { hitFlash = 0 }
        }
    }

    private var top: some View {
        HStack(alignment: .top) {
            if state.stage == .playing { MiniMap(feed: trial.map) }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }.accessibilityLabel("Esci").accessibilityIdentifier("ghost.exit")
            if state.stage == .playing {
                corner("pause.fill", "Pausa", id: "ghost.pause") { trial.show(.paused) }
                corner("backpack.fill", "Zaino", id: "ghost.backpack") { trial.show(.backpack) }
            }
            Spacer()
            Text(state.tracking || state.stage == .relocating ? state.message : "Posizione persa. Muovi piano il telefono e inquadra la stanza.")
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("ghost.message")
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 12) {
                    Label("\(state.money) €", systemImage: "banknote.fill").foregroundStyle(.yellow)
                        .accessibilityElement(children: .ignore).accessibilityLabel("Soldi")
                        .accessibilityIdentifier("ghost.money").accessibilityValue("\(state.money)")
                    Label("\(state.health)", systemImage: "heart.fill")
                        .foregroundStyle(state.health <= 50 ? Color.red : Color.white)
                }
                HStack(spacing: 12) {
                    Text(state.countdown == nil ? "Ondata \(state.wave) · restano \(state.remaining)" : "Ondata \(state.wave)")
                        .foregroundStyle(.white.opacity(0.85))
                        .accessibilityIdentifier("ghost.wave")
                    Label("\(state.kills)", systemImage: "scope").foregroundStyle(ice)
                        // Un elemento solo: icona e testo di Label erediterebbero entrambi l'identificatore.
                        .accessibilityElement(children: .ignore).accessibilityLabel("Fantasmi eliminati")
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
                Text("PAUSA").font(.system(size: 34, weight: .black, design: .serif))
                Text("Ondata \(state.wave) · \(state.kills) fantasmi · \(state.money) €")
                    .font(.headline.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                HStack(spacing: 14) {
                    action("Riprendi", "play.fill", id: "pause.resume") { trial.closePanel() }
                    action("Zaino", "backpack.fill", id: "pause.backpack", quiet: true) { trial.show(.backpack) }
                    action("Esci", "xmark", id: "pause.exit", quiet: true) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var controls: some View {
        switch state.stage {
        case .unavailable:
            EmptyView()
        case .relocating:
            action("Mappa da capo", "arrow.counterclockwise", id: "ghost.over", quiet: true) { trial.startOver() }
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
                    action("Mappa finita", "checkmark", id: "ghost.mapped") { trial.finishScan() }
                } else {
                    action("Scegli l’ingresso", "door.left.hand.open", id: "ghost.choose") { trial.addGate() }
                        .disabled(!state.canChoose).opacity(state.canChoose ? 1 : 0.45)
                }
                if trial.virtual {
                    action("Usa stanza di prova", "sparkles", id: "ghost.sample") { trial.useSampleLayout() }
                }
            }
        case .firstEdge, .secondEdge:
            HStack(spacing: 14) {
                Picker("Tipo di ingresso", selection: $trial.gateKind) {
                    Text("Porta").tag(GhostGate.Kind.door)
                    Text("Finestra").tag(GhostGate.Kind.window)
                }.pickerStyle(.segmented).frame(width: 190)
                action(state.stage == .firstEdge ? "Segna sinistro" : "Segna destro", "mappin", id: "ghost.mark") { trial.markEdge() }
                action("Annulla", "xmark", id: "ghost.cancel", quiet: true) { trial.cancelPlacement() }
            }
        case .crate:
            HStack(spacing: 14) {
                action("Posa la cassa", "shippingbox.fill", id: "ghost.place") { trial.placeCrate() }
                action("Annulla", "xmark", id: "ghost.cancel", quiet: true) { trial.cancelPlacement() }
            }
        case .editing:
            // A sinistra e stretto: al centro resta in vista il vano che si sta cambiando.
            HStack(alignment: .bottom) {
                LayoutEditor(layout: state.layout, selected: state.selected, closed: state.closed,
                             select: { trial.select($0) }, replace: { trial.replaceGate($0, with: $1) },
                             removeGate: { trial.removeGate($0) }, removeCrate: { trial.removeCrate($0) },
                             aim: { trial.aimEdge($0, top: $1) })
                    .frame(width: 310, height: 250)
                    .padding(8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                Spacer()
                action("Fatto", "checkmark", id: "ghost.done") { trial.finishEditing() }
            }
        case .ready:
            VStack(spacing: 10) { setup; startRow("Inizia", id: "ghost.start") }
        case .playing:
            VStack(alignment: .leading, spacing: 12) {
                // Di lato: al centro coprirebbe chi si sta mirando.
                VStack(alignment: .leading, spacing: 8) {
                    if let seconds = state.countdown {
                        action("Ondata \(state.wave + 1) tra \(seconds) s", "forward.fill", id: "ghost.next", quiet: true) { trial.skipPause() }
                    }
                    // La cassa sta sotto: il conto alla rovescia sparisce da solo, e se stesse li' il pulsante
                    // scivolerebbe via proprio mentre lo si tocca.
                    if state.nearCrate {
                        action("Apri la cassa", "shippingbox.fill", id: "ghost.shop") { trial.openShop() }
                    }
                }
                HStack(alignment: .bottom) {
                    aimButton
                    round("arrow.clockwise", "Ricarica", id: "ghost.reload") { trial.reload() }
                    if state.owned.count > 1 {
                        round("arrow.left.arrow.right", "Cambia arma", id: "ghost.switch") { trial.switchWeapon() }
                    }
                    Spacer()
                    ammunition
                    Spacer()
                    fireButton
                }
            }
        case .lost:
            VStack(spacing: 10) {
                Text(state.report).font(.caption.monospacedDigit()).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule()).accessibilityIdentifier("ghost.report")
                setup
                startRow("Riprova", id: "ghost.again")
            }
        }
    }

    private var setup: some View {
        HStack {
            action("Ingresso \(state.gates)/\(GhostTrial.maxGates)", "plus", id: "ghost.gate", quiet: true) { trial.addGate() }
                .disabled(state.gates >= GhostTrial.maxGates).opacity(state.gates < GhostTrial.maxGates ? 1 : 0.45)
                .accessibilityLabel("Aggiungi ingresso")
            action("Cassa \(state.crates)/\(GhostTrial.maxCrates)", "shippingbox", id: "ghost.crate", quiet: true) { trial.addCrate() }
                .disabled(state.crates >= GhostTrial.maxCrates).opacity(state.crates < GhostTrial.maxCrates ? 1 : 0.45)
                .accessibilityLabel("Aggiungi cassa")
            action("Modifica", "slider.horizontal.3", id: "ghost.edit", quiet: true) { trial.edit() }
                .accessibilityLabel("Modifica ingressi e casse")
            action("Azzera", "trash", id: "ghost.reset", quiet: true) { confirmReset = true }
                // Solo il cestino: con cinque scritte la fila non starebbe sullo schermo.
                .labelStyle(.iconOnly)
            if state.frozen {
                action("Amplia", "plus.viewfinder", id: "ghost.expand", quiet: true) { trial.expandMap() }
                    .accessibilityLabel("Aggiungi stanze alla mappa")
            }
        }
        .confirmationDialog("Togliere tutti gli ingressi e le casse?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Togli tutto", role: .destructive) { trial.resetLayout() }
            Button("Annulla", role: .cancel) {}
        }
    }

    private func startRow(_ title: String, id: String) -> some View {
        HStack {
            levelPicker
            if !trial.virtual && !state.houseSaved {
                action("Salva mappa", "square.and.arrow.down", id: "ghost.save", quiet: true) {
                    if state.mapName == nil { askName() } else { confirmSave = true }
                }
                .confirmationDialog("Come salvo la mappa ampliata?", isPresented: $confirmSave, titleVisibility: .visible) {
                    Button("Aggiorna “\(state.mapName ?? "")”") { trial.saveHouse() }
                    Button("Salva come nuova") { askName() }
                    Button("Annulla", role: .cancel) {}
                }
                .alert("Nome della mappa", isPresented: $naming) {
                    TextField("Nome", text: $name)
                    Button("Annulla", role: .cancel) {}
                    Button("Salva") { trial.saveHouse(as: name) }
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
            Text(state.reload > 0 ? "Ricarica…" : state.charge > 0 ? "Carica \(Int(state.charge * 100))%"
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
            Picker("Difficoltà", selection: $trial.level) {
                ForEach(GhostLevel.allCases, id: \.self) { level in Text(level.title).tag(level) }
            }
        } label: {
            Label(trial.level.title, systemImage: "flame.fill").font(.headline).lineLimit(1).fixedSize()
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(.black.opacity(0.6), in: Capsule())
        }
        .accessibilityLabel("Difficoltà").accessibilityValue(trial.level.title)
        .accessibilityIdentifier("ghost.level")
    }

    /// Tenendo premuto si mira finche' non si lascia; un tocco breve blocca la mira.
    private var aimButton: some View {
        VStack(spacing: 3) {
            Image(systemName: "viewfinder").font(.system(size: 24, weight: .semibold))
            Text("MIRA").font(.system(size: 11, weight: .heavy))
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
        .accessibilityElement().accessibilityLabel("Mira").accessibilityAddTraits(.isButton)
        .accessibilityValue(state.aiming ? "attiva" : "spenta").accessibilityIdentifier("ghost.aim")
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
            .accessibilityElement().accessibilityLabel("Spara").accessibilityAddTraits(.isButton)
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
        .accessibilityElement().accessibilityLabel("Ottica").accessibilityIdentifier("ghost.scope")
    }

    private var reticle: some View {
        ZStack {
            // Mirando restano le tacche della pistola: l'anello e' il cono del tiro dal fianco.
            Circle().fill(state.onTarget ? Color.red : Color.white).frame(width: state.aiming ? 3 : 5, height: state.aiming ? 3 : 5)
            Circle().stroke(state.onTarget ? Color.red : Color.white.opacity(0.7), lineWidth: 1.5).frame(width: 30, height: 30)
                .opacity(state.aiming ? 0 : 1)
            ForEach(0..<4) { index in
                Capsule().fill(state.hitWasHead ? Color.yellow : Color.white).frame(width: 3, height: 13)
                    .offset(y: -17).rotationEffect(.degrees(Double(index) * 90 + 45))
            }.opacity(hitFlash)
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

struct GhostHomeView: View {
    @State private var maps: [HouseInfo] = []

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.13), .black], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                // In orizzontale l'altezza e' poca: titolo a sinistra, scelte a destra, tutto senza scorrere.
                HStack(alignment: .center, spacing: 36) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("SPETTRI AR").font(.system(size: 40, weight: .black, design: .serif))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("Resisti a più ondate che puoi").font(.title3).foregroundStyle(.secondary)
                        Text("Mappa una stanza o tutta la casa, scegli porte e finestre da cui entreranno, posa le casse d’armi e resisti.")
                            .foregroundStyle(.white.opacity(0.85))
                        Label("Libera il pavimento e non correre: guardi lo schermo, non i mobili.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 10) {
                        if let last = maps.first {
                            NavigationLink { GhostTrialScreen(virtual: false, saved: last) } label: { row("Gioca: \(last.name)", "house.fill", main: true) }
                                .accessibilityIdentifier("home.saved")
                            NavigationLink { MapsScreen() } label: { row("Le mie mappe (\(maps.count))", "map.fill", main: false) }
                                .accessibilityIdentifier("home.maps")
                        }
                        NavigationLink { GhostTrialScreen(virtual: false) } label: { row(maps.isEmpty ? "Gioca a casa tua" : "Nuova mappa", "arkit", main: maps.isEmpty) }
                            .accessibilityIdentifier("home.play")
                        NavigationLink { GhostTrialScreen(virtual: true) } label: { row("Stanza virtuale", "cube.transparent", main: false) }
                            .accessibilityIdentifier("home.virtual")
                        NavigationLink { SettingsScreen() } label: { row("Impostazioni", "slider.horizontal.3", main: false) }
                            .accessibilityIdentifier("home.settings")
                    }.frame(maxWidth: 360)
                }.frame(maxWidth: 860).padding(24)
            }.navigationBarHidden(true)
            .onAppear {
                #if DEBUG && targetEnvironment(simulator)
                if maps.isEmpty, ProcessInfo.processInfo.arguments.contains("-SampleMaps") { HouseRecord.makeSamples() }
                #endif
                maps = HouseRecord.list()
            }
        }.preferredColorScheme(.dark)
    }

    private func row(_ title: String, _ icon: String, main: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).frame(width: 30)
            Text(title).font(.headline).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }
        .padding(.horizontal, 17).padding(.vertical, 13)
        .foregroundStyle(main ? Color.black : Color.white)
        .background(main ? Color(red: 0.72, green: 0.90, blue: 1) : Color.white.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}
