import Foundation
import simd

/// Una partita intera: ondate, soldi, armi, vita e urli in volo.
public struct GhostMatch: Sendable {
    public enum Phase: Sendable, Equatable { case pause, fighting, lost }
    public enum Event: Sendable, Equatable {
        case ghost(slot: Int, GhostEvent)
        case waveStarted(Int)
        case waveCleared(Int, bonus: Int)
        /// Da dove e' partito l'urlo: chi lo prende deve sapere da che parte girarsi.
        case screamHit(from: SIMD3<Float>)
        case light(Darkness.Event)
        /// Finito il tempo di prova di un'arma.
        case tasted
        /// Una granata scoppiata, coi fantasmi presi.
        case blast(at: SIMD3<Float>, hits: [Hit])
        case lost
    }
    public struct Hit: Sendable, Equatable {
        public let slot: Int
        public let point: SIMD3<Float>
        public let head: Bool
        public let killed: Bool
        /// Preso dalla scarica che salta, non dal colpo.
        public var chained = false
    }

    public static let firstPause: Float = 4
    public static let wavePause: Float = 15
    public static let startingMoney = 100
    /// Quanto dura la prova gratuita di un'arma.
    public static let tasteTime: Float = 60

    public let level: GhostLevel
    public let gates: [GhostGate]
    public private(set) var phase = Phase.pause
    public private(set) var wave = 0
    /// Secondi alla prossima ondata.
    public private(set) var countdown: Float
    public private(set) var horde: GhostHorde
    public private(set) var screams: [ScreamWave] = []
    public private(set) var health = SurvivorHealth()
    public private(set) var money: Int
    public private(set) var kills = 0
    /// Quel che conta per anime, obiettivi e record.
    public private(set) var tally = MatchTally()
    public var arsenal = Arsenal()
    /// Per le prove automatiche, che su una macchina lenta morirebbero prima di sparare.
    public var harmless = false
    public private(set) var grenades: [Grenade] = []
    private var grenadeCount = 0
    private var screamCount = 0
    private let interval: Float
    public var darkness = Darkness()
    /// Secondi di prova rimasti; assente in una partita vera.
    public private(set) var tasting: Float?

    public init(level: GhostLevel, gates: [GhostGate], money: Int = GhostMatch.startingMoney, skipping: Int = 0,
                interval: Float = GhostMatch.wavePause) {
        self.level = level
        self.gates = gates
        self.money = money
        self.interval = interval
        wave = max(0, skipping)
        countdown = Self.firstPause
        // Un'orda senza ingressi e' gia' finita: tiene il posto fino alla prima ondata.
        horde = GhostHorde(gates: [], rules: WaveRules(level: level, wave: 1))
    }

    /// Un minuto con un'arma non ancora sbloccata: niente danni, niente buio, e fuori dal profilo.
    public static func taste(_ kind: WeaponKind, gates: [GhostGate], seconds: Float = tasteTime) -> GhostMatch {
        var match = GhostMatch(level: .hard, gates: gates, money: GhostShop.price(kind), skipping: 1, interval: 2)
        _ = match.buy(kind)
        match.countdown = 1.5
        match.harmless = true
        match.tasting = seconds
        return match
    }

