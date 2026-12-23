import XCTest

final class VectorARUITests: XCTestCase {
    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
        // I menu sono orizzontali da subito, anche col telefono in piedi.
        XCTAssertTrue(app.buttons["home.play"].waitForExistence(timeout: 20))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testCameraModeExplainsMissingLidar() {
        let app = launch()
        let play = app.buttons["home.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 20))
        play.tap()
        let message = app.staticTexts["ghost.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        #if targetEnvironment(simulator)
        let lidar = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'LiDAR'"), object: message)
        XCTAssertEqual(XCTWaiter.wait(for: [lidar], timeout: 10), .completed)
        #endif
        app.buttons["ghost.exit"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
    }

    /// Il fantasma entra dal varco e muore con due colpi, non con uno.
    @MainActor
    func testTwoShotsStopTheGhost() {
        let app = launch(["-GhostTest", "-SingleGhost"])
        let room = app.buttons["home.virtual"]
        XCTAssertTrue(room.waitForExistence(timeout: 20))
        room.tap()
        XCUIDevice.shared.orientation = .landscapeRight
        defer { XCUIDevice.shared.orientation = .portrait }
        let sample = app.buttons["ghost.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20))
        sample.tap()
        let start = app.buttons["ghost.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        capture("Ingresso")
        start.tap()
        let message = app.staticTexts["ghost.message"]
        let inside = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'colpi l'"), object: message)
        XCTAssertEqual(XCTWaiter.wait(for: [inside], timeout: 60), .completed)
        capture("Fantasma")
        let fire = app.descendants(matching: .any)["ghost.fire"]
        let kills = app.descendants(matching: .any)["ghost.kills"]
        XCTAssertTrue(fire.waitForExistence(timeout: 5))
        fire.press(forDuration: 0.15)
        XCTAssertEqual(kills.value as? String, "0")
        fire.press(forDuration: 0.15)
        let killed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: kills)
        XCTAssertEqual(XCTWaiter.wait(for: [killed], timeout: 10), .completed)
        capture("Eliminato")
        let money = app.descendants(matching: .any)["ghost.money"]
        XCTAssertGreaterThan(Int(money.value as? String ?? "") ?? 0, 100)
    }

    /// Ondata avanzata nella stanza di prova: cassa, arma automatica, urlatori.
    @MainActor
    func testShopAndScreamers() {
        let app = launch(["-GhostTest", "-LateWave"])
        let room = app.buttons["home.virtual"]
        XCTAssertTrue(room.waitForExistence(timeout: 20))
        room.tap()
        XCUIDevice.shared.orientation = .landscapeRight
        defer { XCUIDevice.shared.orientation = .portrait }
        let sample = app.buttons["ghost.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20))
        sample.tap()
        let start = app.buttons["ghost.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        capture("Preparazione")
        start.tap()
        let crate = app.buttons["ghost.shop"]
        XCTAssertTrue(crate.waitForExistence(timeout: 30))
        sleep(1)
        capture("Cassa nella stanza")
        crate.tap()
        let rifle = app.buttons["armory.ar556"]
        XCTAssertTrue(rifle.waitForExistence(timeout: 10))
        capture("Cassa")
        rifle.tap()
        // Prima il rifiuto: con No la domanda sparisce e l'arma resta da comprare.
        app.buttons["shop.buy"].tap()
        let yes = app.buttons["purchase.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        capture("Conferma")
        app.buttons["purchase.no"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: yes)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["shop.buy"].waitForExistence(timeout: 5))
        app.buttons["shop.buy"].tap()
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        yes.tap()
        for part in ["sight", "extendedMagazine", "quickMagazine"] {
            let button = app.buttons["part.\(part)"]
            button.tap()
            XCTAssertTrue(yes.waitForExistence(timeout: 5))
            yes.tap()
            let mounted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'montato'"), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [mounted], timeout: 5), .completed)
        }
        capture("Cassa coi pezzi")
        // La schermata deve stare tutta fra i bordi, anche con le armi da confrontare.
        app.buttons["armory.ak762"].tap()
        XCTAssertTrue(app.frame.contains(app.buttons["armory.close"].frame))
        XCTAssertTrue(app.frame.contains(app.buttons["part.stock"].frame))
        capture("Confronto")
        app.buttons["armory.close"].tap()
        XCTAssertTrue(app.buttons["ghost.switch"].waitForExistence(timeout: 10))
        sleep(1)
        capture("Fucile in mano")
        app.buttons["ghost.backpack"].tap()
        let pistol = app.buttons["armory.p9"]
        XCTAssertTrue(pistol.waitForExistence(timeout: 5))
        capture("Zaino")
        pistol.tap()
        app.buttons["armory.equip"].tap()
        app.buttons["armory.close"].tap()
        let weapon = app.staticTexts["ghost.weapon"]
        XCTAssertTrue(weapon.label.contains("P9"))
        app.buttons["ghost.switch"].tap()
        // In pausa il conto alla rovescia non deve scendere.
        app.buttons["ghost.pause"].tap()
        let resume = app.buttons["pause.resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        capture("Pausa")
        resume.tap()
        XCTAssertTrue(app.buttons["ghost.pause"].waitForExistence(timeout: 5))

        let aim = app.descendants(matching: .any)["ghost.aim"]
        aim.tap()
        let aiming = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'attiva'"), object: aim)
        XCTAssertEqual(XCTWaiter.wait(for: [aiming], timeout: 5), .completed)
        let fire = app.descendants(matching: .any)["ghost.fire"]
        let kills = app.descendants(matching: .any)["ghost.kills"]
        let message = app.staticTexts["ghost.message"]
        var screamed = false
        for _ in 0..<60 where !screamed {
            fire.press(forDuration: 0.8)
            screamed = message.label.contains("Urlatore")
        }
        XCTAssertTrue(screamed)
        for step in 1...5 { capture("Urlatore \(step)") }
        // Il primo urlatore e' il quinto a entrare e ne stanno in piedi quattro: basta un'uccisione.
        XCTAssertGreaterThanOrEqual(Int(kills.value as? String ?? "") ?? 0, 1)
        aim.tap()
        app.buttons["ghost.reload"].tap()
        for step in 1...5 { capture("Ricarica \(step)") }
        app.buttons["ghost.switch"].tap()
        // L'arma sale in mano in mezzo secondo: prima si fotograferebbe il passaggio.
        Thread.sleep(forTimeInterval: 0.9)
        capture("Cambio arma")
    }

    @MainActor
    func testSettings() {
        let app = launch()
        let link = app.buttons["home.settings"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        capture("Menu")
        link.tap()
        XCTAssertTrue(app.navigationBars["Impostazioni"].waitForExistence(timeout: 5))
        capture("Impostazioni")
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
    }
}
