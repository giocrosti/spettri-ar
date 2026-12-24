import SwiftUI
import UIKit
import VectorARCore
import simd

/// Nero quasi pieno, rosso scuro per quel che si tocca, osso per le scritte: gli stessi del volto nel menu.
enum Theme {
    static let night = Color(red: 0.039, green: 0.047, blue: 0.063)
    static let panel = Color(red: 0.095, green: 0.105, blue: 0.130)
    static let red = Color(red: 0.56, green: 0.05, blue: 0.075)
    /// Lo stesso rosso per le cose che vengono dopo: pieno, o dietro si vedrebbe la stoffa.
    static let deepRed = Color(red: 0.36, green: 0.04, blue: 0.06)
    static let bone = Color(red: 0.93, green: 0.91, blue: 0.86)
    static let soul = Color(red: 0.42, green: 0.95, blue: 0.55)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .serif) }
}

extension Color {
    init(_ tone: SIMD3<Float>) { self.init(.sRGB, red: Double(tone.x), green: Double(tone.y), blue: Double(tone.z)) }
}

extension Int {
    /// 25.000 in italiano, 25,000 in inglese.
    var grouped: String {
        formatted(.number.grouping(.automatic).locale(Locale(identifier: GameLanguage.italian ? "it_IT" : "en_US")))
    }
}

/// Le immagini del gioco, tenute in memoria dopo la prima lettura.
@MainActor
enum ArtShelf {
    private static var images: [String: UIImage] = [:]

    static func image(_ name: String) -> UIImage? {
        if let image = images[name] { return image }
        let places = ["WeaponArt", "StoreArt"].compactMap { Bundle.main.url(forResource: name, withExtension: "png", subdirectory: $0) }
        guard let url = places.first ?? Bundle.main.url(forResource: name, withExtension: "png"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        images[name] = image
        return image
    }
}

/// Quello semplice di sistema scolorisce i pulsanti spenti, e un pezzo gia' montato sembrerebbe mancante.
struct SteadyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
}

/// Un'arma com'e' adesso: l'immagine di base, verniciata, e sopra i pezzi montati.
struct WeaponArt: View {
    let kind: WeaponKind
    var upgrades: Set<WeaponUpgrade> = []
    var paint = WeaponPaint.original

    var body: some View {
        ZStack {
            if paint == .original { picture(kind.rawValue) } else { painted }
            // Il mirino per ultimo: e' il piu' vicino a chi guarda.
            ForEach([WeaponUpgrade.stock, .extendedMagazine, .quickMagazine, .sight].filter(upgrades.contains), id: \.self) { upgrade in
                picture("\(kind.rawValue)_\(upgrade.rawValue)")
            }
        }.accessibilityHidden(true)
    }

    @ViewBuilder private var painted: some View {
        if let grey = ArtShelf.image("\(kind.rawValue)_grey") {
            let shape = Image(uiImage: grey).resizable().scaledToFit()
            if let camo = ArtShelf.image("camo_\(paint.rawValue)") {
                shape.overlay { Image(uiImage: camo).resizable().blendMode(.multiply) }.compositingGroup().mask { shape }
            } else {
                shape.colorMultiply(Color(paint.tone(0, 0)))
            }
        }
    }

    @ViewBuilder private func picture(_ name: String) -> some View {
        if let image = ArtShelf.image(name) { Image(uiImage: image).resizable().scaledToFit() }
    }
}