    /// `wall` dice dove nessun fantasma passa mai; `sight` risponde se dal punto si vede il giocatore; `reach` quanto e' libera una direzione.
    public mutating func update(_ dt: Float, player: SIMD3<Float>, sight: (SIMD3<Float>) -> Bool,
                                reach: (SIMD3<Float>, SIMD3<Float>, Float) -> Float,
                                wall: (SIMD2<Float>) -> Bool = { _ in false },
                                visible: (SIMD3<Float>) -> Bool = { _ in true },
                                guide: (SIMD2<Float>) -> SIMD2<Float>? = { _ in nil },
                                blocked: (SIMD2<Float>) -> Bool) -> [Event] {
        guard dt.isFinite, dt > 0 else { return [] }
        var events: [Event] = []
        if let left = tasting, phase != .lost {
            tasting = max(0, left - dt)
            if tasting == 0 {
                phase = .lost
                return [.tasted]
            }
        }
        if phase == .pause {
            countdown = max(0, countdown - dt)
            if countdown == 0 && !gates.isEmpty {
                wave += 1
                tally.wave = wave
                horde = nextHorde()
                phase = .fighting
                events.append(.waveStarted(wave))
            }
        }
        if tasting == nil {
            events += darkness.update(dt, level: level, wave: wave, phase: phase, countdown: countdown).map { .light($0) }
        }
        if phase != .lost { health.update(dt) }

        for (slot, event) in horde.update(dt, player: player, sight: sight, wall: wall, visible: visible, guide: guide,
                                                blocked: blocked) {
            events.append(.ghost(slot: slot, event))
            switch event {
            case .slap(let damage): hurt(damage)
            case .scream:
                guard let mouth = horde.slots[slot]?.mouth else { break }
                let axis = simd_normalize(player - mouth)
                let range: Float = 7
                let free = reach(mouth, axis, range)
                if let scream = ScreamWave(id: screamCount, origin: mouth, target: player,
                                           speed: horde.rules.screamSpeed, reach: min(range, free)) {
                    screams.append(scream)
                    screamCount += 1
                }
            default: break
            }
        }
        var flying: [ScreamWave] = []
        for var scream in screams {
            switch scream.update(dt, player: player) {
            case .flying: flying.append(scream)
            case .hit:
                hurt(horde.rules.screamDamage)
                events.append(.screamHit(from: scream.origin))
            case .spent: break
            }
        }
        screams = flying
        events += explode(dt, reach: reach)

        if health.dead && phase != .lost {
            phase = .lost
            events.append(.lost)
        }
        if phase == .fighting && horde.finished {
            let bonus = Self.bonus(wave)
            money += bonus
            tally.clear(wave)
            health.restore()
            phase = .pause
            countdown = interval
            events.append(.waveCleared(wave, bonus: bonus))
        }
        return events
    }

    /// I posti restano gli stessi fra le ondate: chi disegna si accorge del cambio dai seriali.
    private func nextHorde() -> GhostHorde {
        let dark = tasting == nil && wave == Darkness.blackout(level)
        var next = GhostHorde(gates: gates, rules: WaveRules(level: level, wave: wave), first: wave - 1,
                              delay: dark ? Darkness.grace : 0)
        next.carrySerials(from: horde)
        return next
    }

    private mutating func hurt(_ damage: Float) {
        guard phase != .lost, !harmless else { return }
        health.take(damage)
    }

    /// Salta l'attesa fra le ondate.
    public mutating func skipPause() {
        guard phase == .pause else { return }
        // Prima del buio il tremolio si vede comunque: e' l'avviso.
        let last = tasting == nil && wave == Darkness.blackout(level) - 1
        countdown = min(countdown, last ? Darkness.warning : 0.5)
    }

    /// Un colpo gia' partito. `cover` e' la distanza del primo ostacolo della stanza.
    public mutating func shoot(origin: SIMD3<Float>, direction: SIMD3<Float>, cover: Float?) -> [Hit] {
        guard phase != .lost else { return [] }
        let spec = arsenal.current.spec
        var paid: Set<Int> = []
        return shoot(origin: origin, direction: direction, cover: cover, spec: spec, paid: &paid)
    }

    /// Tutti i pallini di un colpo solo: ogni fantasma paga una volta, o una fucilata varrebbe otto colpi.
    public mutating func volley(origin: SIMD3<Float>, rays: [(direction: SIMD3<Float>, cover: Float?)]) -> [Hit] {
        guard phase != .lost else { return [] }
        let spec = arsenal.current.spec
        var paid: Set<Int> = []
        return rays.flatMap { shoot(origin: origin, direction: $0.direction, cover: $0.cover, spec: spec, paid: &paid) }
    }

    private mutating func shoot(origin: SIMD3<Float>, direction: SIMD3<Float>, cover: Float?, spec: WeaponSpec,
                                paid: inout Set<Int>) -> [Hit] {
        var hits: [Hit] = []
        for target in horde.intersections(origin: origin, direction: direction, range: spec.range, girth: spec.girth)
            .prefix(max(1, spec.penetration)) {
            // Piccola tolleranza: la mesh del LiDAR sborda di qualche centimetro.
            if let cover, cover < target.distance - 0.12 { break }
            let damage = spec.damage * spec.damageMultiplier(at: target.distance) * (target.head ? arsenal.current.headBonus : 1)
            hits.append(strike(target.slot, damage: damage, at: origin + direction * target.distance, head: target.head, paid: &paid))
        }
        return hits
    }

