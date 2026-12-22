import SwiftUI
import UIKit
import VectorARCore

struct PracticeHUD: View {
    @ObservedObject var controller: ScanController
    var showDiagnostics: () -> Void
    @ObservedObject private var preferences = GamePreferences.shared
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var pressing = false
    @State private var aiming = false

    private var match: PracticeSnapshot { controller.practice }
    private var reduced: Bool { preferences.reduceEffects || systemReduceMotion }
    private let cyan = Color(red: 0.28, green: 0.91, blue: 1)

    var body: some View {
        ZStack {
            if !match.paused && !match.finished {
                DroneDirections(indicators: match.indicators,
                                reserveTop: match.bossHealth != nil || match.showWave || match.intermission > 0)
                    .allowsHitTesting(false)
                if preferences.tapToFire {
                    GeometryReader { geometry in
                        Color.clear.frame(width: geometry.size.width / 2)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in beginFiring() }
                                .onEnded { _ in stopFiring() })
                            .offset(x: geometry.size.width / 2)
                    }.accessibilityHidden(true)
                }
            }
            VStack(spacing: 5) {
                header
                if !match.finished { encounterStatus }
                Spacer(minLength: 10)
                if match.finished { resultPanel }
                else { bottomControls }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .overlay {
            if !match.finished && !match.paused {
                DamageIndicator(match: match, reduced: reduced)
                    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onChange(of: aiming) { _, value in controller.aiming = value }
        .onChange(of: match.paused) { _, paused in if paused { stopFiring(); aiming = false } }
        .onChange(of: match.finished) { _, finished in if finished { stopFiring(); aiming = false } }
        .onDisappear { stopFiring(); aiming = false; controller.aiming = false }
    }

    private var droneStatus: String {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-StaticShotTest") ||
            ProcessInfo.processInfo.arguments.contains("-MovingShotTest") {
            let ready = match.staticTestReady ? "ready" : "waiting"
            let trigger = match.shotCounts["registration.trigger"] ?? 0
            let sphere = match.shotCounts["registration.sphere"] ?? 0
            let surface = match.shotCounts["registration.surface"] ?? 0
            return "\(match.shots) \(match.hits) \(match.droneEnergy) \(match.kills) \(trigger) \(sphere) \(surface) \(ready)"
        }
        #endif
        return "\(match.activeDrones)"
    }

    private var header: some View {
        ZStack(alignment: .top) {
            HStack(alignment: .top, spacing: 8) {
                iconButton(match.paused ? "play.fill" : "pause.fill",
                           label: match.paused ? "Riprendi" : "Pausa") {
                    controller.setPracticePaused(!match.paused)
                }
                .disabled(match.finished || (match.paused && !controller.snapshot.isTrackingNormal))
                vitals
                Spacer(minLength: 8)
                if match.paused {
                    iconButton("waveform.path.ecg", label: "Diagnostica", action: showDiagnostics)
                }
                iconButton("xmark", label: "Termina partita") { controller.stopPractice() }
            }
            scoreboard
                .accessibilityIdentifier("match.drones")
                .accessibilityValue(droneStatus)
                .allowsHitTesting(false)
        }
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.20)))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private var vitals: some View {
        VStack(alignment: .leading, spacing: 7) {
            vitalMeter(icon: "heart.fill", label: "Vita", amount: Double(match.playerEnergy),
                       tint: match.playerEnergy < 30 ? .orange : cyan)
            vitalMeter(icon: "shield.lefthalf.filled", label: "Scudo", amount: Double(match.shield), tint: .blue)
        }
        .padding(8)
        .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.15)))
        .allowsHitTesting(false)
    }

    private func vitalMeter(icon: String, label: String, amount: Double, tint: Color) -> some View {
        let fraction = min(1, max(0, amount / 100))
        return HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 14)
            HStack(spacing: 2) {
                ForEach(0..<8, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Double(index) / 8 < fraction ? tint : Color.white.opacity(0.16))
                        .frame(width: 8, height: 5)
                }
            }
            Text("\(Int(amount))").monospacedDigit().frame(minWidth: 22, alignment: .trailing)
        }
        .font(.system(size: 10, weight: .bold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue("\(Int(amount)) per cento")
    }

    private var scoreboard: some View {
        VStack(spacing: 2) {
            HStack(spacing: 7) {
                Text(match.isSurvival ? "ONDATA \(match.wave)" : match.modeName.uppercased())
                if let time = match.remainingTime {
                    Rectangle().fill(.white.opacity(0.3)).frame(width: 1, height: 10)
                    Text(timeLabel(time)).monospacedDigit().foregroundStyle(cyan)
                }
            }.font(.system(size: 10, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(match.score.formatted()).font(.system(size: 24, weight: .heavy, design: .monospaced))
                Text("PT").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                if match.combo > 1 {
                    Text("×\(match.combo)")
                        .font(.system(size: 14, weight: .black, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(cyan, in: RoundedRectangle(cornerRadius: 4))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 5)
        .background(.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottom) { Rectangle().fill(cyan).frame(width: 40, height: 2) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var encounterStatus: some View {
        if match.paused {
            Text(match.message).font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 8))
        } else {
            if let health = match.bossHealth {
                bossMeter(health: health)
            }
            if match.boundaryWarning {
                warning("Limite arena · Rientra al centro", icon: "location.fill", tint: .orange)
            }
            if match.intermission > 0 {
                waveNotice(title: "ONDATA \(match.wave)", subtitle: "INIZIA TRA \(max(1, Int(ceil(match.intermission))))", icon: "hourglass", tint: cyan)
            } else if match.showWave {
                waveNotice(title: match.bossHealth != nil || match.wave.isMultiple(of: 5) ? "BOSS" : "ONDATA \(match.wave)",
                           subtitle: match.bossHealth != nil || match.wave.isMultiple(of: 5) ? "TITAN IN ARRIVO" : "PREPARATI", icon: "scope",
                           tint: match.wave.isMultiple(of: 5) ? .orange : cyan)
            } else if match.attackWarning && !match.boundaryWarning {
                warning(match.incomingShots > 0 ? "PROIETTILI IN ARRIVO" : "ATTACCO NEMICO", icon: "exclamationmark.triangle.fill", tint: .orange)
            } else if match.entryBlocked && !match.boundaryWarning {
                warning("Girati verso uno spazio più libero", icon: "scope", tint: .white)
            } else if !match.hasTarget && !match.boundaryWarning {
                warning("Inquadra uno spazio libero", icon: "scope", tint: .white)
            }
        }
    }

    private func bossMeter(health: Float) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text("TITAN").foregroundStyle(.orange)
                Spacer()
                Text("BOSS").foregroundStyle(.white.opacity(0.8))
            }.font(.system(size: 11, weight: .heavy, design: .monospaced))
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.16))
                    RoundedRectangle(cornerRadius: 2).fill(Color(red: 1, green: 0.25, blue: 0.15))
                        .frame(width: geometry.size.width * CGFloat(min(1, max(0, health))))
                }
            }.frame(height: 6)
        }
        .padding(7).frame(width: 210)
        .background(.black.opacity(0.70), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .ignore).accessibilityLabel("Vita del boss Titan")
        .accessibilityValue("\(Int(min(1, max(0, health)) * 100)) per cento")
    }

    private func waveNotice(title: String, subtitle: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .black, design: .monospaced)).foregroundStyle(tint)
                Text(subtitle).font(.system(size: 10, weight: .bold, design: .monospaced))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 7).frame(width: 190)
        .background(.black.opacity(0.80), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: 3).padding(.vertical, 5) }
        .accessibilityElement(children: .combine)
    }

    private func warning(_ text: String, icon: String, tint: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(tint)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
    }

    private var bottomControls: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if preferences.leftHanded { weaponControls }
            else { aimControls }
            Spacer(minLength: 10)
            if preferences.leftHanded { aimControls }
            else { weaponControls }
        }
    }

    private var aimControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if match.canUseBonus { abilities }
            VStack(spacing: 4) {
                Image(systemName: "viewfinder").font(.system(size: 20, weight: .medium))
                Text("MIRA").font(.system(size: 10, weight: .heavy))
            }
            .frame(width: 72, height: 72)
            .background(.black.opacity(aiming ? 0.78 : 0.55), in: Circle())
            .overlay(Circle().strokeBorder(aiming ? cyan : .white.opacity(0.5), lineWidth: aiming ? 2 : 1))
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !match.paused { aiming = true } }
                .onEnded { _ in aiming = false })
            .accessibilityAddTraits(.isButton).accessibilityLabel("Mira")
            .accessibilityAction { if !match.paused { aiming.toggle() } }
        }
    }

    private var abilities: some View {
        Button { controller.activateBonus() } label: {
            Label(match.bonusName ?? "Bonus", systemImage: "bolt.shield")
                .font(.caption.weight(.semibold))
                .lineLimit(1).padding(.horizontal, 9).padding(.vertical, 7)
                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(cyan.opacity(0.7)))
        }.buttonStyle(.plain).disabled(!match.canUseBonus || match.paused)
    }

    private var weaponControls: some View {
        HStack(alignment: .bottom, spacing: 9) {
            VStack(spacing: 6) {
                if match.canToggleBurst {
                    Button(match.weaponMode) { controller.toggleBurst() }
                        .font(.caption2.bold()).buttonStyle(.bordered)
                }
                Button { controller.switchWeapon() } label: {
                    Label(match.spareName, systemImage: "arrow.triangle.2.circlepath")
                        .lineLimit(1).minimumScaleFactor(0.7).font(.caption.bold())
                        .frame(width: 92, height: 44)
                        .background(.black.opacity(0.72), in: Capsule())
                }.accessibilityLabel("Cambia arma").disabled(match.switching)
            }.disabled(match.paused)
            if !preferences.leftHanded { reloadControl }
            fireControl
            if preferences.leftHanded { reloadControl }
        }
    }

    private var reloadControl: some View {
        Button { controller.reloadWeapon() } label: {
            VStack(spacing: 3) {
                Image(systemName: "arrow.clockwise").font(.system(size: 19, weight: .bold))
                Text("RICARICA").font(.system(size: 9, weight: .heavy))
            }.frame(width: 62, height: 62)
        }
        .buttonStyle(.plain)
        .background(.black.opacity(0.62), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.42)))
        .disabled(match.paused || match.reloadRemaining > 0)
    }

    private func beginFiring() {
        guard !pressing, !match.paused, !match.finished else { return }
        pressing = true
        controller.beginFire()
    }

    private func stopFiring() {
        if pressing { pressing = false; controller.endFire() }
    }

    @ViewBuilder private var fireControl: some View {
        if match.semiAutomatic {
            // A single round does not need the drag gesture's held/release state.
            ZStack {
                fireLabel.accessibilityHidden(true).allowsHitTesting(false)
                SingleShotControl(ammo: match.ammo, fire: { controller.fire() })
                    .frame(width: 88, height: 88)
            }
        } else {
            fireLabel
                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in beginFiring() }.onEnded { _ in stopFiring() })
                .accessibilityElement(children: .ignore)
                .accessibilityValue("\(match.ammo) colpi")
                .accessibilityAddTraits(.isButton).accessibilityLabel("Spara").accessibilityAction { controller.fire() }
        }
    }

    private var fireLabel: some View {
        VStack(spacing: 4) {
            Image(systemName: "scope").font(.system(size: 26, weight: .semibold))
            Text("FUOCO").font(.system(size: 12, weight: .black))
        }
        .frame(width: 88, height: 88)
        .foregroundStyle(.white)
        .background(.black.opacity(0.66), in: Circle())
        .overlay(Circle().strokeBorder(match.canFire ? cyan : .gray, lineWidth: 2.5))
        .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1).padding(5))
        .scaleEffect(pressing && !reduced ? 0.94 : 1)
        .animation(reduced ? nil : .easeOut(duration: 0.1), value: pressing)
        .contentShape(Circle())
    }

    private var resultPanel: some View {
        VStack(spacing: 9) {
            Text("Partita conclusa").font(.title2.bold())
            Text("\(match.score) punti").font(.system(.title, design: .monospaced, weight: .bold)).foregroundStyle(cyan)
            Text("\(match.kills) eliminati · \(Int(match.accuracy * 100))% precisione · Serie \(match.bestStreak)")
                .font(.caption).multilineTextAlignment(.center)
            Button(controller.snapshot.quickPlay ? "Termina partita" : "Torna alla scansione") { controller.stopPractice() }
                .buttonStyle(.borderedProminent).tint(cyan).foregroundStyle(.black)
        }.padding(16).frame(maxWidth: 360).background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 14))
    }

    private func timeLabel(_ time: Double) -> String {
        let seconds = Int(max(0, time))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

/// Place every off-screen target around the perimeter and offset nearby labels so
/// a group of drones coming from the same direction remains individually readable.
private struct DroneDirections: View {
    let indicators: [DroneIndicator]
    let reserveTop: Bool

    private struct Placement: Identifiable {
        let indicator: DroneIndicator
        let point: CGPoint
        var id: Int { indicator.id }
    }

    var body: some View {
        GeometryReader { geometry in
            ForEach(placements(in: geometry.size)) { placement in
                let drone = placement.indicator
                let tint = color(for: drone.kind)
                HStack(spacing: 5) {
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(tint)
                        .rotationEffect(.radians(drone.bearing))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(drone.kind.label.uppercased())
                            .font(.system(size: 8, weight: .heavy)).foregroundStyle(tint)
                        Text("\(drone.distance, specifier: "%.1f") m")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                    }
                }
                .frame(width: 82, height: 34)
                .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(tint.opacity(0.6)))
                .position(placement.point)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(drone.kind.label) a \(drone.distance, specifier: "%.1f") metri")
            }
        }
    }

    private func placements(in size: CGSize) -> [Placement] {
        guard size.width > 100, size.height > 100 else { return [] }
        var result: [Placement] = []
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for drone in indicators.sorted(by: { $0.id < $1.id }) where drone.bearing.isFinite && drone.distance.isFinite {
            let x = CGFloat(sin(drone.bearing)), y = CGFloat(-cos(drone.bearing))
            let verticalRadius = max(50, size.height / 2 - (y < 0 ? 88 : 62))
            let base = CGPoint(x: center.x + x * (size.width / 2 - 48), y: center.y + y * verticalRadius)
            let offsets: [CGFloat] = [0, -42, 42, -84, 84, -126, 126, -168, 168]
            let candidates = offsets.map { offset in
                CGPoint(x: min(size.width - 44, max(44, base.x - y * offset)),
                        y: min(size.height - 44, max(66, base.y + x * offset)))
            }
            let point = candidates.first { candidate in
                let overlapsBanner = reserveTop && candidate.y < 126 && abs(candidate.x - center.x) < 140
                let overlapsControl = candidate.y > size.height - 98 && abs(candidate.x - center.x) > size.width / 2 - 170
                return !overlapsBanner && !overlapsControl && result.allSatisfy {
                    abs($0.point.x - candidate.x) >= 84 || abs($0.point.y - candidate.y) >= 36
                }
            } ?? candidates.last ?? base
            result.append(Placement(indicator: drone, point: point))
        }
        return result
    }

    private func color(for kind: DroneKind) -> Color {
        switch kind {
        case .scout: .yellow
        case .sentinel: .orange
        case .titan: .red
        case .phantom: .purple
        }
    }
}

