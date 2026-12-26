import SwiftUI
import UIKit
import VectorARCore

/// L'acquisto in attesa di un si': niente si paga con un tocco solo.
private enum Pending: Equatable {
    case weapon(WeaponKind)
    case refill(WeaponKind)
    case upgrade(WeaponKind, WeaponUpgrade)
}

/// Zaino e cassa: a sinistra le armi, a destra quella scelta con caratteristiche e pezzi.
/// La stessa vista per entrambi, perche' le stesse informazioni stiano sempre nello stesso posto.
struct ArmoryView: View {
    @ObservedObject var trial: GhostTrial
    let shop: Bool
    @State private var chosen: WeaponKind?
    @State private var pending: Pending?
    /// Quella da lasciare per far posto alla nuova.
    @State private var dropping: WeaponKind?
    private let ice = Color(red: 0.72, green: 0.90, blue: 1)

    private var state: GhostTrialState { trial.state }
    private var unlocked: Set<WeaponKind> { ProfileStore.shared.profile.weapons }
    /// Prima quelle che si hanno, poi quelle che si possono comprare; quelle da sbloccare in fondo, a ricordare cosa manca.
    private var kinds: [WeaponKind] {
        guard shop else { return state.owned }
        let mine = state.owned
        return mine + GhostShop.stock.filter { unlocked.contains($0) && !mine.contains($0) }
            + SoulPrice.locked.filter { !unlocked.contains($0) && !mine.contains($0) }
    }
    private func paint(_ kind: WeaponKind) -> WeaponPaint { ProfileStore.shared.profile.paint(kind) }
    private var kind: WeaponKind { chosen ?? state.weapon }
    private var owned: Bool { state.owned.contains(kind) }
    private var mounted: Set<WeaponUpgrade> { state.upgrades[kind] ?? [] }
    /// A zaino pieno, le armi fra cui scegliere quale lasciare: la pistola di partenza non si tocca.
    private var droppable: [WeaponKind] { state.owned.count > Arsenal.bought ? state.owned.filter { $0 != .p9 } : [] }
    private func refund(_ kind: WeaponKind) -> Int { GhostShop.refund(kind, upgrades: state.upgrades[kind] ?? []) }
    /// Quanto si puo' spendere per un'arma nuova, contando il rimborso migliore.
    private var budget: Int { state.money + (droppable.map(refund).max() ?? 0) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.17), Color(red: 0.04, green: 0.05, blue: 0.07)],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 8) {
                header
                HStack(alignment: .top, spacing: 12) {
                    list.frame(width: 232)
                    detail
                }
            }.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
                // VoiceOver e le prove non devono raggiungere quello che sta sotto la domanda.
                .accessibilityHidden(pending != nil)
            if let pending { confirmation(pending) }
        }
        // Chiusa la cassa, la domanda non deve ricomparire alla prossima apertura.
        .onDisappear { pending = nil }
    }

    // MARK: - Conferma

    /// Un riquadro nostro e non un avviso di sistema: quello stona col gioco.
    private func confirmation(_ item: Pending) -> some View {
        let cost = price(of: item)
        let choosing: Bool = if case .weapon = item { !droppable.isEmpty } else { false }
        let back = choosing ? dropping.map(refund) ?? 0 : 0
        let left = state.money + back - cost
        return ZStack {
            // Toccare fuori vale come No: e' la scelta che non costa niente.
            Color.black.opacity(0.72).ignoresSafeArea()
                .contentShape(Rectangle()).onTapGesture { pending = nil }
            VStack(spacing: 12) {
                Text(question(item)).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if choosing {
                    Text(tr("Lo zaino è pieno: quale lasci?", "Your backpack is full: which one do you drop?")).font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                    HStack(spacing: 10) { ForEach(droppable, id: \.self) { kind in leave(kind, enough: state.money + refund(kind) >= cost) } }
                }
                Text(choosing && dropping == nil ? tr("Costa \(cost) ossa meno il rimborso", "Costs \(cost) bones minus the refund")
                     : back > 0 ? tr("Costa \(cost) ossa · rimborso \(back) · te ne restano \(left)", "Costs \(cost) bones · refund \(back) · \(left) left")
                     : tr("Costa \(cost) ossa · te ne restano \(left)", "Costs \(cost) bones · \(left) left"))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.yellow)
                HStack(spacing: 12) {
                    answer("No", id: "purchase.no", highlighted: false) { pending = nil }
                    answer(tr("Sì", "Yes"), id: "purchase.yes", highlighted: true) { confirm(item) }
                        .disabled(choosing && dropping == nil).opacity(choosing && dropping == nil ? 0.4 : 1)
                }
            }
            .padding(choosing ? 14 : 20).frame(width: choosing ? 440 : 380)
            .background(Color(red: 0.10, green: 0.13, blue: 0.17), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ice.opacity(0.5), lineWidth: 1.5))
        }
    }

    private func leave(_ item: WeaponKind, enough: Bool) -> some View {
        Button { dropping = item } label: {
            VStack(spacing: 2) {
                WeaponArt(kind: item, upgrades: state.upgrades[item] ?? [], paint: paint(item)).frame(height: 62)
                Text(item.label).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(enough ? tr("Rimborso \(refund(item)) ossa", "Refund \(refund(item)) bones") : tr("Rimborso \(refund(item)): non basta", "Refund \(refund(item)): not enough"))
                    .font(.caption2.monospacedDigit()).foregroundStyle(enough ? Color.yellow : Color.white.opacity(0.6))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(8).frame(maxWidth: .infinity)
            .background(.white.opacity(dropping == item ? 0.18 : 0.07), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(dropping == item ? ice : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(SteadyButtonStyle()).disabled(!enough).opacity(enough ? 1 : 0.5)
        .accessibilityIdentifier("drop.\(item.rawValue)").accessibilityLabel(tr("Lascia \(item.label)", "Drop \(item.label)"))
        .accessibilityValue(dropping == item ? tr("scelta", "chosen") : "")
    }

    private func answer(_ title: String, id: String, highlighted: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(highlighted ? Color.black : Color.white)
                .background(highlighted ? ice : Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(SteadyButtonStyle()).accessibilityIdentifier(id)
    }

    private func question(_ item: Pending) -> String {
        switch item {
        case .weapon(let weapon): tr("Vuoi comprare \(weapon.label)?", "Buy \(weapon.label)?")
        case .refill(let weapon): tr("Vuoi comprare le munizioni per \(weapon.label)?", "Buy ammo for \(weapon.label)?")
        case .upgrade(let weapon, let upgrade): tr("Vuoi comprare \(upgrade.title(weapon)) per \(weapon.label)?", "Buy \(upgrade.title(weapon)) for \(weapon.label)?")
        }
    }

    private func price(of item: Pending) -> Int {
        switch item {
        case .weapon(let weapon): GhostShop.price(weapon)
        case .refill(let weapon): GhostShop.refillPrice(weapon)
        case .upgrade(let weapon, let upgrade): GhostShop.price(upgrade, on: weapon)
        }
    }

    private func confirm(_ item: Pending) {
        pending = nil
        switch item {
        case .weapon(let weapon): trial.buy(weapon, dropping: droppable.isEmpty ? nil : dropping)
        case .refill(let weapon): trial.buy(weapon)
        case .upgrade(let weapon, let upgrade): trial.upgrade(weapon, with: upgrade)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Label(shop ? tr("Cassa d’armi", "Weapon crate") : tr("Zaino", "Backpack"), systemImage: shop ? "shippingbox.fill" : "backpack.fill")
                .font(.title3.weight(.bold))
            Spacer()
            BoneTag(amount: state.money, size: 18).foregroundStyle(.yellow)
            Button { trial.closePanel() } label: {
                Text(tr("Torna al gioco", "Back to the game")).font(.subheadline.weight(.bold)).foregroundStyle(.black)
                    .padding(.horizontal, 16).padding(.vertical, 7).background(ice, in: Capsule())
            }.accessibilityIdentifier("armory.close")
        }
    }

    // MARK: - Elenco

    private var list: some View {
        ScrollViewReader { scroll in ScrollView {
            VStack(spacing: 6) {
                ForEach(kinds, id: \.self) { item in
                    Button {
                        chosen = item
                        // Mentre la si guarda il modello si prepara, e all'acquisto e' gia' in mano.
                        WeaponRig.preload(item)
                    } label: { cell(item) }
                        .buttonStyle(SteadyButtonStyle()).accessibilityIdentifier("armory.\(item.rawValue)")
                        .accessibilityLabel(item.label)
                }
                if !shop {
                    ForEach(state.owned.count..<(Arsenal.bought + 1), id: \.self) { _ in
                        Text(tr("Posto libero", "Empty slot")).font(.subheadline).foregroundStyle(.white.opacity(0.45))
                            .frame(maxWidth: .infinity, minHeight: 66)
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.2), style: .init(lineWidth: 1, dash: [5])))
                    }
                }
            }.padding(1)
        }.scrollIndicators(.hidden)
            // Appena comprata sale fra le tue: l'elenco la segue, o sembrerebbe sparita.
            .onChange(of: state.owned) { withAnimation { scroll.scrollTo(kind, anchor: .center) } }
        }
    }

    private func cell(_ item: WeaponKind) -> some View {
        let mine = state.owned.contains(item), open = mine || unlocked.contains(item)
        return HStack(spacing: 6) {
            WeaponArt(kind: item, upgrades: state.upgrades[item] ?? [], paint: paint(item)).frame(width: 100, height: 50)
                .opacity(open ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).font(.subheadline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
                if item == state.weapon {
                    Text(tr("In mano", "In hand")).font(.caption.weight(.semibold)).foregroundStyle(ice)
                } else if mine {
                    Text(shop ? tr("Nello zaino", "In backpack") : state.supplies[item] ?? "").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                } else if !open {
                    Label(tr("Bloccata", "Locked"), systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                } else {
                    BoneTag(amount: GhostShop.price(item), size: 12)
                        .foregroundStyle(state.money >= GhostShop.price(item) ? Color.yellow : Color.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8).frame(minHeight: 66)
        .background(.white.opacity(mine ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(item == kind ? ice : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }

    // MARK: - Scheda

    private var detail: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(kind.label).font(.title2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("armory.name")
                    Text(owned ? "\(Self.mode(kind.configuration.mode)) · \(state.supplies[kind] ?? "")" : Self.mode(kind.configuration.mode))
                        .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.7))
                    WeaponArt(kind: kind, upgrades: mounted, paint: paint(kind)).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                VStack(spacing: 7) {
                    traits
                    Spacer(minLength: 0)
                    command
                }.frame(width: 226)
            }
            .padding(12)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            parts
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Nella cassa la tacca segna l'arma che si ha in mano: comprare senza un confronto e' tirare a indovinare.
    private var traits: some View {
        let sheet = WeaponTrait.sheet(kind, upgrades: mounted)
        let hand = WeaponTrait.sheet(state.weapon, upgrades: state.upgrades[state.weapon] ?? [])
        // Una riga sola per voce: in orizzontale l'altezza e' poca e il resto deve starci senza scorrere.
        return VStack(spacing: 4) {
            ForEach(Array(zip(sheet, hand)), id: \.0.id) { trait, mine in
                HStack(spacing: 6) {
                    Text(trait.name).foregroundStyle(.white.opacity(0.75)).frame(width: 66, alignment: .leading)
                    GeometryReader { box in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.15))
                            Capsule().fill(shop && kind != state.weapon && trait.level > mine.level + 0.005 ? Color.green : ice)
                                .frame(width: box.size.width * CGFloat(trait.level))
                            if shop && kind != state.weapon {
                                Rectangle().fill(.white).frame(width: 2, height: 10)
                                    .offset(x: box.size.width * CGFloat(mine.level) - 1)
                            }
                        }
                    }.frame(height: 5)
                    Text(trait.value).fontWeight(.bold).monospacedDigit().frame(width: 58, alignment: .trailing)
                }
                .font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(height: 16)
                .accessibilityElement(children: .combine)
            }
            if shop && kind != state.weapon {
                Text(tr("La tacca bianca è l’arma che hai in mano", "The white mark is the weapon in your hand")).font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    @ViewBuilder private var command: some View {
        if !owned && !unlocked.contains(kind) {
            Label(tr("Si sblocca nell’Armeria, dal menu", "Unlock it in the Armory, from the menu"), systemImage: "lock.fill").font(.caption.weight(.semibold))
                .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, minHeight: 38)
                .accessibilityIdentifier("shop.locked")
        } else if !owned {
            let price = GhostShop.price(kind)
            VStack(spacing: 3) {
                if !droppable.isEmpty {
                    Text(tr("Zaino pieno: sceglierai quale lasciare", "Backpack full: you’ll choose which one to drop")).font(.caption2).foregroundStyle(.orange)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                button(tr("Compra", "Buy"), bones: price, id: "shop.buy", enabled: budget >= price) {
                    dropping = nil
                    pending = .weapon(kind)
                }
            }
        } else {
            HStack(spacing: 8) {
                if shop && kind != .p9 {
                    let full = state.stocked.contains(kind)
                    let price = GhostShop.refillPrice(kind)
                    button(full ? tr("Colpi al completo", "Ammo full") : tr("Munizioni", "Ammo"), bones: full ? nil : price, id: "shop.refill",
                           enabled: !full && state.money >= price) { pending = .refill(kind) }
                }
                if kind != state.weapon {
                    button(tr("Impugna", "Equip"), id: "armory.equip", enabled: true) { trial.equip(kind) }
                } else if !shop || kind == .p9 {
                    Text(tr("In mano", "In hand")).font(.subheadline.weight(.bold)).foregroundStyle(ice).frame(maxWidth: .infinity, minHeight: 38)
                }
            }
        }
    }

    private func button(_ title: String, bones: Int? = nil, id: String, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                if let bones { BoneTag(amount: bones, size: 15) }
            }
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(enabled ? Color.black : Color.white.opacity(0.55))
                .background(enabled ? Color.yellow : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(SteadyButtonStyle()).disabled(!enabled).accessibilityIdentifier(id)
    }

    // MARK: - Pezzi

    private var parts: some View {
        HStack(spacing: 6) {
            ForEach(WeaponUpgrade.available(kind), id: \.self) { upgrade in part(upgrade) }
        }.frame(height: 96)
    }

    private func part(_ upgrade: WeaponUpgrade) -> some View {
        let has = mounted.contains(upgrade)
        let price = GhostShop.price(upgrade, on: kind)
        let enabled = shop && owned && !has && state.money >= price
        return Button { pending = .upgrade(kind, upgrade) } label: {
            VStack(spacing: 2) {
                Text(upgrade.title(kind)).font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .top, spacing: 4) {
                    Text(upgrade.effect).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
                        .lineLimit(5).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if let image = ArtShelf.image("part_\(upgrade.rawValue)") {
                        Image(uiImage: image).resizable().scaledToFit().frame(width: 34, height: 40)
                    }
                }
                Text(has ? tr("Montato", "Fitted") : !shop ? tr("Non montato", "Not fitted")
                     : owned ? tr("\(price) ossa", "\(price) bones") : tr("\(price) ossa + arma", "\(price) bones + weapon"))
                    .font(.caption.weight(.bold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(has ? ice : enabled ? Color.yellow : Color.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(7).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(has ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(has ? ice.opacity(0.7) : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(SteadyButtonStyle()).disabled(!enabled)
        .accessibilityIdentifier("part.\(upgrade.rawValue)").accessibilityValue(has ? tr("montato", "fitted") : "")
    }

    private static func mode(_ mode: FireMode) -> String {
        switch mode {
        case .semi: tr("Colpo singolo", "Single shot")
        case .auto: tr("A raffica", "Full auto")
        case .burst(let count): tr("Raffica da \(count)", "\(count)-round burst")
        case .charge: tr("A carica", "Charged")
        }
    }
}
