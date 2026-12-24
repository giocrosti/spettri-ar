import SwiftUI
import VectorARCore

/// L'armeria: qui si sblocca con le anime, in partita si compra con gli euro.
struct WeaponsScreen: View {
    @ObservedObject private var store = ProfileStore.shared
    @State private var chosen: WeaponKind?
    @State private var asking = false
    @State private var shopping = false

    private var profile: PlayerProfile { store.profile }
    /// Prima quella piu' vicina da sbloccare, poi le altre, poi quelle che ci sono gia'.
    private var kinds: [WeaponKind] { SoulPrice.locked.filter { !profile.weapons.contains($0) } + ready }
    private var ready: [WeaponKind] { WeaponKind.allCases.filter(profile.weapons.contains).sorted { GhostShop.price($0) < GhostShop.price($1) } }
    private var kind: WeaponKind { chosen ?? kinds[0] }

    var body: some View {
        MenuScreen {
            VStack(spacing: 12) {
                ScreenHeader(title: tr("Armeria", "Armory"))
                HStack(alignment: .top, spacing: 16) {
                    list.frame(width: 262)
                    detail
                }
            }.accessibilityHidden(asking)
        }
        .overlay {
            if asking {
                SoulConfirmation(question: tr("Sbloccare \(kind.label)?", "Unlock \(kind.label)?"), price: SoulPrice.unlock(kind), souls: profile.souls,
                                 no: { asking = false }, yes: unlock)
            }
        }
        .navigationDestination(isPresented: $shopping) { SoulShopScreen() }
        .onAppear { if chosen == nil { chosen = kinds[0] } }
    }

    private func unlock() {
        asking = false
        let kind = self.kind
        if store.change({ $0.unlock(kind) }) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 8) { ForEach(kinds, id: \.self) { item in cell(item) } }.padding(1)
        }.scrollIndicators(.hidden)
    }

    private func cell(_ item: WeaponKind) -> some View {
        let open = profile.weapons.contains(item)
        return Button { chosen = item } label: {
            HStack(spacing: 10) {
                WeaponArt(kind: item, paint: profile.paint(item)).frame(width: 104, height: 54).opacity(open ? 1 : 0.6).artStage(60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label).font(.subheadline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
                    if open { Label(tr("Sbloccata", "Unlocked"), systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.soul) }
                    else { SoulTag(amount: SoulPrice.unlock(item), size: 15, enough: profile.souls >= SoulPrice.unlock(item)) }
                }
                Spacer(minLength: 0)
            }
            .padding(10).frame(minHeight: 74)
            .background(item == kind ? Theme.red.opacity(0.55) : Theme.panel, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(SteadyButtonStyle()).accessibilityLabel(item.label)
        .accessibilityValue(open ? tr("sbloccata", "unlocked") : tr("da sbloccare", "locked")).accessibilityIdentifier("weapon.\(item.rawValue)")
    }

    private var detail: some View {
        let open = profile.weapons.contains(kind), price = SoulPrice.unlock(kind), missing = price - profile.souls
        return VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.label).font(.title2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
                    WeaponArt(kind: kind, paint: profile.paint(kind)).frame(maxWidth: .infinity, maxHeight: .infinity).artStage(170)
                }
                VStack(spacing: 9) { ForEach(WeaponTrait.sheet(kind)) { trait in line(trait) } }.frame(width: 180)
            }
            .padding(16).background(Theme.panel, in: RoundedRectangle(cornerRadius: 18))
            Text(open ? tr("La trovi nelle casse a \(GhostShop.price(kind).grouped) €, i soldi della partita.", "Find it in crates for €\(GhostShop.price(kind).grouped) of match money.")
                 : tr("Sbloccala una volta: poi la trovi in tutte le casse.", "Unlock it once and it shows up in every crate."))
                .font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
            Group {
                if open {
                    NavigationLink { StyleScreen(weapon: kind) } label: { WideLabel(title: tr("Cambia colore", "Change colour"), icon: "paintbrush.fill", strong: false) }
                        .accessibilityIdentifier("weapon.paint")
                } else if missing <= 0 {
                    Button { asking = true } label: { WideLabel(title: tr("Sblocca", "Unlock"), icon: "lock.open.fill", souls: price) }
                        .accessibilityIdentifier("weapon.unlock")
                } else {
                    Button { shopping = true } label: { WideLabel(title: tr("Ti mancano", "You need"), souls: missing, strong: false) }
                        .accessibilityIdentifier("weapon.missing")
                }
            }.buttonStyle(SteadyButtonStyle())
        }
    }

    private func line(_ trait: WeaponTrait) -> some View {
        VStack(spacing: 3) {
            HStack { Text(trait.name).foregroundStyle(.white.opacity(0.75)); Spacer(); Text(trait.value).fontWeight(.bold).monospacedDigit() }.font(.caption)
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(Theme.bone).frame(width: box.size.width * CGFloat(trait.level))
                }
            }.frame(height: 5)
        }.accessibilityElement(children: .combine)
    }
}