private struct DamageIndicator: View {
    let match: PracticeSnapshot
    let reduced: Bool

    var body: some View {
        let critical = match.playerEnergy < 30
        let pulse = reduced ? 0.2 : 0.22 + 0.12 * sin(Double(match.elapsed) * 7.5)
        let alpha = max(critical ? pulse : 0, match.damageIntensity)
        if alpha > 0 {
            GeometryReader { geo in
                let size = geo.size
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                EllipticalGradient(colors: [.clear, .red.opacity(alpha)], center: .center,
                                   startRadiusFraction: 0.29, endRadiusFraction: 0.56)
                if match.damageIntensity > 0 {
                    Path { path in
                        for step in -12...12 {
                            let angle = match.damageBearing + Double(step) * 0.027
                            let point = CGPoint(x: center.x + size.width * 0.47 * CGFloat(sin(angle)),
                                                y: center.y - size.height * 0.46 * CGFloat(cos(angle)))
                            if step == -12 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                    }.stroke(.red, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .shadow(color: .red, radius: 5)
                }
            }
        }
    }
}

/// Forward touch-down immediately, even when the AR scene is rendering slowly.
/// VoiceOver activation sends one round through the same entry point.
private struct SingleShotControl: UIViewRepresentable {
    let ammo: Int
    let fire: () -> Void

    final class Trigger: UIButton {
        var shoot: (() -> Void)?
        override var isHighlighted: Bool {
            didSet { backgroundColor = isHighlighted ? .white.withAlphaComponent(0.16) : .clear }
        }

        @objc func pressed() { shoot?() }

        override func accessibilityActivate() -> Bool {
            pressed()
            return true
        }
    }

    func makeUIView(context: Context) -> Trigger {
        let button = Trigger(frame: .zero)
        button.addTarget(button, action: #selector(Trigger.pressed), for: .touchDown)
        button.layer.cornerRadius = 44
        button.isAccessibilityElement = true
        button.accessibilityLabel = "Spara"
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .vertical)
        return button
    }

    func updateUIView(_ button: Trigger, context: Context) {
        button.shoot = fire
        button.accessibilityValue = "\(ammo) colpi"
    }
}
