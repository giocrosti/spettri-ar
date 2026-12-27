import Foundation

/// Il buio lo fa il gioco sull'immagine: a luce spenta davvero ARKit perderebbe la posizione.
/// Entrano ondata e fase, escono quanta luce resta alla stanza e se la torcia e' accesa.
public struct Darkness: Sendable, Equatable {
    public enum Event: Sendable, Equatable { case flicker, blackout, torch }

    /// Dalla prima ondata a quella prima che salti la luce.
    static let dusk: [Float] = [0.70, 0.60, 0.50, 0.40]
    public static let night: Float = 0.12
    /// Nelle pause dopo che e' saltata: abbastanza da raggiungere le casse.
    public static let respite: Float = 0.45
    /// L'arma in mano non scende mai sotto questa luce.
    public static let hands: Float = 0.45
    /// Il tremolio copre gli ultimi secondi di pausa.
    public static let warning: Float = 3
    public static let torchDelay: Float = 1.5
    /// Dallo scatto dell'interruttore al primo fantasma: torcia accesa, poi quattro secondi per provarla.
    public static let grace: Float = torchDelay + 4
    /// Con mitra e minigun un lampo per colpo sarebbe una luce stroboscopica.
    public static let flashInterval: Float = 1.0 / 3
    private static let flickers: [Float] = [2.6, 1.3]
    private static let flickerLength: Float = 0.16
    private static let flashLength: Float = 0.12

    public private(set) var light: Float = 1
    public private(set) var torch = false
    /// Quanto un lampo di sparo rischiara ancora la stanza, da uno a zero.
    public private(set) var flash: Float = 0
    /// "Riduci effetti": niente lampi ne' tremolii.
    public var steady = false
    private var steadyLight: Float = 1
    private var flickered = 0
    private var flicker: Float = 0
    private var sinceBlackout: Float?
    private var sinceFlash: Float = .infinity

    public init() {}

    /// L'ondata in cui salta la luce. A Incubo prima: alla quinta non ci arriverebbe quasi nessuno.
    public static func blackout(_ level: GhostLevel) -> Int { level == .nightmare ? 3 : 5 }

    /// La luce a cui tende la stanza.
    public static func target(level: GhostLevel, wave: Int, phase: GhostMatch.Phase) -> Float {
        guard wave > 0, phase != .lost else { return 1 }
        guard wave >= blackout(level) else { return dusk[min(wave, dusk.count) - 1] }
        return phase == .pause ? respite : night
    }

    /// Quello che si vede, lampo compreso.
    public var shown: Float { min(1, light + flash * 0.35) }

    /// `wave` e' l'ultima ondata cominciata, `countdown` i secondi alla prossima.
    mutating func update(_ dt: Float, level: GhostLevel, wave: Int, phase: GhostMatch.Phase, countdown: Float) -> [Event] {
        guard dt.isFinite, dt > 0 else { return [] }
        var events: [Event] = []
        let target = Self.target(level: level, wave: wave, phase: phase)
        sinceFlash += dt
        flash = steady ? 0 : max(0, flash - dt / Self.flashLength)
        flicker = max(0, flicker - dt)

        if phase == .lost {
            torch = false
            sinceBlackout = nil
        } else if wave >= Self.blackout(level) {
            if sinceBlackout == nil, phase == .fighting {
                sinceBlackout = 0
                // Uno scatto, non una dissolvenza.
                steadyLight = target
                events.append(.blackout)
            }
            if let since = sinceBlackout {
                sinceBlackout = since + dt
                if !torch, since + dt >= Self.torchDelay {
                    torch = true
                    events.append(.torch)
                }
            }
        } else if wave == Self.blackout(level) - 1, phase == .pause, flickered < Self.flickers.count,
                  countdown <= Self.flickers[flickered] {
            flickered += 1
            if !steady { flicker = Self.flickerLength }
            events.append(.flicker)
        }
        let step = dt * 0.45
        steadyLight += min(step, max(-step, target - steadyLight))
        light = flicker > 0 ? steadyLight * 0.3 : steadyLight
        return events
    }

    /// Un colpo sparato.
    public mutating func shot() {
        guard !steady, sinceFlash >= Self.flashInterval else { return }
        sinceFlash = 0
        flash = 1
    }

    /// Quanta luce resta a un punto, dal centro dello schermo (in altezze) e dalla distanza in metri.
    /// Lo stesso conto lo rifa' `Dark.metal` per ogni pixel: cambiandolo qui va cambiato anche la'.
    public static func beam(offset: Float, distance: Float) -> Float {
        let edge = min(1, max(0, (0.45 - offset) / (0.45 - 0.22)))
        let cone = edge * edge * (3 - 2 * edge)
        let fall = 1 - 0.65 * min(1, max(0, (distance - 2) / 3))
        return cone * fall
    }

    /// La fotocamera schiarisce da sola, ma di sera una stanza resta piu' scura: senza correzione
    /// lo stesso 40% sembrerebbe un'altra ondata. `ambient` e' la stima di ARKit, 1000 di giorno in casa.
    public static func corrected(_ light: Float, ambient: Float?) -> Float {
        guard let ambient, ambient.isFinite, ambient > 0, light < 1 else { return light }
        let gain = min(1.5, max(0.8, pow(1000 / ambient, 0.3)))
        return min(1, light * gain)
    }
}
