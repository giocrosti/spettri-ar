import SwiftUI
import VectorARCore

struct ScannerScreen: View {
    let configuration: MatchConfiguration
    @StateObject private var controller: ScanController
    @Environment(\.dismiss) private var dismiss
    @State private var enteredMatch = false

    init(configuration: MatchConfiguration, quickPlay: Bool = true, virtual: Bool = false) {
        self.configuration = configuration
        _controller = StateObject(wrappedValue: ScanController(quickPlay: quickPlay, virtual: virtual))
    }
    @State private var showControls = false
    @State private var showDiagnostics = false
    @State private var paused = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .bottom) {
            ScanCameraView(controller: controller)
                .ignoresSafeArea()
            if controller.aiming {
                RadialGradient(colors: [.clear, .black.opacity(0.35)], center: .center, startRadius: 100, endRadius: 415)
                    .ignoresSafeArea().allowsHitTesting(false)
            }
            if controller.practice.active {
                if !controller.practice.finished && !controller.practice.paused {
                    ReticleView(match: controller.practice)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea().allowsHitTesting(false)
                }
                DroneDamageOverlay(indicators: controller.practice.damageIndicators)
                    .ignoresSafeArea().allowsHitTesting(false)
                PracticeHUD(controller: controller) {
                    if !controller.practice.paused && !controller.practice.finished { controller.setPracticePaused(true) }
                    showDiagnostics = true
                }
            } else if controller.snapshot.quickPlay {
                VStack {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark.circle.fill").font(.title)
                        }.accessibilityLabel("Esci")
                        Spacer()
                    }
                    Spacer()
                    Text(controller.snapshot.errorMessage ?? (controller.snapshot.isTrackingNormal ? controller.snapshot.instruction : "Avvio tracking AR…"))
                        .accessibilityIdentifier("quick.status")
                        .padding(10).background(.black.opacity(0.55), in: Capsule())
                }.padding().foregroundStyle(.white)
            } else {
            VStack(spacing: 10) {
                HStack {
                    Label(controller.snapshot.tracking, systemImage: controller.snapshot.isTrackingNormal ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(controller.snapshot.isTrackingNormal ? .green : .orange)
                    Spacer()
                    Button { showDiagnostics = true } label: { Image(systemName: "waveform.path.ecg") }.accessibilityLabel("Diagnostica")
                    Button { showControls = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Controlli scansione")
                }.font(.subheadline.weight(.semibold))
                Text(controller.snapshot.instruction).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("scanner.instruction")
                if controller.snapshot.boundaryWarning {
                    Label("Vicino al limite dell’arena. Fermati e controlla lo spazio.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                }
                HStack {
                    Text("Copertura \(Int((controller.snapshot.coverage * 100).clamped(to: 0...100)))%")
                    Spacer()
                    Text("Volume libero \(controller.snapshot.freeVolume, specifier: "%.1f") m³")
                }.font(.caption.monospacedDigit())
                ProgressView(value: controller.snapshot.coverage.clamped(to: 0...1))
                    .tint(.cyan).accessibilityLabel("Copertura osservata dell’arena")
                if !controller.snapshot.surfaces.isEmpty {
                    Text(controller.snapshot.surfaces.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button(paused ? "Riprendi" : "Pausa", systemImage: paused ? "play.fill" : "pause.fill") {
                        paused.toggle()
                        if paused { controller.pause() } else { controller.resume() }
                    }
                    Spacer()
                    Text(paused ? "In pausa" : controller.snapshot.isReady ? "Ambiente pronto" : "Scansione in corso")
                        .font(.caption.weight(.medium))
                }
                if controller.snapshot.isReady && !paused {
                    Button("Avvia partita", systemImage: "scope") { controller.startPractice(config: configuration) }
                        .buttonStyle(.borderedProminent).tint(.cyan).foregroundStyle(.black)
                }
            }.padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)).padding()
            }
        }
        .overlay(alignment: .leading) { DebugStatusOverlay(controller: controller).padding(.leading, 8) }
        .navigationTitle("Scansione LiDAR").navigationBarTitleDisplayMode(.inline)
        .toolbar(controller.practice.active || controller.snapshot.quickPlay ? .hidden : .visible, for: .navigationBar)
        .sheet(isPresented: $showControls) { ScanControls(controller: controller) }
        .sheet(isPresented: $showDiagnostics) { ScanDiagnostics(controller: controller) }
        .onChange(of: controller.snapshot.isReady, initial: true) { _, ready in
            if ready && controller.snapshot.quickPlay && !enteredMatch {
                controller.startPractice(config: configuration)
                enteredMatch = controller.practice.active
            }
        }
        .onChange(of: controller.practice.active) { _, active in
            if !active && enteredMatch && controller.snapshot.quickPlay { dismiss() }
        }
        .onAppear { OrientationPolicy.set(.landscape) }
        .onDisappear { controller.stopPractice(); controller.pause(); OrientationPolicy.set(.allButUpsideDown) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                if controller.practice.active { controller.setPracticePaused(true) }
                controller.pause()
            }
            else if !paused { controller.resume() }
        }
    }
}

