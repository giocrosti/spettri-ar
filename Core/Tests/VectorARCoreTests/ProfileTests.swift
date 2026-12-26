import XCTest
import simd
@testable import VectorARCore

final class ProfileTests: XCTestCase {
    private func tally(ghosts: Int, screamers: Int = 0, waves: Int) -> MatchTally {
        var result = MatchTally()
        for index in 0..<ghosts { result.kill(.shroud, head: index % 4 == 0) }
        for _ in 0..<screamers { result.kill(.screamer, head: false) }
        for wave in 1...max(1, waves) { result.wave = wave; if wave < waves { result.clear(wave) } }
        return result
    }

    /// La partita di riferimento dell'utente: 56 fantasmi, ondata 6 a Difficile, circa cento anime.
    func testAUsualMatchPaysAboutAHundredSouls() {
        let match = tally(ghosts: 50, screamers: 6, waves: 6)
        XCTAssertEqual(match.kills, 56)
        XCTAssertTrue((90...115).contains(match.souls(.hard)), "\(match.souls(.hard))")
        XCTAssertLessThan(match.souls(.normal), match.souls(.hard))
        XCTAssertGreaterThan(match.souls(.nightmare), match.souls(.hard))
        // La prima arma dopo circa cinque partite, le ultime dopo mesi.
        let first = SoulPrice.unlock(SoulPrice.locked[0]) / match.souls(.hard)
        XCTAssertTrue((4...5).contains(first), "\(first)")
        XCTAssertGreaterThan(SoulPrice.unlock(.vx6) / match.souls(.hard), 200)
    }

    func testMinisGiveNoSouls() {
        var match = MatchTally()
        for _ in 0..<50 { match.kill(.mini, head: false) }
        XCTAssertEqual(match.souls(.nightmare), 0)
        XCTAssertEqual(match.kills, 50)
    }

    func testEarningInStepsEqualsEarningAtOnce() {
        let whole = tally(ghosts: 37, screamers: 5, waves: 5)
        let half = tally(ghosts: 11, screamers: 2, waves: 3)
        for level in GhostLevel.allCases {
            var once = PlayerProfile(), steps = PlayerProfile()
            once.earn(whole, since: MatchTally(), level: level, today: 20_270_101)
            steps.earn(half, since: MatchTally(), level: level, today: 20_270_101)
            steps.earn(whole, since: half, level: level, today: 20_270_101)
            steps.earn(whole, since: whole, level: level, today: 20_270_101)
            XCTAssertEqual(once.souls, steps.souls)
            XCTAssertEqual(once.matches, 1)
            XCTAssertEqual(steps.matches, 1)
            XCTAssertEqual(steps.totalKills, whole.kills)
            XCTAssertEqual(steps.day.kills, whole.kills)
            XCTAssertEqual(steps.bestWave, 5)
        }
    }

    func testUnlockingCostsSoulsOnce() {
        var profile = PlayerProfile()
        XCTAssertEqual(profile.weapons, [.p9, .m45])
        XCTAssertFalse(profile.unlock(.smg9))
        profile.give(1_000)
        XCTAssertTrue(profile.unlock(.smg9))
        XCTAssertFalse(profile.unlock(.smg9))
        XCTAssertEqual(profile.souls, 500)
        profile.use(.gold, on: .smg9)
        XCTAssertEqual(profile.paint(.smg9), .original)
        XCTAssertTrue(profile.unlock(.black))
        profile.use(.black, on: .smg9)
        XCTAssertEqual(profile.paint(.smg9), .black)
        XCTAssertEqual(profile.paint(.p9), .original)
        XCTAssertFalse(profile.unlock(.bones))
        profile.wear(.bones)
        XCTAssertEqual(profile.glove, .standard)
        XCTAssertEqual(profile.souls, 300)
    }

    func testAReceiptIsCreditedOnce() {
        var profile = PlayerProfile()
        let pack = SoulPack.all[1]
        XCTAssertTrue(profile.credit(pack, receipt: "42"))
        XCTAssertFalse(profile.credit(pack, receipt: "42"))
        XCTAssertEqual(profile.souls, 1_800)
        XCTAssertEqual(Set(SoulPack.all.map(\.id)).count, 4)
    }

