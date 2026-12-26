import SwiftUI
import VectorARCore

/// Privacy e condizioni, scritte da quello che l'app fa davvero: se cambia una, vanno cambiate, con PRIVACY.md
/// e App/PrivacyInfo.xcprivacy, che dicono le stesse cose a chi legge sul web e ad Apple.
enum LegalPage {
    case privacy, terms

    static let updated = tr("Aggiornamento: 26 dicembre 2026", "Updated: 26 December 2026")
    static let contact = URL(string: "https://github.com/giocrosti/spettri-ar/issues")

    var title: String {
        switch self {
        case .privacy: tr("Privacy", "Privacy")
        case .terms: tr("Condizioni d’uso", "Terms of use")
        }
    }

    var parts: [(title: String, text: String)] {
        switch self {
        case .privacy: [
            (tr("In breve", "In short"),
             tr("Il gioco non raccoglie dati su di te. Non c’è un account, non c’è pubblicità e nessuno ti traccia. Quello che crei resta sul tuo iPhone.",
                "The game collects no data about you. There is no account, no advertising and no tracking. What you create stays on your iPhone.")),
            (tr("Fotocamera e LiDAR", "Camera and LiDAR"),
             tr("Servono a riconoscere la stanza e a farci entrare i fantasmi. Le immagini si usano al momento, sul telefono: non vengono salvate né inviate.",
                "They recognise your room and bring the ghosts into it. Images are used live, on the phone: they are never saved or sent.")),
            (tr("Movimento", "Motion"),
             tr("Il giroscopio orienta la visuale. Le sue misure non vengono salvate.",
                "The gyroscope turns your view. Its readings are not saved.")),
            (tr("Mappe della casa", "Maps of your home"),
             tr("Se salvi una mappa, sul telefono restano la forma delle stanze, i punti che servono a riconoscerle, gli ingressi e le casse. Le mappe non finiscono nei backup. Le elimini da Mappe, quando vuoi.",
                "If you save a map, your phone keeps the shape of the rooms, the points used to recognise them, the entrances and the crates. Maps are left out of backups. You can delete them from Maps at any time.")),
            (tr("Progressi", "Progress"),
             tr("Anime, sblocchi, record e impostazioni stanno sul telefono, e nel suo backup se lo hai attivato. Cancellando l’app si cancellano anche loro.",
                "Souls, unlocks, records and settings stay on the phone, and in its backup if you turned that on. Deleting the app deletes them too.")),
            (tr("Acquisti", "Purchases"),
             tr("I pagamenti li gestisce Apple: il gioco non vede né il tuo nome né la tua carta. Sul telefono resta solo il numero della ricevuta, per non accreditare due volte lo stesso acquisto.",
                "Apple handles payments: the game never sees your name or your card. Only the receipt number is kept on the phone, so the same purchase is never credited twice.")),
        ]
        case .terms: [
            (tr("Gioca in sicurezza", "Play safely"),
             tr("Ti muovi in una stanza vera guardando lo schermo. Libera il pavimento, non correre, stai lontano da scale, balconi e vetri e non giocare per strada. I bambini giochino con un adulto accanto. Se ti gira la testa, fermati.",
                "You move around a real room while looking at a screen. Clear the floor, don’t run, keep away from stairs, balconies and glass, and don’t play in the street. Children should play with an adult nearby. If you feel dizzy, stop.")),
            (tr("Anime e ossa", "Souls and bones"),
             tr("Sono monete del gioco: non hanno valore in denaro, non si cambiano, non si trasferiscono e valgono solo qui. Le ossa finiscono con la partita. Le anime restano sul telefono, ma si perdono se cancelli l’app senza un backup.",
                "They are game currency: they have no cash value, can’t be exchanged or transferred, and only work here. Bones end with the match. Souls stay on the phone, but are lost if you delete the app without a backup.")),
            (tr("Acquisti", "Purchases"),
             tr("Tutto quello che si sblocca si può ottenere anche giocando. Gli acquisti passano dall’App Store e per un rimborso ci si rivolge ad Apple, su reportaproblem.apple.com. Restano validi i diritti che ti dà la legge.",
                "Everything that can be unlocked can also be earned by playing. Purchases go through the App Store, and refunds are requested from Apple at reportaproblem.apple.com. Your legal rights are not affected.")),
            (tr("Licenza", "Licence"),
             tr("Per tutto il resto vale il contratto di licenza standard di Apple per le app.",
                "Apple’s standard licence agreement for apps covers everything else.")),
        ]
        }
    }
}

struct LegalScreen: View {
    let page: LegalPage

    var body: some View {
        Form {
            ForEach(page.parts, id: \.title) { part in
                Section(part.title) { Text(part.text).font(.callout) }
            }
            Section {
                if page == .terms, let url = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                    Link(tr("Licenza standard di Apple", "Apple’s standard licence"), destination: url)
                }
                if let contact = LegalPage.contact { Link(tr("Scrivi a chi ha fatto il gioco", "Contact the developer"), destination: contact) }
            } footer: { Text(LegalPage.updated) }
        }.tint(Theme.bone).navigationTitle(page.title)
    }
}
