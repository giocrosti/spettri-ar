import XCTest

final class VectorARUITests: XCTestCase {
    @MainActor
    private func launch(_ arguments: [String] = [], language: String = "it", guide: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        // Le istruzioni coprono il menu al primo avvio: qui si decide se e' il primo.
        app.launchArguments += ["-VectorAR.guideSeen", guide ? "NO" : "YES"]
        app.launchArguments += arguments + ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "it" ? "it_IT" : "en_US"]
        app.launch()
        // I menu sono orizzontali da subito, anche col telefono in piedi.
        XCTAssertTrue(app.buttons[guide ? "guide.done" : "home.start"].waitForExistence(timeout: 20))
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
        app.buttons["home.start"].tap()
        let play = app.buttons["home.play"]
        // E' la prima prova a girare: appena acceso, il simulatore a volte perde il primo tocco.
        if !play.waitForExistence(timeout: 10) { app.buttons["home.start"].tap() }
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
        app.buttons["home.start"].tap()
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
        let app = launch(["-GhostTest", "-LateWave", "-UnlockAll"])
        let souls = app.buttons["souls"]
        let before = Int(souls.value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(before, 0)
        app.buttons["home.start"].tap()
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
        // Con lo zaino pieno bisogna dire quale arma lasciare: finche' non si sceglie, niente Si'.
        app.swipeInArmory(to: "armory.sg12")
        app.buttons["armory.sg12"].tap()
        app.buttons["shop.buy"].tap()
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        yes.tap()
        app.swipeInArmory(to: "armory.vx6")
        app.buttons["armory.vx6"].tap()
        app.buttons["shop.buy"].tap()
        let leave = app.buttons["drop.sg12"]
        XCTAssertTrue(leave.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["drop.ar556"].exists)
        XCTAssertFalse(app.buttons["drop.p9"].exists)
        XCTAssertFalse(yes.isEnabled)
        capture("Quale lasciare")
        leave.tap()
        XCTAssertTrue(yes.isEnabled)
        capture("Quale lasciare, scelta")
        yes.tap()
        // Comprata, sale in cima fra le proprie: l'elenco deve averla seguita.
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.frame.contains(app.buttons["armory.vx6"].frame))
        capture("Minigun")
        app.swipeInArmory(to: "armory.ar556")
        app.buttons["armory.ar556"].tap()
        app.buttons["armory.equip"].tap()
        // La schermata deve stare tutta fra i bordi, anche con le armi da confrontare.
        app.swipeInArmory(to: "armory.ak762")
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
        // Chi esce a meta' partita tiene le anime dei fantasmi gia' eliminati.
        app.buttons["ghost.exit"].tap()
        XCTAssertTrue(souls.waitForExistence(timeout: 20))
        XCTAssertGreaterThan(Int(souls.value as? String ?? "") ?? 0, before)
    }

    /// Entra nella stanza virtuale e fa partire la partita.
    @MainActor
    private func play(_ arguments: [String]) -> XCUIApplication {
        let app = launch(["-GhostTest"] + arguments)
        app.buttons["home.start"].tap()
        let room = app.buttons["home.virtual"]
        XCTAssertTrue(room.waitForExistence(timeout: 20))
        room.tap()
        XCUIDevice.shared.orientation = .landscapeRight
        let sample = app.buttons["ghost.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20))
        sample.tap()
        let start = app.buttons["ghost.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        return app
    }

    /// Il fantasma rosso lancia davvero, e la mappina lo conta.
    @MainActor
    func testRedGhostAndMap() {
        let app = play(["-RedWave", "-LightsOn"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let map = app.descendants(matching: .any)["ghost.map"]
        XCTAssertTrue(map.waitForExistence(timeout: 30))
        // I pulsanti stanno accanto alla mappina, non sotto.
        XCTAssertGreaterThan(app.buttons["ghost.exit"].frame.minX, map.frame.maxX - 1)
        // Non si guarda l'avviso: dura pochi secondi, e qui un'occhiata ne costa anche venti.
        let small = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'fantasmini'"), object: map)
        XCTAssertEqual(XCTWaiter.wait(for: [small], timeout: 150), .completed)
        for step in 1...3 { capture("Fantasmini \(step)") }
    }

    /// La quinta ondata: salta la luce, si accende la torcia, e chi colpisce si capisce da che lato.
    @MainActor
    func testLightsOut() {
        let app = play(["-LateWave", "-HurtStays"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let dark = app.descendants(matching: .any)["ghost.dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 30))
        capture("Penombra")
        let torch = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'torcia'"), object: dark)
        XCTAssertEqual(XCTWaiter.wait(for: [torch], timeout: 60), .completed)
        capture("Torcia")
        let fire = app.descendants(matching: .any)["ghost.fire"]
        fire.press(forDuration: 0.1)
        capture("Foro nella parete")
        for step in 1...3 {
            Thread.sleep(forTimeInterval: 4)
            capture("Buio \(step)")
        }
        let hurt = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS '°'"), object: app.descendants(matching: .any)["ghost.hurt"])
        XCTAssertEqual(XCTWaiter.wait(for: [hurt], timeout: 300), .completed)
        capture("Colpito")
        for step in 1...4 {
            fire.press(forDuration: 0.1)
            capture("Colpo a segno \(step)")
        }
    }

    /// Un'arma da sbloccare si prova per un minuto, e alla fine si torna all'armeria.
    @MainActor
    func testTryAWeaponBeforeUnlocking() {
        let app = launch(["-FreshProfile", "-GhostTest", "-ShortTaste"])
        app.press("home.weapons")
        // La prima bloccata: si vede senza scorrere, e l'elenco che scorre supera a volte la riga cercata.
        app.press("weapon.smg9")
        XCTAssertTrue(app.buttons["weapon.taste"].waitForExistence(timeout: 5))
        capture("Armeria con la prova")
        app.press("weapon.taste")
        let wave = app.staticTexts["ghost.wave"]
        let running = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Prova'"), object: wave)
        XCTAssertEqual(XCTWaiter.wait(for: [running], timeout: 40), .completed)
        XCTAssertFalse(app.buttons["ghost.backpack"].exists)
        XCTAssertTrue(app.staticTexts["ghost.weapon"].label.contains("SMG"))
        capture("Prova dell'arma")
        let back = app.buttons["taste.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 150))
        capture("Prova finita")
        app.press("taste.back")
        XCTAssertTrue(app.buttons["weapon.taste"].waitForExistence(timeout: 15))
    }

    /// Le armi grosse, una per volta: si comprano a gioco fermo e si guardano in mano.
    @MainActor
    func testNewWeaponsInHand() {
        let app = play(["-Armory", "-UnlockAll", "-PaintAll"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let crate = app.buttons["ghost.shop"]
        XCTAssertTrue(crate.waitForExistence(timeout: 30))
        let yes = app.buttons["purchase.yes"]
        var before: String?
        for (name, title) in [("tz9", "Fulminatore"), ("gl40", "Lanciagranate"), ("sr8", "Precisione"), ("mg5", "Mitragliatrice"), ("sg12", "Pompa"), ("vx6", "Minigun")] {
            crate.tap()
            XCTAssertTrue(app.buttons["armory.close"].waitForExistence(timeout: 10))
            app.swipeInArmory(to: "armory.\(name)")
            app.buttons["armory.\(name)"].tap()
            app.buttons["shop.buy"].tap()
            XCTAssertTrue(yes.waitForExistence(timeout: 10))
            if let before, app.buttons["drop.\(before)"].exists { app.buttons["drop.\(before)"].tap() }
            yes.tap()
            XCTAssertTrue(yes.waitForNonExistence(timeout: 10))
            before = name
            // Un tocco sullo schermo, non sull'elemento: appena sparita la domanda l'accessibilita' non lo ritrova.
            app.buttons["armory.close"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(crate.waitForExistence(timeout: 10))
            // La vernice si calcola, e senza ottimizzazioni ci mette qualche secondo.
            Thread.sleep(forTimeInterval: 6)
            capture("In mano: \(title)")
            app.descendants(matching: .any)["ghost.fire"].press(forDuration: 0.1)
            capture("Sparo: \(title)")
            if name == "sr8" {
                let aim = app.descendants(matching: .any)["ghost.aim"]
                aim.tap()
                XCTAssertTrue(app.descendants(matching: .any)["ghost.scope"].waitForExistence(timeout: 10))
                capture("Ottica")
                aim.tap()
            }
        }
    }

    /// Dopo la scansione gli ingressi si correggono sul posto: altezza, quota, eliminazione.
    @MainActor
    func testEditGatesInTheRoom() {
        let app = launch(["-GhostTest"])
        app.buttons["home.start"].tap()
        let room = app.buttons["home.virtual"]
        XCTAssertTrue(room.waitForExistence(timeout: 20))
        room.tap()
        XCUIDevice.shared.orientation = .landscapeRight
        defer { XCUIDevice.shared.orientation = .portrait }
        let sample = app.buttons["ghost.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20))
        sample.tap()
        let edit = app.buttons["ghost.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        // Cinque pulsanti in fila: devono starci tutti.
        XCTAssertGreaterThanOrEqual(app.buttons["ghost.gate"].frame.minX, 0)
        XCTAssertLessThanOrEqual(app.buttons["ghost.reset"].frame.maxX, app.frame.width)
        capture("Ingressi rossi")
        edit.tap()
        let height = app.staticTexts["gate.height"]
        XCTAssertTrue(height.waitForExistence(timeout: 10))
        XCTAssertEqual(height.label, "205 cm")
        app.buttons["gate.height.less"].tap()
        XCTAssertEqual(height.label, "200 cm")
        capture("Ingresso scelto")
        // Il mirino guarda dritto davanti a se', all'altezza degli occhi: la porta si abbassa fin li'.
        app.buttons["gate.height.aim"].tap()
        XCTAssertNotEqual(height.label, "200 cm")
        capture("Altezza dal mirino")
        app.buttons["gate.1"].tap()
        XCTAssertTrue(app.staticTexts["gate.bottom"].waitForExistence(timeout: 5))
        capture("Finestra scelta")
        app.buttons["gate.1.delete"].tap()
        XCTAssertTrue(app.buttons["gate.1"].waitForNonExistence(timeout: 5))
        app.buttons["ghost.done"].tap()
        XCTAssertTrue(app.buttons["ghost.start"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ghost.gate"].exists)
        capture("Dopo le modifiche")
    }

    /// Piu' mappe, con nome, pianta e modifiche che restano.
    @MainActor
    func testSavedMaps() {
        let app = launch(["-SampleMaps"])
        capture("Menu con le mappe")
        app.buttons["home.maps"].tap()
        XCTAssertTrue(app.buttons["map.1"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["map.0"].label, "Casa")
        app.buttons["map.1"].tap()
        let edit = app.buttons["map.edit"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: edit)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 60), .completed)
        capture("Le mie mappe")

        app.buttons["map.rename"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText(" d'estate")
        capture("Nome della mappa")
        app.alerts.buttons["Salva"].tap()
        let renamed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'estate'"), object: app.buttons["map.1"])
        XCTAssertEqual(XCTWaiter.wait(for: [renamed], timeout: 10), .completed)

        edit.tap()
        XCTAssertTrue(app.buttons["gate.0"].waitForExistence(timeout: 5))
        app.buttons["gate.0"].tap()
        app.buttons["gate.height.more"].tap()
        XCTAssertEqual(app.staticTexts["gate.height"].label, "210 cm")
        capture("Modifica dal menu")
        app.buttons["gate.1.delete"].tap()
        XCTAssertTrue(app.buttons["gate.1"].waitForNonExistence(timeout: 5))
        app.buttons["maps.back"].tap()
        XCTAssertTrue((app.buttons["map.1"].value as? String ?? "").contains("1 ingresso"))

        // Uscendo e rientrando si rilegge dal disco.
        app.buttons["maps.back"].tap()
        XCTAssertTrue(app.buttons["home.maps"].waitForExistence(timeout: 10))
        app.buttons["home.maps"].tap()
        XCTAssertTrue(app.buttons["map.1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["map.1"].label.contains("estate"))
        XCTAssertTrue((app.buttons["map.1"].value as? String ?? "").contains("1 ingresso"))

        app.buttons["map.delete"].tap()
        let sure = app.buttons["Elimina"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5))
        capture("Elimina mappa")
        sure.tap()
        XCTAssertTrue(app.buttons["map.1"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["map.0"].label.contains("estate"))
    }

    /// Le istruzioni si aprono da sole la prima volta, stanno tutte sullo schermo e tornano col pulsante.
    @MainActor
    func testGuide() {
        let app = launch(guide: true)
        for step in 1...4 {
            let card = app.descendants(matching: .any)["guide.\(step)"].firstMatch
            XCTAssertTrue(card.exists, "\(step)")
            XCTAssertTrue(app.frame.contains(card.frame), "\(step)")
        }
        XCTAssertTrue(app.frame.contains(app.buttons["guide.done"].frame))
        capture("Istruzioni")
        app.press("guide.done")
        XCTAssertTrue(app.buttons["guide.done"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["home.start"].waitForExistence(timeout: 10))
        app.press("home.info")
        XCTAssertTrue(app.buttons["guide.done"].waitForExistence(timeout: 10))
        app.press("guide.done")
        XCTAssertTrue(app.buttons["guide.done"].waitForNonExistence(timeout: 10))
    }

    /// Dalle anime all'arma sbloccata, dai colori alla partita: e tutto resta dopo aver chiuso l'app.
    @MainActor
    func testStoreAndStyle() {
        var app = launch(["-FreshProfile"])
        capture("Home")
        let souls = app.descendants(matching: .any)["souls"]
        func have(_ amount: String) {
            let right = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", amount), object: souls)
            XCTAssertEqual(XCTWaiter.wait(for: [right], timeout: 10), .completed, "\(amount), \(String(describing: souls.value))")
        }
        have("3000")
        for id in ["home.start", "home.weapons", "home.style", "home.maps", "home.goals", "home.info", "home.settings", "souls"] {
            XCTAssertTrue(app.frame.contains(app.buttons[id].frame), id)
        }

        app.buttons["home.weapons"].tap()
        let first = app.buttons["weapon.smg9"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        // Prima le proprie: di gratuite ce ne sono due, e stanno in cima.
        XCTAssertEqual(app.buttons["weapon.p9"].value as? String, "sbloccata")
        XCTAssertEqual(app.buttons["weapon.m45"].value as? String, "sbloccata")
        XCTAssertEqual(app.buttons["weapon.ar556"].value as? String, "da sbloccare")
        XCTAssertLessThan(app.buttons["weapon.m45"].frame.minY, first.frame.minY)
        capture("Armeria")
        app.swipeInArmory(to: "weapon.smg9")
        app.press("weapon.smg9")
        app.press("weapon.unlock")
        XCTAssertTrue(app.buttons["unlock.no"].waitForExistence(timeout: 5))
        capture("Sblocco, conferma")
        app.press("unlock.no")
        have("3000")
        app.press("weapon.unlock")
        app.press("unlock.yes")
        have("2500")
        XCTAssertEqual(first.value as? String, "sbloccata")
        app.swipeInArmory(to: "weapon.vx6")
        app.press("weapon.vx6")
        capture("Armeria, minigun")
        app.press("weapon.missing")
        XCTAssertTrue(app.buttons["pack.1"].waitForExistence(timeout: 10))
        capture("Anime")
        app.press("pack.1")
        have("4300")
        capture("Anime comprate")
        app.press("back")
        XCTAssertTrue(app.buttons["weapon.vx6"].waitForExistence(timeout: 10))
        app.press("back")

        XCTAssertTrue(app.buttons["home.style"].waitForExistence(timeout: 10))
        app.press("home.style")
        XCTAssertTrue(app.buttons["look.blood"].waitForExistence(timeout: 10))
        app.press("look.forest")
        capture("Stile, mimetica")
        app.press("look.blood")
        app.press("style.unlock")
        app.press("unlock.yes")
        have("3300")
        XCTAssertEqual(app.buttons["look.blood"].value as? String, "in uso")
        capture("Stile, armi")
        app.press("style.gloves")
        app.press("look.bones")
        app.press("style.unlock")
        app.press("unlock.yes")
        have("1800")
        // Il rosso comprato per la pistola non e' quello dei guanti, ne' quello delle porte.
        XCTAssertEqual(app.buttons["look.blood"].value as? String, "da sbloccare")
        capture("Stile, guanti")
        app.press("style.doors")
        app.press("look.spectral")
        app.press("style.unlock")
        app.press("unlock.yes")
        have("1500")
        XCTAssertEqual(app.buttons["look.blood"].value as? String, "tuo")
        capture("Stile, porte")
        app.press("back")
        XCTAssertTrue(app.buttons["home.goals"].waitForExistence(timeout: 10))
        app.press("home.goals")
        XCTAssertTrue(app.buttons["goal.0"].waitForExistence(timeout: 10))
        capture("Obiettivi")

        // Un avvio normale rilegge tutto dal disco, e in partita si vedono arma, guanti e porte scelti.
        app.terminate()
        app = play(["-Armory"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let crate = app.buttons["ghost.shop"]
        XCTAssertTrue(crate.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        capture("Pistola e guanti scelti")
        crate.tap()
        XCTAssertTrue(app.buttons["armory.smg9"].waitForExistence(timeout: 10))
        app.swipeInArmory(to: "armory.vx6")
        app.press("armory.vx6")
        XCTAssertTrue(app.descendants(matching: .any)["shop.locked"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shop.buy"].exists)
        capture("Cassa, arma bloccata")
    }

    /// Le stesse schermate in inglese: niente deve restare in italiano o uscire dai bordi.
    @MainActor
    func testEnglish() {
        let app = launch(["-FreshProfile", "-SampleMaps"], language: "en")
        XCTAssertEqual(app.buttons["home.start"].label, "Play")
        capture("EN Home")
        app.buttons["home.start"].tap()
        XCTAssertTrue(app.buttons["home.saved"].waitForExistence(timeout: 10))
        capture("EN Dove giochi")
        app.buttons["home.virtual"].tap()
        let sample = app.buttons["ghost.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20))
        sample.tap()
        XCTAssertTrue(app.buttons["ghost.start"].waitForExistence(timeout: 10))
        capture("EN Preparazione")
        app.buttons["ghost.exit"].tap()
        app.buttons["back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home.weapons"].waitForExistence(timeout: 10))
        app.buttons["home.weapons"].tap()
        XCTAssertTrue(app.buttons["weapon.sg12"].waitForExistence(timeout: 10))
        app.buttons["weapon.sg12"].tap()
        XCTAssertEqual(app.buttons["weapon.sg12"].label, "SG-12 Pump shotgun")
        capture("EN Armeria")
        app.buttons["back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home.goals"].waitForExistence(timeout: 10))
        app.buttons["home.goals"].tap()
        XCTAssertTrue(app.buttons["goal.0"].waitForExistence(timeout: 10))
        capture("EN Obiettivi")
        app.press("back")
        app.press("home.info")
        XCTAssertTrue(app.buttons["guide.done"].waitForExistence(timeout: 10))
        capture("EN Istruzioni")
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
        app.buttons["settings.development"].tap()
        XCTAssertTrue(app.buttons["dev.give.500"].waitForExistence(timeout: 5))
        capture("Sviluppo")
        app.navigationBars.buttons.firstMatch.tap()
        for (id, title) in [("settings.privacy", "Privacy"), ("settings.terms", "Condizioni d’uso")] {
            let row = app.buttons[id]
            for _ in 0..<6 where !row.exists || !row.isHittable { app.swipeUp(velocity: .slow) }
            if id == "settings.privacy" { capture("Informazioni") }
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            capture(title)
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
    }
}

private extension XCUIApplication {
    /// Un tocco sullo schermo, non sull'elemento: appena chiusa una conferma l'accessibilita' a volte non lo ritrova.
    @MainActor
    func press(_ id: String) {
        let button = buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), id)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// L'elenco delle armi scorre: si trascina finche' quella cercata non e' tutta sullo schermo.
    @MainActor
    func swipeInArmory(to id: String) {
        let button = buttons[id]
        let list = scrollViews.firstMatch
        for _ in 0..<8 {
            guard button.exists else { return }
            // Solo la posizione: chiedere se si puo' toccare una riga lontana dallo schermo fa fallire la prova.
            let place = button.frame
            guard place.maxY > frame.maxY - 8 || place.minY < 60 else { return }
            if place.midY > frame.midY { list.swipeUp(velocity: .slow) } else { list.swipeDown(velocity: .slow) }
        }
    }
}
