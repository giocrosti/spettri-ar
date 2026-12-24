import CoreGraphics
import Foundation
import VectorARCore

/// Quanto e' fluida una partita e dove va il tempo: gli scatti si vedono solo sul
/// telefono, e senza numeri si tirerebbe a indovinare.
struct FrameMeter {
    private var frames = 0
    private var slow = 0
    private var slowAfterShot = 0
    private var total = 0.0
    private var sinceShot = 9.0
    private var updates = 0
    private var movement = 0.0
    private var cloth = 0.0
    private var drawing = 0.0
    private var shots = 0
    private var shooting = 0.0
    private var worstShot = 0.0
    /// L'arma del colpo piu' lento: dice dove cercare.
    private var worstWeapon: WeaponKind?
    private var whole = 0.0
    private var wholes = 0
    private var worst = 0.0
    private var main = 0.0

    /// `main` e' quanto ha lavorato il filo principale, nostro o di sistema.
    mutating func add(frame seconds: Double, main busy: Duration) {
        main += busy / .milliseconds(1)
        frames += 1
        total += seconds
        sinceShot += seconds
        guard seconds > 1.0 / 40 else { return }
        slow += 1
        if sinceShot < 0.25 { slowAfterShot += 1 }
    }

    mutating func add(movement: Duration, cloth: Duration, drawing: Duration) {
        updates += 1
        self.movement += movement / .milliseconds(1)
        self.cloth += cloth / .milliseconds(1)
        self.drawing += drawing / .milliseconds(1)
    }

    /// Tutto il nostro lavoro nel fotogramma: se resta basso e gli scatti ci sono,
    /// il limite sta nel disegno o nella ricostruzione della stanza, non nel gioco.
    mutating func add(whole: Duration) {
        let time = whole / .milliseconds(1)
        wholes += 1
        self.whole += time
        worst = max(worst, time)
    }

    mutating func add(shot: Duration, of kind: WeaponKind) {
        let time = shot / .milliseconds(1)
        shots += 1
        shooting += time
        if time > worstShot { worstShot = time; worstWeapon = kind }
        sinceShot = 0
    }

    var summary: String {
        guard frames > 0, total > 0, updates > 0 else { return "" }
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        let count = Double(updates)
        let rate = Int((Double(frames) / total).rounded())
        let afterShot = slow == 0 ? 0 : slowAfterShot * 100 / slow
        return "\(rate) fps · scatti \(slow * 100 / frames)% (\(afterShot)% dopo uno sparo) · ms: movimento "
            + "\(number(movement / count)), stoffa \(number(cloth / count)), disegno \(number(drawing / count)), "
            + "sparo \(number(shooting / Double(max(1, shots)))) max \(number(worstShot))\(worstWeapon.map { " " + $0.rawValue } ?? ""), "
            + "principale \(number(main / Double(frames))), "
            + "tutto \(number(whole / Double(max(1, wholes)))) max \(number(worst))"
    }
}

/// Quanto lavora il filo principale fra un'attesa e l'altra. Se e' poco e gli scatti restano, il
/// limite e' la scheda grafica: le due cose si curano in modo opposto.
@MainActor
final class MainLoad {
    private var observer: CFRunLoopObserver?
    private var woke = ContinuousClock.now
    private var busy = Duration.zero

    func start() {
        guard observer == nil else { return }
        let moments = CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue
        // Per ultimo, o resterebbe fuori il disegno dell'interfaccia.
        let created = CFRunLoopObserverCreateWithHandler(nil, moments, true, CFIndex.max) { [weak self] _, moment in
            MainActor.assumeIsolated {
                guard let self else { return }
                if moment == .afterWaiting { self.woke = .now } else { self.busy += self.woke.duration(to: .now) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), created, .commonModes)
        observer = created
        woke = .now
    }

    func stop() {
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
    }

    /// Il lavoro dall'ultima domanda.
    func take() -> Duration {
        defer { busy = .zero }
        return busy
    }
}

/// Abbassa la definizione dell'immagine quando il telefono non sta al passo. Scende
/// soltanto: risalendo a meta' partita l'immagine pulserebbe.
struct Sharpness {
    /// Sotto quattro quinti si vede sfocato e, misurato sul telefono, non si guadagna fluidita'.
    private static let share: CGFloat = 0.8
    private static let window = 4.0
    private let full: CGFloat
    private(set) var scale: CGFloat
    private var time = 0.0
    private var frames = 0
    private var slow = 0
    private var bad = 0

    init(scale: CGFloat) {
        full = scale
        self.scale = scale
    }

    var label: String { "\(Int((scale / full * 100).rounded()))%" }

    /// Vero quando la definizione e' cambiata.
    mutating func add(frame seconds: Double) -> Bool {
        time += seconds
        frames += 1
        if seconds > 1.0 / 40 { slow += 1 }
        guard time >= Self.window else { return false }
        // Due finestre di fila: un singolo inciampo non deve costare nitidezza.
        bad = Double(slow) > 0.12 * Double(frames) ? bad + 1 : 0
        time = 0
        frames = 0
        slow = 0
        guard bad >= 2, scale > full * Self.share else { return false }
        bad = 0
        scale = max(full * Self.share, scale - 0.3)
        return true
    }
}
