import SwiftUI
import VectorARCore

/// Come si gioca, in quattro passi tutti sulla stessa schermata: si legge in un'occhiata e si parte.
struct GuideScreen: View {
    let done: () -> Void

    var body: some View {
        MenuScreen {
            VStack(spacing: 12) {
                Text(tr("Come si gioca", "How to play")).font(Theme.title(28)).foregroundStyle(Theme.bone)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("guide.title")
                HStack(spacing: 10) {
                    step(1, tr("Scannerizza la stanza", "Scan the room"),
                         tr("Cammina piano e inquadra pavimento e pareti.", "Walk slowly and point at the floor and walls.")) { icon("viewfinder") }
                    step(2, tr("Scegli porte e finestre", "Pick doors and windows"),
                         tr("Da lì entrano i fantasmi.", "That’s where the ghosts come in.")) { DoorArt(hue: ProfileStore.shared.profile.door, alive: true) }
                    step(3, tr("Metti le casse", "Place the crates"),
                         tr("I fantasmi lasciano ossa: nelle casse ci compri le armi.", "Ghosts drop bones: spend them on weapons at the crates.")) { icon("shippingbox.fill") }
                    step(4, tr("Non farti prendere", "Don’t get caught"),
                         tr("Elimina più fantasmi che puoi. Se uno alza le braccia, fai un passo indietro.", "Banish as many ghosts as you can. If one raises its arms, step back.")) { icon("scope") }
                }
                Label(tr("Libera il pavimento e non correre: guardi lo schermo, non i mobili.",
                         "Clear the floor and don’t run: you’re watching the screen, not the furniture."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.7)
                Button(action: done) { WideLabel(title: tr("Ho capito", "Got it")) }
                    .buttonStyle(SteadyButtonStyle()).frame(maxWidth: 360).accessibilityIdentifier("guide.done")
            }
        }.preferredColorScheme(.dark)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 50, weight: .semibold)).foregroundStyle(Theme.bone)
    }

    private func step(_ number: Int, _ title: String, _ detail: String, @ViewBuilder art: () -> some View) -> some View {
        VStack(spacing: 8) {
            art().frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 6)
            Text(title).font(.headline).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8)
            Text(detail).font(.footnote).foregroundStyle(.white.opacity(0.78)).lineLimit(4, reservesSpace: true).minimumScaleFactor(0.8)
        }
        .multilineTextAlignment(.center).padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .topLeading) {
            Text("\(number)").font(.headline.weight(.black)).foregroundStyle(.white).frame(width: 30, height: 30)
                .background(Theme.red, in: Circle()).padding(9)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("guide.\(number)")
    }
}
