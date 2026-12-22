import XCTest

final class VectorARUITests: XCTestCase {
    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += arguments
        app.launch()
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
        XCTAssertTrue(app.buttons["ghost.again"].waitForExistence(timeout: 40))
    }

    /// Tre fantasmi insieme, eliminati mirando con la pistola.
    @MainActor
    func testAimingStopsAGroup() {
        let app = launch(["-GhostTest"])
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
        start.tap()
        for step in 1...4 { capture("Entrata \(step)"); usleep(700_000) }
        let aim = app.descendants(matching: .any)["ghost.aim"]
        XCTAssertTrue(aim.waitForExistence(timeout: 10))
        aim.tap()
        let aiming = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'attiva'"), object: aim)
        XCTAssertEqual(XCTWaiter.wait(for: [aiming], timeout: 5), .completed)
        let inside = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'colpi l'"),
                                               object: app.staticTexts["ghost.message"])
        XCTAssertEqual(XCTWaiter.wait(for: [inside], timeout: 90), .completed)
        capture("Primo in mira")
        sleep(6)
        capture("Gruppo in mira")
        let fire = app.descendants(matching: .any)["ghost.fire"]
        let kills = app.descendants(matching: .any)["ghost.kills"]
        for _ in 0..<60 where kills.value as? String != "3" {
            guard fire.exists else { break }
            fire.press(forDuration: 0.1)
        }
        XCTAssertEqual(kills.value as? String, "3")
        capture("Gruppo eliminato")
        XCTAssertTrue(app.buttons["ghost.again"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["ghost.report"].label.contains("fps"))
        capture("Rapporto")
    }

    @MainActor
    func testSettings() {
        let app = launch()
        let link = app.buttons["home.settings"]
        XCTAssertTrue(link.waitForExistence(timeout: 20))
        link.tap()
        XCTAssertTrue(app.navigationBars["Impostazioni"].waitForExistence(timeout: 5))
    }
}
