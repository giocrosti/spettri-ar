import SwiftUI
import VectorARCore

/// Colori delle armi, guanti e contorno delle porte. Un tocco mostra l'anteprima; se e' gia' tuo, lo mette.
struct StyleScreen: View {
    enum Tab: CaseIterable { case weapons, gloves, doors }

    @ObservedObject private var store = ProfileStore.shared
    @State private var tab = Tab.weapons
    @State private var weapon: WeaponKind
    @State private var paint: WeaponPaint
    @State private var glove: GloveStyle
    @State private var door: DoorHue
    @State private var asking = false
    @State private var shopping = false

    init(weapon: WeaponKind = .p9) {
        let profile = ProfileStore.shared.profile
        _weapon = State(initialValue: weapon)
        _paint = State(initialValue: profile.paint(weapon))
        _glove = State(initialValue: profile.glove)
        _door = State(initialValue: profile.door)
    }

    private var profile: PlayerProfile { store.profile }
    private var weapons: [WeaponKind] { WeaponKind.allCases.filter(profile.weapons.contains) }

    /// Quel che si sta guardando, qualunque sia la scheda.
    private var look: (title: String, price: Int, mine: Bool, worn: Bool) {
        switch tab {
        case .weapons: (paint.title, paint.price, profile.paints.contains(paint), profile.paint(weapon) == paint)
        case .gloves: (glove.title, glove.price, profile.gloves.contains(glove), profile.glove == glove)
        case .doors: (door.title, door.price, profile.doors.contains(door), profile.door == door)
        }
    }