    func testDailyGoalsLastADayAndPayOnce() throws {
        var profile = PlayerProfile()
        profile.refresh(today: 20_270_101)
        let goals = profile.goals
        XCTAssertEqual(goals.count, 3)
        XCTAssertEqual(goals, DailyGoal.of(day: 20_270_101))
        XCTAssertFalse(profile.claim(goals[0]))
        profile.earn(tally(ghosts: 200, screamers: 20, waves: 12), since: MatchTally(), level: .hard, today: 20_270_101)
        XCTAssertEqual(profile.waitingRewards, 3)
        let before = profile.souls
        XCTAssertTrue(profile.claim(goals[2]))
        XCTAssertFalse(profile.claim(goals[2]))
        XCTAssertEqual(profile.souls, before + goals[2].reward)
        profile.refresh(today: 20_270_102)
        XCTAssertEqual(profile.waitingRewards, 0)
        XCTAssertEqual(profile.day, MatchTally())
        // In un mese gli obiettivi cambiano davvero, e nello stesso giorno sono sempre diversi fra loro.
        var seen: Set<String> = []
        for day in 20_270_101...20_270_131 {
            let list = DailyGoal.of(day: day)
            XCTAssertEqual(Set(list.map(\.title)).count, 3)
            seen.insert(list.map(\.title).joined())
        }
        XCTAssertGreaterThan(seen.count, 8)
    }

    func testProfileSurvivesSavingAndDamage() throws {
        var profile = PlayerProfile()
        profile.give(20_000)
        profile.unlock(.sg12)
        profile.unlock(WeaponPaint.gold)
        profile.unlock(GloveStyle.gold)
        profile.unlock(DoorHue.violet)
        profile.use(.gold, on: .sg12)
        profile.wear(.gold)
        profile.use(DoorHue.violet)
        profile.credit(SoulPack.all[0], receipt: "1")
        profile.earn(tally(ghosts: 9, waves: 3), since: MatchTally(), level: .hard, today: 20_270_101)
        let data = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(PlayerProfile.self, from: data), profile)
        // Un pezzo illeggibile, o di una versione futura, non si porta dietro il resto.
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["glove"] = "spaziale"
        json["weapons"] = ["sg12", "boomerang"]
        json["records"] = 3
        let damaged = try JSONDecoder().decode(PlayerProfile.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(damaged.souls, profile.souls)
        XCTAssertEqual(damaged.glove, .standard)
        XCTAssertEqual(damaged.weapons, SoulPrice.free.union([.sg12]))
        XCTAssertEqual(damaged.paint(.sg12), .gold)
    }

    /// PDW-57 e AR-556 erano gratuite: chi viene da li' le deve sbloccare, ma una volta sola e senza perdere altro.
    func testTheTwoOnceFreeWeaponsAreLockedOnlyOnce() throws {
        var old = PlayerProfile()
        old.give(5_000)
        old.unlock(.sg12)
        func stripped(_ profile: PlayerProfile, adding: [String]) throws -> Data {
            var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
            json["edition"] = nil
            json["weapons"] = (json["weapons"] as? [String] ?? []) + adding
            return try JSONSerialization.data(withJSONObject: json)
        }
        var read = try JSONDecoder().decode(PlayerProfile.self, from: stripped(old, adding: ["pdw57", "ar556"]))
        XCTAssertEqual(read.weapons, [.p9, .m45, .sg12])
        XCTAssertEqual(read.souls, old.souls)
        XCTAssertTrue(read.unlock(.ar556))
        XCTAssertEqual(try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(read)).weapons, [.p9, .m45, .sg12, .ar556])
        old.unlockEverything()
        XCTAssertEqual(try JSONDecoder().decode(PlayerProfile.self, from: stripped(old, adding: [])).weapons.count, WeaponKind.allCases.count)
    }

    func testGlovesHaveEveryPart() {
        for style in GloveStyle.allCases { XCTAssertEqual(style.parts.count, 4) }
    }

    func testMatchCountsWhatHappens() throws {
        let player = SIMD3<Float>(0, 1.5, 3)
        let door = try XCTUnwrap(GhostGate(kind: .door, first: [-0.45, 1.2, 0], second: [0.45, 1.2, 0], viewer: player, floor: 0))
        var match = GhostMatch(level: .hard, gates: [door])
        match.harmless = true
        for _ in 0..<(60 * 90) where match.wave < 2 {
            _ = match.update(1.0 / 60, player: player, sight: { _ in true }, reach: { _, _, range in range }, blocked: { _ in false })
            for slot in match.horde.slots.indices where match.horde.slots[slot]?.phase == .hunting {
                match.arsenal = Arsenal()
                let chest = match.horde.slots[slot]!.pose.world([0, 0.9, 0])
                _ = match.shoot(origin: chest + [0, 0, 0.6], direction: [0, 0, -1], cover: nil)
            }
        }
        XCTAssertEqual(match.wave, 2)
        XCTAssertEqual(match.tally.kills, match.kills)
        XCTAssertEqual(match.tally.cleared, 1)
        XCTAssertEqual(match.tally.wave, 2)
        XCTAssertGreaterThanOrEqual(match.tally.points, match.kills + 4)
    }
}
