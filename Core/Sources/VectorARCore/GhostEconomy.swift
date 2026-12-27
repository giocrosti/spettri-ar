import Foundation

/// Quante ossa si hanno di solito: serve a dire quando si arriva a un'arma, e a non rimetterla fuori portata.
public enum GhostEconomy {
    /// Ossa dopo ogni ondata con la sola P9, colpi al corpo e senza comprare altro.
    public static func purse(level: GhostLevel = .hard, waves: Int) -> [Int] {
        let damage = WeaponKind.p9.configuration.damage
        var money = GhostMatch.startingMoney
        return (0..<max(0, waves)).map { index in
            let rules = WaveRules(level: level, wave: index + 1)
            for kind in rules.lineup {
                let shots = Int((rules.tuning(kind).health / damage - 0.0001).rounded(.up))
                money += shots * GhostMatch.reward(hit: kind) + GhostMatch.reward(kill: kind)
            }
            money += GhostMatch.bonus(index + 1)
            return money
        }
    }

    /// L'ondata di ogni arma a Difficile, per l'armeria.
    public static let usual: [WeaponKind: Int] = Dictionary(uniqueKeysWithValues: GhostShop.stock.compactMap { kind in
        wave(for: kind).map { (kind, $0) }
    })

    /// Dopo che ondata ci si puo' permettere l'arma.
    public static func wave(for kind: WeaponKind, level: GhostLevel = .hard) -> Int? {
        purse(level: level, waves: 12).firstIndex { $0 >= GhostShop.price(kind) }.map { $0 + 1 }
    }
}
