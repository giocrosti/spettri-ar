import Foundation

/// Quel che si e' fatto in una partita, contato mentre succede.
public struct MatchTally: Sendable, Equatable, Codable {
    public var ghosts = 0
    public var screamers = 0
    public var crimsons = 0
    public var minis = 0
    public var heads = 0
    /// Ondate superate, e la piu' alta raggiunta.
    public var cleared = 0
    public var wave = 0
    /// Punti dai fantasmi e dalle ondate, prima di contare la difficolta'.
    public var points = 0
    public init() {}

    public var kills: Int { ghosts + screamers + crimsons + minis }

    mutating func kill(_ kind: GhostKind, head: Bool) {
        if head { heads += 1 }
        switch kind {
        case .shroud: ghosts += 1; points += 1
        case .screamer: screamers += 1; points += 2
        case .crimson: crimsons += 1; points += 5
        // Niente anime dai fantasmini: converrebbe tenere vivo il rosso e raccogliere.
        case .mini: minis += 1
        }
    }

    mutating func clear(_ wave: Int) {
        cleared += 1
        points += 2 + 2 * wave
    }

    public func souls(_ level: GhostLevel) -> Int {
        let share: Float = switch level {
        case .normal: 0.7
        case .hard: 1
        case .nightmare: 1.5
        }
        return Int((Float(points) * share + 0.001).rounded(.down))
    }
}

/// Un obiettivo del giorno.
public struct DailyGoal: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable { case kills, heads, screamers, wave, cleared }
    public let id: Int
    public let kind: Kind
    public let target: Int
    public let reward: Int

    public var title: String {
        switch kind {
        case .kills: tr("Elimina \(target) fantasmi", "Banish \(target) ghosts")
        case .heads: tr("Elimina \(target) fantasmi alla testa", "Banish \(target) ghosts with headshots")
        case .screamers: tr("Elimina \(target) urlatori", "Banish \(target) screamers")
        case .wave: tr("Arriva all’ondata \(target)", "Reach wave \(target)")
        case .cleared: tr("Supera \(target) ondate", "Clear \(target) waves")
        }
    }

    public func progress(_ day: MatchTally) -> Int {
        let done = switch kind {
        case .kills: day.kills
        case .heads: day.heads
        case .screamers: day.screamers
        case .wave: day.wave
        case .cleared: day.cleared
        }
        return min(target, done)
    }

    /// Tre al giorno, uno facile, uno medio e uno impegnativo: gli stessi per tutta la giornata.
    public static func of(day: Int) -> [DailyGoal] {
        let easy: [(Kind, Int)] = [(.kills, 30), (.wave, 4), (.cleared, 4)]
        let middle: [(Kind, Int)] = [(.heads, 12), (.kills, 70), (.screamers, 4)]
        let tough: [(Kind, Int)] = [(.wave, 7), (.screamers, 10), (.cleared, 10), (.heads, 30)]
        // Numeri primi fra loro: le terne non si ripetono per settimane.
        let turn = abs(day)
        return [(easy, 10, 1), (middle, 15, 5), (tough, 25, 7)].enumerated().map { index, group in
            let (kind, target) = group.0[(turn / group.2 + index + turn % 31) % group.0.count]
            return DailyGoal(id: index, kind: kind, target: target, reward: group.1)
        }
    }

    /// Il giorno di calendario come numero, da non confondere con un conto di secondi: conta la mezzanotte di chi gioca.
    public static func day(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }
}