extension View {
    /// Un chiarore dietro alle immagini: armi e guanti neri sul fondo nero non si vedrebbero.
    func artStage(_ radius: CGFloat) -> some View {
        background {
            RadialGradient(colors: [.white.opacity(0.24), .white.opacity(0.03)], center: .center, startRadius: 0, endRadius: radius)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

/// Il guanto a strati: ognuno prende il colore della sua parte.
struct GloveArt: View {
    let style: GloveStyle

    var body: some View {
        ZStack {
            ForEach(Array(style.parts.enumerated()), id: \.offset) { index, part in
                if let image = ArtShelf.image("glove_\(index)") {
                    // Le immagini sono piccole: un po' di luce in piu', o i colori scuri sparirebbero nel fondo.
                    Image(uiImage: image).resizable().scaledToFit().colorMultiply(Color(simd_min(part.color * 1.25 + 0.03, SIMD3(repeating: 1))))
                }
            }
        }.accessibilityHidden(true)
    }
}

/// Una porta col contorno acceso.
struct DoorArt: View {
    let hue: DoorHue

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
        shape.fill(.black.opacity(0.65)).aspectRatio(0.48, contentMode: .fit)
            .overlay { shape.stroke(Color(hue.core), lineWidth: 4) }
            .shadow(color: Color(hue.core), radius: 9).shadow(color: Color(hue.core).opacity(0.7), radius: 20)
            .accessibilityHidden(true)
    }
}

/// L'anima: un fantasmino verde.
struct SoulIcon: View {
    var size: CGFloat = 20

    var body: some View {
        SoulShape().fill(Theme.soul, style: FillStyle(eoFill: true)).frame(width: size * 0.82, height: size)
            .shadow(color: Theme.soul.opacity(0.7), radius: size * 0.18).accessibilityHidden(true)
    }
}

private struct SoulShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        path.move(to: CGPoint(x: 0, y: h * 0.92))
        path.addLine(to: CGPoint(x: 0, y: w / 2))
        path.addArc(center: CGPoint(x: w / 2, y: w / 2), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: w, y: h * 0.92))
        for step in 0..<3 {
            let right = w * CGFloat(3 - step) / 3, left = w * CGFloat(2 - step) / 3
            path.addQuadCurve(to: CGPoint(x: left, y: h * 0.92), control: CGPoint(x: (right + left) / 2, y: step == 1 ? h * 1.10 : h * 0.70))
        }
        path.closeSubpath()
        for x in [0.32, 0.68] {
            path.addEllipse(in: CGRect(x: w * x - w * 0.09, y: h * 0.33, width: w * 0.18, height: h * 0.20))
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// Quante anime si hanno, e dove prenderne altre.
struct SoulChip: View {
    @ObservedObject private var store = ProfileStore.shared
    /// Nella schermata delle anime il + porterebbe dove si e' gia'.
    var plus = true

    var body: some View {
        if plus {
            NavigationLink { SoulShopScreen() } label: { chip }.buttonStyle(SteadyButtonStyle())
                .accessibilityLabel(tr("Anime", "Souls")).accessibilityValue("\(store.profile.souls)")
                .accessibilityIdentifier("souls")
        } else {
            chip.accessibilityElement(children: .ignore).accessibilityLabel(tr("Anime", "Souls"))
                .accessibilityValue("\(store.profile.souls)").accessibilityIdentifier("souls")
        }
    }

    private var chip: some View {
        HStack(spacing: 9) {
            SoulIcon(size: 22)
            Text(store.profile.souls.grouped).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                .contentTransition(.numericText()).animation(.snappy, value: store.profile.souls)
            if plus {
                Image(systemName: "plus").font(.subheadline.weight(.black)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(Theme.red, in: Circle())
            }
        }
        .padding(.leading, 14).padding(.trailing, plus ? 7 : 14).frame(height: 44)
        .background(Theme.panel, in: Capsule())
    }
}

/// Quante anime costa una cosa.
struct SoulTag: View {
    let amount: Int
    var size: CGFloat = 16
    var enough = true

    var body: some View {
        HStack(spacing: 5) {
            SoulIcon(size: size)
            Text(amount.grouped).font(.system(size: size, weight: .bold).monospacedDigit())
        }.foregroundStyle(enough ? Color.white : Color.white.opacity(0.6))
    }
}

/// La testata di tutte le schermate del menu.
struct ScreenHeader: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var souls = true
    var plus = true

    var body: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.bold)).frame(width: 46, height: 46)
                    .background(Theme.panel, in: Circle())
            }.buttonStyle(SteadyButtonStyle()).accessibilityLabel(tr("Indietro", "Back")).accessibilityIdentifier("back")
            Text(title).font(Theme.title(28)).foregroundStyle(Theme.bone).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if souls { SoulChip(plus: plus) }
        }
    }
}

/// Sfondo e regole comuni alle schermate del menu.
struct MenuScreen<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Theme.night.ignoresSafeArea()
            content.padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 6)
        }
        .foregroundStyle(.white)
        .navigationBarBackButtonHidden().toolbar(.hidden, for: .navigationBar).statusBarHidden()
    }
}

/// Il pulsante pieno, rosso se e' la cosa da fare e grigio se e' un'alternativa.
struct WideLabel: View {
    let title: String
    var icon: String?
    var souls: Int?
    var strong = true
    var height: CGFloat = 54

    var body: some View {
        HStack(spacing: 10) {
            if let icon { Image(systemName: icon).font(.headline) }
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            if let souls { SoulTag(amount: souls, size: 18) }
        }
        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: height)
        .foregroundStyle(.white)
        .background(strong ? Theme.red : Color.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }
}

/// Uno sblocco in attesa di un si': le anime non si spendono con un tocco solo.
struct SoulConfirmation: View {
    let question: String
    let price: Int
    let souls: Int
    let no: () -> Void
    let yes: () -> Void

    var body: some View {
        ZStack {
            // Toccare fuori vale come No: e' la scelta che non costa niente.
            Color.black.opacity(0.75).ignoresSafeArea().contentShape(Rectangle()).onTapGesture(perform: no)
            VStack(spacing: 16) {
                Text(question).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    SoulTag(amount: price, size: 20)
                    Text(tr("· te ne restano \((souls - price).grouped)", "· \((souls - price).grouped) left")).foregroundStyle(.white.opacity(0.75))
                }.font(.headline.monospacedDigit())
                HStack(spacing: 12) {
                    Button(action: no) { WideLabel(title: "No", strong: false) }.accessibilityIdentifier("unlock.no")
                    Button(action: yes) { WideLabel(title: tr("Sblocca", "Unlock")) }.accessibilityIdentifier("unlock.yes")
                }.buttonStyle(SteadyButtonStyle())
            }
            .padding(22).frame(width: 410)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}
