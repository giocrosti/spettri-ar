import Foundation
import simd

/// Una partita intera: ondate, soldi, armi, vita e urli in volo.
public struct GhostMatch: Sendable {
    public enum Phase: Sendable, Equatable { case pause, fighting, lost }
    public enum Event: Sendable, Equatable {
        case ghost(slot: Int, GhostEvent)
        case waveStarted(Int)
        case waveCleared(Int, bonus: Int)
        case screamHit
        case lost
    }
    public struct Hit: Sendable, Equatable {
        public let slot: Int
        public let distance: Float
        public let head: Bool
        public let killed: Bool
    }

    public static let firstPause: Float = 4
    public static let wavePause: Float = 15
    public static let startingMoney = 100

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
    public var arsenal = Arsenal()
    /// Per le prove automatiche, che su una macchina lenta morirebbero prima di sparare.
    public var harmless = false
    private var screamCount = 0
    private let interval: Float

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

    /// `wall` dice dove nessun fantasma passa mai; `sight` risponde se dal punto si vede il giocatore; `reach` quanto e' libera una direzione.
    public mutating func update(_ dt: Float, player: SIMD3<Float>, sight: (SIMD3<Float>) -> Bool,
                                reach: (SIMD3<Float>, SIMD3<Float>, Float) -> Float,
                                wall: (SIMD2<Float>) -> Bool = { _ in false },
                                visible: (SIMD3<Float>) -> Bool = { _ in true },
                                guide: (SIMD2<Float>) -> SIMD2<Float>? = { _ in nil },
                                blocked: (SIMD2<Float>) -> Bool) -> [Event] {
        guard dt.isFinite, dt > 0 else { return [] }
        var events: [Event] = []
        if phase == .pause {
            countdown = max(0, countdown - dt)
            if countdown == 0 && !gates.isEmpty {
                wave += 1
                horde = nextHorde()
                phase = .fighting
                events.append(.waveStarted(wave))
            }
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
                events.append(.screamHit)
            case .spent: break
            }
        }
        screams = flying

        if health.dead && phase != .lost {
            phase = .lost
            events.append(.lost)
        }
        if phase == .fighting && horde.finished {
            let bonus = 100 + 25 * wave
            money += bonus
            health.restore()
            phase = .pause
            countdown = interval
            events.append(.waveCleared(wave, bonus: bonus))
        }
        return events
    }

    /// I posti restano gli stessi fra le ondate: chi disegna si accorge del cambio dai seriali.
    private func nextHorde() -> GhostHorde {
        var next = GhostHorde(gates: gates, rules: WaveRules(level: level, wave: wave))
        next.carrySerials(from: horde)
        return next
    }

    private mutating func hurt(_ damage: Float) {
        guard phase != .lost, !harmless else { return }
        health.take(damage)
    }

    /// Salta l'attesa fra le ondate.
    public mutating func skipPause() {
        if phase == .pause { countdown = min(countdown, 0.5) }
    }

    /// Un colpo gia' partito. `cover` e' la distanza del primo ostacolo della stanza.
    public mutating func shoot(origin: SIMD3<Float>, direction: SIMD3<Float>, cover: Float?) -> [Hit] {
        guard phase != .lost else { return [] }
        let spec = arsenal.current.spec
        var hits: [Hit] = []
        for target in horde.intersections(origin: origin, direction: direction, range: spec.range).prefix(max(1, spec.penetration)) {
            // Piccola tolleranza: la mesh del LiDAR sborda di qualche centimetro.
            if let cover, cover < target.distance - 0.12 { break }
            let damage = spec.damage * spec.damageMultiplier(at: target.distance) * (target.head ? arsenal.current.headBonus : 1)
            let screamer = horde.slots[target.slot]?.kind == .screamer
            let killed = horde.hit(target.slot, damage: damage, head: target.head)
            money += 10
            if killed {
                kills += 1
                money += 60 + (target.head ? 40 : 0) + (screamer ? 25 : 0)
            }
            hits.append(Hit(slot: target.slot, distance: target.distance, head: target.head, killed: killed))
        }
        return hits
    }

    public mutating func buy(_ kind: WeaponKind) -> Arsenal.Purchase { arsenal.buy(kind, money: &money) }

    public mutating func upgrade(_ kind: WeaponKind, with upgrade: WeaponUpgrade) -> Arsenal.Purchase {
        arsenal.upgrade(kind, with: upgrade, money: &money)
    }
}