/// Tutto quel che resta fra una partita e l'altra.
public struct PlayerProfile: Sendable, Equatable, Codable {
    public private(set) var souls = 0
    public private(set) var weapons: Set<WeaponKind> = SoulPrice.free
    public private(set) var paints: Set<WeaponPaint> = [.original]
    public private(set) var gloves: Set<GloveStyle> = [.standard]
    public private(set) var doors: Set<DoorHue> = [.blood]
    public private(set) var painted: [WeaponKind: WeaponPaint] = [:]
    public private(set) var glove = GloveStyle.standard
    public private(set) var door = DoorHue.blood
    /// L'ondata piu' alta per difficolta'.
    public private(set) var records: [String: Int] = [:]
    public private(set) var matches = 0
    public private(set) var totalKills = 0
    private var today = 0
    public private(set) var day = MatchTally()
    public private(set) var claimed: Set<Int> = []
    /// Acquisti gia' accreditati: l'App Store puo' consegnare la stessa ricevuta piu' volte.
    private var receipts: Set<String> = []
    /// Uno: M45 e P9 sono le sole gratuite.
    private var edition = 1

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case souls, weapons, paints, gloves, doors, painted, glove, door, records, matches, totalKills, today, day, claimed, receipts, edition
    }

    /// Un campo che manca o non si capisce vale il suo inizio: perdere una vernice si perdona, perdere tutto no.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ type: T.Type = T.self) -> T? { (try? values.decodeIfPresent(T.self, forKey: key)) ?? nil }
        func set<T: RawRepresentable & Hashable>(_ key: CodingKeys, _ start: Set<T>) -> Set<T> where T.RawValue == String {
            start.union((read(key, [String].self) ?? []).compactMap(T.init(rawValue:)))
        }
        souls = max(0, read(.souls) ?? 0)
        weapons = set(.weapons, SoulPrice.free)
        // Con tutto sbloccato non si toglie niente: li' le due armi non erano un regalo.
        if (read(.edition) ?? 0) < 1, weapons.count < WeaponKind.allCases.count { weapons.subtract(SoulPrice.onceFree) }
        paints = set(.paints, [.original])
        gloves = set(.gloves, [.standard])
        doors = set(.doors, [.blood])
        for (kind, paint) in read(.painted, [String: String].self) ?? [:] {
            if let kind = WeaponKind(rawValue: kind), let paint = WeaponPaint(rawValue: paint) { painted[kind] = paint }
        }
        glove = read(.glove, String.self).flatMap(GloveStyle.init(rawValue:)) ?? .standard
        door = read(.door, String.self).flatMap(DoorHue.init(rawValue:)) ?? .blood
        records = read(.records) ?? [:]
        matches = read(.matches) ?? 0
        totalKills = read(.totalKills) ?? 0
        today = read(.today) ?? 0
        day = read(.day) ?? MatchTally()
        claimed = read(.claimed) ?? []
        receipts = read(.receipts) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(souls, forKey: .souls)
        try values.encode(weapons.map(\.rawValue).sorted(), forKey: .weapons)
        try values.encode(paints.map(\.rawValue).sorted(), forKey: .paints)
        try values.encode(gloves.map(\.rawValue).sorted(), forKey: .gloves)
        try values.encode(doors.map(\.rawValue).sorted(), forKey: .doors)
        try values.encode(Dictionary(uniqueKeysWithValues: painted.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: .painted)
        try values.encode(glove.rawValue, forKey: .glove)
        try values.encode(door.rawValue, forKey: .door)
        try values.encode(records, forKey: .records)
        try values.encode(matches, forKey: .matches)
        try values.encode(totalKills, forKey: .totalKills)
        try values.encode(today, forKey: .today)
        try values.encode(day, forKey: .day)
        try values.encode(claimed, forKey: .claimed)
        try values.encode(receipts, forKey: .receipts)
        try values.encode(edition, forKey: .edition)
    }

    // MARK: - Guadagni

    public var bestWave: Int { records.values.max() ?? 0 }

    /// Aggiunge quel che e' successo dall'ultima volta: `before` e' il conto gia' versato della stessa partita.
    /// Restituisce le anime guadagnate.
    @discardableResult
    public mutating func earn(_ now: MatchTally, since before: MatchTally, level: GhostLevel, today: Int) -> Int {
        refresh(today: today)
        if before == MatchTally() && now != before { matches += 1 }
        let gained = max(0, now.souls(level) - before.souls(level))
        souls += gained
        totalKills += now.kills - before.kills
        records[level.rawValue] = max(records[level.rawValue] ?? 0, now.wave)
        day.ghosts += now.ghosts - before.ghosts
        day.screamers += now.screamers - before.screamers
        day.crimsons += now.crimsons - before.crimsons
        day.minis += now.minis - before.minis
        day.heads += now.heads - before.heads
        day.cleared += now.cleared - before.cleared
        day.wave = max(day.wave, now.wave)
        return gained
    }

    /// A mezzanotte gli obiettivi ricominciano.
    public mutating func refresh(today: Int) {
        guard today != self.today else { return }
        self.today = today
        day = MatchTally()
        claimed = []
    }

    public var goals: [DailyGoal] { DailyGoal.of(day: today) }
    public func reached(_ goal: DailyGoal) -> Bool { goal.progress(day) >= goal.target }
    /// Quanti premi aspettano di essere ritirati.
    public var waitingRewards: Int { goals.filter { reached($0) && !claimed.contains($0.id) }.count }

    @discardableResult
    public mutating func claim(_ goal: DailyGoal) -> Bool {
        guard goals.contains(goal), reached(goal), claimed.insert(goal.id).inserted else { return false }
        souls += goal.reward
        return true
    }

    /// Accredita un acquisto. Falso se quella ricevuta era gia' stata contata.
    @discardableResult
    public mutating func credit(_ pack: SoulPack, receipt: String) -> Bool {
        guard receipts.insert(receipt).inserted else { return false }
        souls += pack.souls
        return true
    }

    // MARK: - Sblocchi

    private mutating func pay(_ price: Int) -> Bool {
        guard souls >= price else { return false }
        souls -= price
        return true
    }

    @discardableResult
    public mutating func unlock(_ kind: WeaponKind) -> Bool {
        guard !weapons.contains(kind), pay(SoulPrice.unlock(kind)) else { return false }
        weapons.insert(kind)
        return true
    }

    @discardableResult
    public mutating func unlock(_ paint: WeaponPaint) -> Bool {
        guard !paints.contains(paint), pay(paint.price) else { return false }
        paints.insert(paint)
        return true
    }

    @discardableResult
    public mutating func unlock(_ style: GloveStyle) -> Bool {
        guard !gloves.contains(style), pay(style.price) else { return false }
        gloves.insert(style)
        return true
    }

    @discardableResult
    public mutating func unlock(_ hue: DoorHue) -> Bool {
        guard !doors.contains(hue), pay(hue.price) else { return false }
        doors.insert(hue)
        return true
    }

    public func paint(_ kind: WeaponKind) -> WeaponPaint { painted[kind] ?? .original }
    public mutating func use(_ paint: WeaponPaint, on kind: WeaponKind) { if paints.contains(paint) { painted[kind] = paint } }
    public mutating func wear(_ style: GloveStyle) { if gloves.contains(style) { glove = style } }
    public mutating func use(_ hue: DoorHue) { if doors.contains(hue) { door = hue } }

    // MARK: - Sviluppo

    public mutating func give(_ amount: Int) { souls = max(0, souls + amount) }
    public mutating func unlockEverything() {
        weapons = Set(WeaponKind.allCases)
        paints = Set(WeaponPaint.allCases)
        gloves = Set(GloveStyle.allCases)
        doors = Set(DoorHue.allCases)
    }
}
