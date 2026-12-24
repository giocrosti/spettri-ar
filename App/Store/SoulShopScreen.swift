import SwiftUI
import VectorARCore

/// I pacchetti di anime.
struct SoulShopScreen: View {
    @ObservedObject private var store = SoulStore.shared
    @State private var notice: String?

    var body: some View {
        MenuScreen {
            VStack(spacing: 12) {
                ScreenHeader(title: tr("Anime", "Souls"), plus: false)
                HStack(spacing: 12) { ForEach(Array(SoulPack.all.enumerated()), id: \.element.id) { index, pack in card(pack, index) } }
                    .buttonStyle(SteadyButtonStyle()).disabled(store.busy)
                Text(notice ?? tr("Tutto si sblocca anche giocando: ogni fantasma e ogni ondata ti danno anime.",
                                  "Everything can be unlocked by playing: every ghost and every wave gives you souls."))
                    .font(.subheadline).foregroundStyle(notice == nil ? Color.white.opacity(0.75) : Theme.soul)
                    .lineLimit(2).multilineTextAlignment(.center).accessibilityIdentifier("shop.notice")
                if SoulStore.simulated {
                    Label(tr("Acquisti di prova: non paghi niente.", "Test purchases: you pay nothing."), systemImage: "hammer.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                }
            }
        }.task { await store.load() }
    }

    private func card(_ pack: SoulPack, _ index: Int) -> some View {
        Button { Task { await buy(pack) } } label: {
            VStack(spacing: 10) {
                // Un fantasmino in piu' a ogni pacchetto: si vede quale e' il grande prima di leggere.
                ZStack {
                    ForEach(0...index, id: \.self) { step in
                        SoulIcon(size: 36).offset(x: (CGFloat(step) - CGFloat(index) / 2) * 33, y: step % 2 == 0 ? 4 : -7)
                    }
                }.frame(maxHeight: .infinity)
                Text(pack.souls.grouped).font(.system(size: 30, weight: .heavy).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                Text(store.price(pack)).font(.headline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.red, in: RoundedRectangle(cornerRadius: 12))
            }
            .foregroundStyle(.white).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("\(pack.souls) anime a \(store.price(pack))", "\(pack.souls) souls for \(store.price(pack))"))
        .accessibilityIdentifier("pack.\(index)")
    }

    private func buy(_ pack: SoulPack) async {
        switch await store.buy(pack) {
        case .bought(let souls): notice = tr("Hai \(souls.grouped) anime in più.", "You got \(souls.grouped) more souls.")
        case .pending: notice = tr("Acquisto in attesa di approvazione: le anime arrivano appena confermato.", "Waiting for approval: souls arrive once it’s confirmed.")
        case .cancelled: notice = nil
        case .failed: notice = tr("Acquisto non riuscito. Riprova più tardi.", "Purchase failed. Try again later.")
        }
    }
}
