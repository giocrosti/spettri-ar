import SwiftUI
import VectorARCore

/// Il menu: a sinistra poche cose grandi, a destra chi ti aspetta.
struct HomeScreen: View {
    @ObservedObject private var store = ProfileStore.shared
    @State private var maps = 0
    @State private var guide = !GamePreferences.shared.guideSeen
    #if DEBUG && targetEnvironment(simulator)
    private static var sampled = false
    #endif

    private var profile: PlayerProfile { store.profile }

    var body: some View {
        NavigationStack {
            MenuScreen {
                HStack(spacing: 0) {
                    commands.frame(width: 452)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(alignment: .trailing) { ghost }
                .overlay(alignment: .topTrailing) { corner }
            }
            .onAppear {
                #if DEBUG && targetEnvironment(simulator)
                // Una volta per avvio, e da capo: le prove girano sullo stesso telefono simulato, una dopo l'altra.
                if ProcessInfo.processInfo.arguments.contains("-SampleMaps"), !Self.sampled {
                    Self.sampled = true
                    for map in HouseRecord.list() { try? HouseRecord.delete(map.id) }
                    HouseRecord.makeSamples()
                }
                #endif
                maps = HouseRecord.list().count
                store.change { _ in }
            }
        }
        .fullScreenCover(isPresented: $guide) {
            GuideScreen {
                GamePreferences.shared.guideSeen = true
                guide = false
            }
        }
        .tint(Theme.bone).preferredColorScheme(.dark)
    }

    private var ghost: some View {
        // Piu' grande dello schermo: la stoffa esce dal bordo di sotto e non sembra un adesivo.
        GhostFace().frame(width: 520, height: 520).offset(x: 82, y: 92)
            .background {
                RadialGradient(colors: [Theme.red.opacity(0.42), .clear], center: .center, startRadius: 30, endRadius: 330)
                    .frame(width: 700, height: 700).offset(x: 114, y: 10)
            }
            .allowsHitTesting(false)
    }

    private var corner: some View {
        HStack(spacing: 10) {
            SoulChip()
            Button { guide = true } label: { round("info") }
                .accessibilityLabel(tr("Come si gioca", "How to play")).accessibilityIdentifier("home.info")
            NavigationLink { SettingsScreen() } label: { round("gearshape.fill") }
                .accessibilityLabel(tr("Impostazioni", "Settings")).accessibilityIdentifier("home.settings")
        }.buttonStyle(SteadyButtonStyle())
    }

    private func round(_ icon: String) -> some View {
        Image(systemName: icon).font(.title3.weight(.bold)).foregroundStyle(.white).frame(width: 44, height: 44)
            .background(Theme.panel, in: Circle())
    }

    private var commands: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Spettri").font(Theme.title(64)).foregroundStyle(Theme.bone).lineLimit(1).minimumScaleFactor(0.7)
                Text(profile.bestWave > 0 ? tr("Record: ondata \(profile.bestWave)", "Best: wave \(profile.bestWave)")
                     : tr("Quante ondate resisti?", "How many waves can you last?"))
                    .font(.headline).foregroundStyle(.white.opacity(0.72)).accessibilityIdentifier("home.record")
            }
            Spacer(minLength: 0)
            NavigationLink { PlayScreen() } label: {
                HStack(spacing: 16) {
                    Image(systemName: "play.fill").font(.system(size: 30))
                    Text(tr("Gioca", "Play")).font(.system(size: 36, weight: .heavy))
                }
                .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 86)
                .background(Theme.red, in: RoundedRectangle(cornerRadius: 20)).contentShape(Rectangle())
            }.accessibilityLabel(tr("Gioca", "Play")).accessibilityIdentifier("home.start")
            HStack(spacing: 10) {
                NavigationLink { WeaponsScreen() } label: { tile(tr("Armeria", "Armory")) { PistolIcon().frame(width: 42, height: 27) } }.accessibilityIdentifier("home.weapons")
                NavigationLink { StyleScreen() } label: { tile(tr("Stile", "Style")) { Image(systemName: "paintbrush.fill").font(.title2) } }.accessibilityIdentifier("home.style")
                NavigationLink { MapsScreen() } label: { tile(tr("Mappe", "Maps")) { Image(systemName: "map.fill").font(.title2) } }
                    .accessibilityIdentifier("home.maps").accessibilityValue("\(maps)")
            }
            NavigationLink { GoalsScreen() } label: { goals }.accessibilityIdentifier("home.goals")
        }
        .buttonStyle(SteadyButtonStyle())
    }

    private func tile(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 5) {
            icon().frame(height: 28)
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 72)
        .background(Theme.deepRed, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
    }

    private var goals: some View {
        let reached = profile.goals.filter(profile.reached).count
        return HStack(spacing: 10) {
            Image(systemName: "calendar").font(.headline)
            Text(tr("Obiettivi di oggi", "Today’s goals")).font(.headline)
            Spacer(minLength: 0)
            if profile.waitingRewards > 0 {
                Text(tr("Ritira", "Claim")).font(.subheadline.weight(.heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 12).padding(.vertical, 4).background(Theme.soul, in: Capsule())
            }
            Text("\(reached)/\(profile.goals.count)").font(.headline.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 46)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
    }
}

/// Dove si gioca: l'ultima mappa, una nuova, o la stanza virtuale.
struct PlayScreen: View {
    @State private var maps: [HouseInfo] = []

    var body: some View {
        MenuScreen {
            VStack(spacing: 14) {
                ScreenHeader(title: tr("Dove giochi?", "Where do you play?"))
                HStack(spacing: 14) {
                    if let last = maps.first {
                        NavigationLink { GhostTrialScreen(virtual: false, saved: last) } label: {
                            card(last.name, tr("La tua mappa, già pronta", "Your map, ready to go"), "house.fill", strong: true)
                        }.accessibilityIdentifier("home.saved")
                    }
                    NavigationLink { GhostTrialScreen(virtual: false) } label: {
                        card(maps.isEmpty ? tr("A casa tua", "At your place") : tr("Nuova mappa", "New map"),
                             tr("Inquadra le stanze, poi scegli da dove entrano", "Scan your rooms, then pick where they come in"),
                             "viewfinder", strong: maps.isEmpty)
                    }.accessibilityIdentifier("home.play")
                    NavigationLink { GhostTrialScreen(virtual: true) } label: {
                        card(tr("Stanza virtuale", "Virtual room"), tr("Funziona su ogni iPhone, anche senza LiDAR", "Works on any iPhone, even without LiDAR"),
                             "cube.transparent", strong: false)
                    }.accessibilityIdentifier("home.virtual")
                }.buttonStyle(SteadyButtonStyle())
                Label(tr("Libera il pavimento e non correre: guardi lo schermo, non i mobili.",
                         "Clear the floor and don’t run: you’re watching the screen, not the furniture."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline).foregroundStyle(.orange)
            }
        }
        .onAppear { maps = HouseRecord.list() }
    }

    private func card(_ title: String, _ detail: String, _ icon: String, strong: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 40, weight: .semibold))
            Spacer(minLength: 0)
            Text(title).font(.title2.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
            Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.82)).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(strong ? Theme.red : Theme.panel, in: RoundedRectangle(cornerRadius: 20)).contentShape(Rectangle())
    }
}
