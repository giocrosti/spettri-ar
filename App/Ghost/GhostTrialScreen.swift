import RealityKit
import SwiftUI
import VectorARCore

private struct GhostCameraView: UIViewRepresentable {
    let trial: GhostTrial

    func makeCoordinator() -> GhostTrial { trial }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: !trial.virtual && ScanCapabilities().supported ? .ar : .nonAR,
                          automaticallyConfigureSession: false)
        view.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField])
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
    @State private var aimPress: (start: Date, wasAiming: Bool)?
    @State private var slapFlash = 0.0
    @State private var hitFlash = 0.0
    private let ice = Color(red: 0.72, green: 0.90, blue: 1)

    init(virtual: Bool) { _trial = StateObject(wrappedValue: GhostTrial(virtual: virtual)) }

    private var state: GhostTrialState { trial.state }

    var body: some View {
        ZStack {
            GhostCameraView(trial: trial).ignoresSafeArea()
            RadialGradient(colors: [.clear, .red.opacity(0.75)], center: .center, startRadius: 90, endRadius: 460)
                .opacity(max(slapFlash, state.stage == .playing && state.health <= 50 ? 0.35 : 0))
                .ignoresSafeArea().allowsHitTesting(false)
            if [.firstEdge, .secondEdge, .playing].contains(state.stage) { reticle.ignoresSafeArea().allowsHitTesting(false) }
            if let bearing = state.bearing { direction(bearing).allowsHitTesting(false) }
            VStack {
                top
                Spacer()
                controls
            }.padding(16)
        }
        .foregroundStyle(.white)
        .navigationBarBackButtonHidden()
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden()
        .onAppear { OrientationPolicy.set(.landscape) }
        .onDisappear { OrientationPolicy.set(.allButUpsideDown) }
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
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                    .background(.black.opacity(0.6), in: Circle())
            }.accessibilityLabel("Esci").accessibilityIdentifier("ghost.exit")
            Spacer()
            Text(state.tracking ? state.message : "Posizione persa. Muovi piano il telefono e inquadra la stanza.")
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("ghost.message")
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Label("\(state.health)", systemImage: "heart.fill")
                    .foregroundStyle(state.health <= 50 ? Color.red : Color.white)
                Label("\(state.kills) / \(state.total)", systemImage: "scope").foregroundStyle(ice)
                    // Un elemento solo: icona e testo di Label erediterebbero entrambi l'identificatore.
                    .accessibilityElement(children: .ignore).accessibilityLabel("Fantasmi eliminati")
                    .accessibilityIdentifier("ghost.kills").accessibilityValue("\(state.kills)")
            }
            .font(.headline.monospacedDigit()).frame(minWidth: 60, minHeight: 44)
            .opacity([.playing, .won, .lost].contains(state.stage) ? 1 : 0)
        }
    }

    @ViewBuilder private var controls: some View {
        switch state.stage {
        case .unavailable:
            EmptyView()
        case .scanning:
            HStack {
                action("Scegli l’ingresso", "door.left.hand.open", id: "ghost.choose") { trial.chooseGate() }
                    .disabled(!state.canChoose).opacity(state.canChoose ? 1 : 0.45)
                if trial.virtual {
                    action("Usa ingresso di prova", "sparkles", id: "ghost.sample") { trial.useSampleGate() }
                }
            }
        case .firstEdge, .secondEdge:
            HStack(spacing: 14) {
                Picker("Tipo di ingresso", selection: $trial.gateKind) {
                    Text("Porta").tag(GhostGate.Kind.door)
                    Text("Finestra").tag(GhostGate.Kind.window)
                }.pickerStyle(.segmented).frame(width: 190)
                action(state.stage == .firstEdge ? "Segna sinistro" : "Segna destro", "mappin", id: "ghost.mark") { trial.markEdge() }
            }
        case .ready:
            HStack {
                groupPicker
                levelPicker
                action("Cambia ingresso", "arrow.uturn.backward", id: "ghost.change", quiet: true) { trial.chooseGate() }
                action("Falli entrare", "moon.stars.fill", id: "ghost.start") { trial.startGhost() }
            }
        case .playing:
            HStack(alignment: .bottom) {
                aimButton
                Button { trial.reload() } label: {
                    Image(systemName: "arrow.clockwise").font(.title2.weight(.bold)).frame(width: 64, height: 64)
                        .background(.black.opacity(0.6), in: Circle())
                }.accessibilityLabel("Ricarica")
                Spacer()
                Text(state.reload > 0 ? "Ricarica…" : "\(state.ammo) / \(state.magazine)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule())
                Spacer()
                fireButton
            }
        case .won, .lost:
            VStack(spacing: 10) {
              Text(state.report).font(.caption.monospacedDigit()).padding(.horizontal, 12).padding(.vertical, 6)
                .background(.black.opacity(0.6), in: Capsule()).accessibilityIdentifier("ghost.report")
              HStack {
                groupPicker
                levelPicker
                action("Cambia ingresso", "arrow.uturn.backward", id: "ghost.change", quiet: true) { trial.chooseGate() }
                action(state.stage == .won ? "Ancora" : "Riprova", "moon.stars.fill", id: "ghost.again") { trial.startGhost() }
              }
            }
        }
    }

    private var groupPicker: some View {
        Menu {
            Picker("Fantasmi", selection: $trial.groupSize) {
                ForEach(Array(GhostPack.sizes), id: \.self) { count in
                    Text(count == 1 ? "1 fantasma" : "\(count) fantasmi").tag(count)
                }
            }
        } label: {
            Label("\(trial.groupSize)", systemImage: "person.3.fill").font(.headline.monospacedDigit())
                .padding(.horizontal, 18).padding(.vertical, 14)
                .background(.black.opacity(0.6), in: Capsule())
        }
        .accessibilityLabel("Numero di fantasmi").accessibilityValue("\(trial.groupSize)")
        .accessibilityIdentifier("ghost.count")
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

    /// Spara al contatto del dito, non al rilascio.
    private var fireButton: some View {
        Image(systemName: "scope").font(.system(size: 38, weight: .semibold)).frame(width: 92, height: 92)
            .background((firing ? Color.red : .black).opacity(0.6), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 2))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !firing { firing = true; trial.fire() } }
                .onEnded { _ in firing = false })
            .onDisappear { firing = false }
            .accessibilityElement().accessibilityLabel("Spara").accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("ghost.fire").accessibilityValue("\(state.ammo)")
            .accessibilityAction { trial.fire() }
    }

    private func action(_ title: String, _ icon: String, id: String, quiet: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon).font(.headline).padding(.horizontal, 20).padding(.vertical, 14)
                .foregroundStyle(quiet ? Color.white : Color.black)
                .background(quiet ? Color.black.opacity(0.6) : ice, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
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
    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.09, blue: 0.13), .black], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("SPETTRI AR").font(.system(size: 40, weight: .black, design: .serif))
                        Text("Prova dei fantasmi").font(.title3).foregroundStyle(.secondary)
                        Text("Scansiona la stanza, scegli una porta o una finestra e fermali prima che ti raggiungano.")
                            .foregroundStyle(.white.opacity(0.85))
                        NavigationLink { GhostTrialScreen(virtual: false) } label: { row("Gioca nella tua stanza", "arkit", main: true) }
                            .accessibilityIdentifier("home.play")
                        NavigationLink { GhostTrialScreen(virtual: true) } label: { row("Stanza virtuale", "cube.transparent", main: false) }
                            .accessibilityIdentifier("home.virtual")
                        NavigationLink { SettingsScreen() } label: { row("Impostazioni", "slider.horizontal.3", main: false) }
                            .accessibilityIdentifier("home.settings")
                        Label("Libera il pavimento e non correre: guardi lo schermo, non i mobili.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    .frame(maxWidth: 520, alignment: .leading).padding(24)
                }
            }.navigationBarHidden(true)
        }.preferredColorScheme(.dark)
    }

    private func row(_ title: String, _ icon: String, main: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).frame(width: 30)
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
        }
        .padding(17)
        .foregroundStyle(main ? Color.black : Color.white)
        .background(main ? Color(red: 0.72, green: 0.90, blue: 1) : Color.white.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 14))
    }
}