private struct ReticleView: View {
    let match: PracticeSnapshot
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @ObservedObject private var preferences = GamePreferences.shared
    @State private var flash = false
    private let cyan = Color(red: 0.28, green: 0.91, blue: 1)

    private var readyColor: Color {
        match.onTarget ? .red : match.canFire ? cyan : .white.opacity(0.82)
    }

    var body: some View {
        ZStack {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-StaticShotTest") {
                reticle.accessibilityElement().accessibilityLabel("Reticolo")
                    .accessibilityIdentifier("match.reticle")
            } else {
                reticle.accessibilityHidden(true)
            }
            #else
            reticle.accessibilityHidden(true)
            #endif
            ammunitionReadout.offset(y: 62)
        }
        .frame(width: 176, height: 170)
        .offset(x: CGFloat(match.reticleOffset.x), y: CGFloat(match.reticleOffset.y))
        .shadow(color: .black.opacity(0.9), radius: 2)
            .task(id: match.shotSequence) {
                guard match.shotSequence > 0 else { return }
                flash = true
                try? await Task.sleep(for: .milliseconds(130))
                if !Task.isCancelled { flash = false }
            }
    }

    private var reticle: some View {
        let spread = flash && !reducedMotion && !preferences.reduceEffects ? 27.0 : match.onTarget ? 13.0 : 20.0
        return ZStack {
            Circle()
                .strokeBorder(readyColor.opacity(0.65), lineWidth: 1)
                .frame(width: match.onTarget ? 22 : 34, height: match.onTarget ? 22 : 34)
            Circle().fill(readyColor).frame(width: 4, height: 4)
            ForEach(0..<4) { index in
                Capsule().fill(readyColor)
                    .frame(width: 2, height: 8)
                    .offset(y: -spread)
                    .rotationEffect(.degrees(Double(index) * 90))
            }
            if match.charging {
                Circle().stroke(.black.opacity(0.6), lineWidth: 4).frame(width: 46, height: 46)
                Circle().trim(from: 0, to: match.chargeProgress.clamped(to: 0...1))
                    .stroke(cyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 46, height: 46)
            }
            if match.hitMarker && (match.shieldMarker || match.blockedMarker) && !match.killMarker {
                Image(systemName: match.blockedMarker ? "xmark.shield.fill" : "shield.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(match.blockedMarker ? .orange : .cyan)
                    .offset(y: -31)
            }
            if match.hitMarker {
                ForEach(0..<4) { i in
                    Capsule().fill(match.killMarker ? Color.red : Color.white)
                        .frame(width: match.killMarker ? 4 : 3, height: 13)
                        .offset(y: -15).rotationEffect(.degrees(Double(i) * 90 + 45))
                }
            }
        }.frame(width: 68, height: 68)
    }

    private var ammunitionReadout: some View {
        let low = match.ammo <= max(1, match.magazineCapacity / 4)
        let tint = low || match.overheated ? Color.orange : cyan
        return VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(match.ammo)").font(.system(size: 23, weight: .heavy, design: .monospaced)).foregroundStyle(tint)
                Text("/\(match.magazineCapacity)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(.white.opacity(0.82))
                if match.reloadRemaining == 0 && !match.overheated {
                    Text(match.weaponName.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.75)).padding(.leading, 5)
                }
            }
            if match.reloadRemaining > 0 {
                ProgressView(value: match.reloadProgress.clamped(to: 0...1)).tint(cyan).frame(width: 82)
                Text("RICARICA").font(.system(size: 9, weight: .heavy)).foregroundStyle(cyan)
            } else if match.overheated {
                Text("RAFFREDDAMENTO").font(.system(size: 9, weight: .heavy)).foregroundStyle(.orange)
            } else if match.charging {
                Text(match.chargeProgress >= 1 ? "RILASCIA" : "CARICA").font(.system(size: 9, weight: .heavy)).foregroundStyle(cyan)
            } else if low {
                Text("POCHI COLPI").font(.system(size: 9, weight: .heavy)).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
        .overlay(alignment: .top) { Rectangle().fill(tint.opacity(0.85)).frame(width: 32, height: 1) }
        .accessibilityElement(children: .combine)
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { min(max(self, range.lowerBound), range.upperBound) }
}