    var body: some View {
        MenuScreen {
            VStack(spacing: 12) {
                ScreenHeader(title: tr("Stile", "Style"))
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 10) {
                        preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18))
                        command
                    }
                    VStack(spacing: 10) {
                        tabs
                        choices
                    }.frame(width: 372)
                }
            }.accessibilityHidden(asking)
        }
        .overlay {
            if asking {
                SoulConfirmation(question: tr("Sbloccare “\(look.title)”?", "Unlock “\(look.title)”?"), price: look.price, souls: profile.souls,
                                 no: { asking = false }, yes: unlock)
            }
        }
        .navigationDestination(isPresented: $shopping) { SoulShopScreen() }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Text(name(item)).font(.headline).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(.white)
                        .background(tab == item ? Theme.red : Theme.panel, in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
                }.accessibilityIdentifier("style.\(item)").accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }.buttonStyle(SteadyButtonStyle())
    }

    private func name(_ tab: Tab) -> String {
        switch tab {
        case .weapons: tr("Armi", "Weapons")
        case .gloves: tr("Guanti", "Gloves")
        case .doors: tr("Porte", "Doors")
        }
    }

    // MARK: - Anteprima

    @ViewBuilder private var preview: some View {
        switch tab {
        case .weapons:
            VStack(spacing: 6) {
                HStack {
                    arrow("chevron.left", tr("Arma precedente", "Previous weapon"), id: "style.previous") { turn(-1) }
                    Text(weapon.label).font(.headline).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                        .accessibilityIdentifier("style.weapon")
                    arrow("chevron.right", tr("Arma successiva", "Next weapon"), id: "style.next") { turn(1) }
                }
                WeaponArt(kind: weapon, paint: paint).frame(maxWidth: .infinity, maxHeight: .infinity).artStage(190)
                Text(look.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
            }.padding(14)
        case .gloves:
            VStack(spacing: 6) {
                GloveArt(style: glove).frame(maxWidth: .infinity, maxHeight: .infinity).artStage(190)
                Text(look.title).font(.headline)
            }.padding(14)
        case .doors:
            VStack(spacing: 14) {
                DoorArt(hue: door, alive: true).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 8)
                Text(look.title).font(.headline)
            }.padding(14)
        }
    }

    private func arrow(_ icon: String, _ title: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.headline).frame(width: 44, height: 44).background(.white.opacity(0.1), in: Circle())
        }.buttonStyle(SteadyButtonStyle()).accessibilityLabel(title).accessibilityIdentifier(id)
    }

    private func turn(_ step: Int) {
        let list = weapons
        weapon = list[((list.firstIndex(of: weapon) ?? 0) + step + list.count) % list.count]
        paint = profile.paint(weapon)
    }

    // MARK: - Scelte

    private var choices: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                switch tab {
                case .weapons:
                    ForEach(WeaponPaint.allCases) { item in
                        choice(item.title, item.price, mine: profile.paints.contains(item), worn: profile.paint(weapon) == item, chosen: paint == item, id: item.rawValue) {
                            paint = item
                            store.change { $0.use(item, on: weapon) }
                        } art: { WeaponArt(kind: weapon, paint: item) }
                    }
                case .gloves:
                    ForEach(GloveStyle.allCases) { item in
                        choice(item.title, item.price, mine: profile.gloves.contains(item), worn: profile.glove == item, chosen: glove == item, id: item.rawValue) {
                            glove = item
                            store.change { $0.wear(item) }
                        } art: { GloveArt(style: item) }
                    }
                case .doors:
                    ForEach(DoorHue.allCases) { item in
                        choice(item.title, item.price, mine: profile.doors.contains(item), worn: profile.door == item, chosen: door == item, id: item.rawValue) {
                            door = item
                            store.change { $0.use(item) }
                        } art: { DoorArt(hue: item).padding(.vertical, 5) }
                    }
                }
            }.padding(2)
            // Armi, guanti e porte hanno nomi uguali ("blood", "gold"): con una griglia sola SwiftUI riciclava la tessera, pistola compresa.
        }.scrollIndicators(.hidden).id(tab)
    }

    private func choice(_ title: String, _ price: Int, mine: Bool, worn: Bool, chosen: Bool, id: String,
                        perform: @escaping () -> Void, @ViewBuilder art: () -> some View) -> some View {
        Button(action: perform) {
            VStack(spacing: 4) {
                art().frame(height: 46).frame(maxWidth: .infinity).artStage(58)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                if worn { Image(systemName: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Theme.soul).frame(height: 18) }
                else if mine { Text(tr("Tuo", "Owned")).font(.caption).foregroundStyle(.white.opacity(0.65)).frame(height: 18) }
                else { SoulTag(amount: price, size: 14, enough: profile.souls >= price).frame(height: 18) }
            }
            .padding(8).background(Theme.panel, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(chosen ? Theme.bone : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(SteadyButtonStyle()).accessibilityLabel(title)
        .accessibilityValue(worn ? tr("in uso", "in use") : mine ? tr("tuo", "owned") : tr("da sbloccare", "locked"))
        .accessibilityIdentifier("look.\(id)")
    }

    @ViewBuilder private var command: some View {
        let look = self.look, missing = look.price - profile.souls
        Group {
            if look.worn {
                WideLabel(title: tr("In uso", "In use"), icon: "checkmark", strong: false).accessibilityIdentifier("style.worn")
            } else if look.mine {
                Button(action: wear) { WideLabel(title: tr("Usa", "Use")) }.accessibilityIdentifier("style.wear")
            } else if missing <= 0 {
                Button { asking = true } label: { WideLabel(title: tr("Sblocca", "Unlock"), icon: "lock.open.fill", souls: look.price) }
                    .accessibilityIdentifier("style.unlock")
            } else {
                Button { shopping = true } label: { WideLabel(title: tr("Ti mancano", "You need"), souls: missing, strong: false) }
                    .accessibilityIdentifier("style.missing")
            }
        }.buttonStyle(SteadyButtonStyle())
    }

    private func wear() {
        store.change { (profile: inout PlayerProfile) -> Void in
            switch tab {
            case .weapons: profile.use(paint, on: weapon)
            case .gloves: profile.wear(glove)
            case .doors: profile.use(door)
            }
        }
    }

    private func unlock() {
        asking = false
        let done = store.change { (profile: inout PlayerProfile) -> Bool in
            switch tab {
            case .weapons: profile.unlock(paint)
            case .gloves: profile.unlock(glove)
            case .doors: profile.unlock(door)
            }
        }
        guard done else { return }
        wear()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