    /// La scarica salta dal fantasma colpito ai piu' vicini, un po' piu' debole a ogni salto.
    /// `clear` risponde se fra due punti non c'e' un muro.
    public mutating func arc(from first: Hit, clear: (SIMD3<Float>, SIMD3<Float>) -> Bool = { _, _ in true }) -> [Hit] {
        guard phase != .lost else { return [] }
        let spec = arsenal.current.spec
        var struck: Set<Int> = [first.slot]
        var paid = struck
        var hits: [Hit] = []
        var from = first.point
        var damage = spec.damage
        for _ in 0..<spec.jumps {
            guard let next = horde.around(from, radius: 2.8).first(where: { !struck.contains($0.slot) && clear(from, $0.point) }) else { break }
            struck.insert(next.slot)
            damage *= 0.8
            var hit = strike(next.slot, damage: damage, at: next.point, head: false, paid: &paid)
            hit.chained = true
            hits.append(hit)
            from = next.point
        }
        return hits
    }

    public mutating func launch(origin: SIMD3<Float>, direction: SIMD3<Float>) {
        guard phase != .lost else { return }
        grenades.append(Grenade(id: grenadeCount, origin: origin, direction: direction))
        grenadeCount += 1
    }

    private mutating func explode(_ dt: Float, reach: (SIMD3<Float>, SIMD3<Float>, Float) -> Float) -> [Event] {
        guard !grenades.isEmpty else { return [] }
        // Chi cambia arma con la granata in aria non deve cambiarle il danno.
        guard let spec = arsenal.weapons.first(where: { $0.kind == .gl40 })?.spec else { grenades = []; return [] }
        var events: [Event] = []
        var flying: [Grenade] = []
        for var grenade in grenades {
            let current = horde
            guard let place = grenade.update(dt, reach: reach, touch: { origin, direction, length in
                current.intersections(origin: origin, direction: direction, range: length, girth: 0.05).first?.distance
            }) else { flying.append(grenade); continue }
            var paid: Set<Int> = []
            var hits: [Hit] = []
            for target in horde.around(place, radius: spec.blastRadius) {
                let way = target.point - place
                let length = simd_length(way)
                // Un muro ferma lo scoppio; un palmo di margine per chi sta appoggiato a qualcosa.
                if length > 0.3, reach(place, way / length, length) < length - 0.25 { continue }
                hits.append(strike(target.slot, damage: spec.damage * (1 - 0.65 * target.distance / spec.blastRadius),
                                   at: target.point, head: false, paid: &paid))
            }
            events.append(.blast(at: place, hits: hits))
        }
        grenades = flying
        return events
    }

    private mutating func strike(_ slot: Int, damage: Float, at point: SIMD3<Float>, head: Bool, paid: inout Set<Int>) -> Hit {
        let kind = horde.slots[slot]?.kind ?? .shroud
        let killed = horde.hit(slot, damage: damage, head: head)
        // I fantasmini rendono poco: a prezzo pieno converrebbe lasciar vivo il rosso e raccogliere.
        if paid.insert(slot).inserted { money += Self.reward(hit: kind) }
        if killed {
            kills += 1
            tally.kill(kind, head: head)
            money += Self.reward(kill: kind) + (head && kind != .mini ? 40 : 0)
        }
        return Hit(slot: slot, point: point, head: head, killed: killed)
    }

    static func bonus(_ wave: Int) -> Int { 100 + 25 * wave }
    static func reward(hit kind: GhostKind) -> Int { kind == .mini ? 2 : 10 }
    static func reward(kill kind: GhostKind) -> Int {
        switch kind {
        case .shroud: 60
        case .screamer: 85
        case .crimson: 200
        case .mini: 10
        }
    }

    public mutating func buy(_ kind: WeaponKind, dropping: WeaponKind? = nil) -> Arsenal.Purchase {
        arsenal.buy(kind, dropping: dropping, money: &money)
    }

    public mutating func upgrade(_ kind: WeaponKind, with upgrade: WeaponUpgrade) -> Arsenal.Purchase {
        arsenal.upgrade(kind, with: upgrade, money: &money)
    }
}
