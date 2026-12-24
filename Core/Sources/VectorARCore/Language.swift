import Foundation

/// Italiano o inglese, scelti da iOS fra le lingue dell'app: si cambiano dalle impostazioni del telefono.
public enum GameLanguage {
    public static let italian = Bundle.main.preferredLocalizations.first?.hasPrefix("it") ?? true
}

/// Le due versioni stanno accanto nel codice: chi cambia una frase vede subito l'altra.
public func tr(_ italian: String, _ english: String) -> String { GameLanguage.italian ? italian : english }
