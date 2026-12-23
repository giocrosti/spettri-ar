import SwiftUI
import VectorARCore

/// Gli autori dei modelli delle armi: la licenza chiede di nominarli, col collegamento e le modifiche.
struct CreditsScreen: View {
    private let models: [(kind: WeaponKind, author: String, page: String)] = [
        (.p9, "emran.bayati", "beretta-m9-d1200d9aa28f466484f7d3fdd7724e76"),
        (.m45, "8sianDude", "colt-government-model-1911-pre-series-70-d678acd79a3e48c7a390922192a3cc2f"),
        (.smg9, "Rotuma", "mp5-submachine-gun-a73b61932a0e4eecb5db5c63c158aa24"),
        (.pdw57, "Rotuma", "p90-82d8b9f1e02b48f9b012698dcfa3352b"),
        (.ar556, "Mateusz Woliński", "ar-15-style-rifle-50d33435445e439c95e3b36e9d4bd798"),
        (.ak762, "Vlasov Daniil", "akm-free-lowpoly-409c8845a8034f92b860fdff752dc2dc"),
        (.lx1, "SINNIK", "pistol-54c52df11e164b42992a7d418d99cd3f"),
        (.lxc, "DigitalTales", "sci-fi-rifle-m13-gaus-648847589fec4ecc9b91d7cdcc9c4d84"),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(models, id: \.page) { model in
                    if let url = URL(string: "https://sketchfab.com/3d-models/" + model.page) {
                        Link(destination: url) { LabeledContent(model.kind.label, value: model.author) }
                    }
                }
            } header: {
                Text("Modelli delle armi")
            } footer: {
                Text("Da Sketchfab, con licenza Creative Commons Attribuzione 4.0. Per il gioco sono stati divisi in parti mobili, ripuliti dai marchi, alleggeriti e completati con mirini, calci e caricatori.")
            }
            Section {
                if let url = URL(string: "https://creativecommons.org/licenses/by/4.0/deed.it") {
                    Link("Testo della licenza", destination: url)
                }
            }
        }.navigationTitle("Crediti")
    }
}
