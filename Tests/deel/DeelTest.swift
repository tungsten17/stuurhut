import XCTest

/// Deelt echt iets vanuit Safari en kijkt of HomeHub opengaat.
final class DeelTest: XCTestCase {
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"), app = XCUIApplication(bundleIdentifier: "nl.homehub.app")
    func testLink() { share("http://127.0.0.1:18081/recept.html") }
    func testPdf() { share("http://127.0.0.1:18081/label.pdf") }
    /// Achter elkaar scannen, een onbekende een naam geven en een eigen plek maken.
    func testScan() {
        let hub = XCUIApplication(bundleIdentifier: "nl.homehub.app"); hub.terminate()
        hub.launchEnvironment = ["HOMEHUB_SCREEN": "scannen", "HOMEHUB_DEMO": "http://127.0.0.1:18080", "HOMEHUB_HA": "http://127.0.0.1:8124", "HOMEHUB_HA_TOKEN": "x"]
        hub.launch()
        func foto() { let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.lifetime = .keepAlways; add(s) }
        func wacht(_ t: String) { XCTAssert(hub.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch.waitForExistence(timeout: 90), "geen \(t): \(hub.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))"); print("SCHERM", t) }
        let vak = hub.textFields["Streepjescode"]; XCTAssert(vak.waitForExistence(timeout: 90)); sleep(10)
        func scan(_ c: String) { vak.tap(); vak.typeText(c); hub.buttons["Zoek op"].tap(); sleep(3) }
        scan("8712345678906"); wacht("Pindakaas"); scan("8712345678906"); wacht("2 gescand")
        scan("4006381333931"); wacht("Onbekend, 4006381333931"); foto()
        let naam = hub.textFields["Wat is het?"]; naam.tap(); naam.typeText("Stiften\n"); sleep(3); wacht("Stiften")
        XCTAssertFalse(hub.staticTexts["Onbekend, 4006381333931"].exists); foto()
        hub.buttons["Nieuwe plek"].tap(); let nieuw = hub.alerts.textFields.firstMatch; XCTAssert(nieuw.waitForExistence(timeout: 20)); nieuw.typeText("Vriezer"); hub.alerts.buttons["Maak"].tap(); wacht("Vriezer"); sleep(6); foto()
        hub.terminate(); hub.launchEnvironment["HOMEHUB_SCREEN"] = "recepten"; hub.launch(); wacht("Voorraadkast"); sleep(8); print("SCHERM titel", hub.navigationBars.allElementsBoundByIndex.map(\.identifier)); foto(); sleep(6)
    }
    /// De spellen in het volledige scherm, in de echte WebKit van de iPhone.
    func testSpel() {
        continueAfterFailure = true
        let hub = XCUIApplication(bundleIdentifier: "nl.homehub.app"); hub.terminate()
        hub.launchEnvironment = ["HOMEHUB_SCREEN": "games", "HOMEHUB_DEMO": "http://127.0.0.1:18080", "HOMEHUB_HA": "http://127.0.0.1:8124", "HOMEHUB_HA_TOKEN": "x"]; hub.launch()
        func foto(_ n: String) { let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.lifetime = .keepAlways; add(s); print("SCHERM", n); sleep(7) }
        func tik(_ t: String, _ wacht: TimeInterval = 30) { let e = hub.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch; let er = e.waitForExistence(timeout: wacht); if er { for _ in 0..<8 where !e.isHittable { hub.swipeUp() }; e.tap() }; print("SCHERM tik", t, er); sleep(3) }
        sleep(8); tik("Woordleggen", 60); sleep(5); foto("start"); tik("2 minuten"); foto("bord")
        let t = hub.webViews.buttons.matching(NSPredicate(format: "label MATCHES %@", "[A-Z]( ?[0-9])?")).firstMatch, f6 = hub.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'F6'")).firstMatch
        print("SCHERM letter", t.exists, f6.exists)
        if t.exists, f6.exists { let naar = f6.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 34)); t.press(forDuration: 0.1, thenDragTo: f6); foto("gesleept"); t.press(forDuration: 0.1, thenDragTo: f6, withVelocity: .slow, thenHoldForDuration: 0.3); _ = naar; foto("gesleept2") }
        hub.swipeDown(); foto("trekken"); tik("‹"); tik("Alle spellen", 2); foto("lijst"); tik("Bom onschadelijk"); tik("Moeilijk"); foto("bom"); tik("Start de klok", 4); foto("bom2"); hub.swipeUp(); foto("bom3")
        tik("Alle spellen"); hub.swipeDown(); hub.swipeDown(); tik("‹ HomeHub"); foto("homehub")
    }
    /// Echte dronezones uit heel Europa, rechtstreeks bij elk land opgehaald.
    func testDrone() {
        continueAfterFailure = true
        let hub = XCUIApplication(bundleIdentifier: "nl.homehub.app"); hub.terminate()
        hub.launchEnvironment = ["HOMEHUB_SCREEN": "drone", "HOMEHUB_DEMO": "http://127.0.0.1:18080", "HOMEHUB_HA": "http://127.0.0.1:8124", "HOMEHUB_HA_TOKEN": "x"]; hub.launch()
        func foto() { let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.lifetime = .keepAlways; add(s) }
        func el(_ t: String) -> XCUIElement { hub.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch }
        XCTAssert(el("Mag het hier?").waitForExistence(timeout: 90)); sleep(12)
        for (plaats, land) in [("Antwerpen", "België"), ("Zermatt", "Zwitserland"), ("Kopenhagen", "Denemarken"), ("Oslo", "Noorwegen"), ("Reykjavik", "IJsland"), ("Rome", "Italië")] {
            let vak = hub.textFields["Typ een plaats"]; for _ in 0..<7 where !vak.isHittable { hub.swipeUp() }
            vak.tap(); vak.typeText(plaats + "\n"); let ok = el("Mag het hier? \(land)").waitForExistence(timeout: 40); sleep(3)
            let wacht = el("Zones ophalen"); for _ in 0..<45 where wacht.exists { sleep(1) }
            for _ in 0..<8 { hub.swipeDown() }; sleep(2)
            print("SCHERM", plaats, ok); foto()
        }
        let reis = el("Op vakantie met de drone"); for _ in 0..<7 where !reis.isHittable { hub.swipeUp() }
        reis.tap(); sleep(3)
        for l in ["Cyprus", "Estland", "Finland", "Letland", "Oostenrijk", "Zweden", "Nederland"] { let b = hub.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", l)).firstMatch; for _ in 0..<3 where !b.isHittable { hub.swipeUp() }; b.tap(); var n = 0; while n < 40, !b.label.contains("Op je iPhone"), !b.label.contains("niet gelukt") { sleep(1); n += 1 }; print("SCHERM land", b.label) }
        for _ in 0..<3 { hub.swipeDown() }; foto()
    }
    /// Gekleurde koppen bij voorraad en recepten, en de prijzenkast breed bovenaan.
    func testKop() {
        let hub = XCUIApplication(bundleIdentifier: "nl.homehub.app")
        func open(_ scherm: String, _ tekst: String) {
            hub.terminate(); hub.launchEnvironment = ["HOMEHUB_SCREEN": scherm, "HOMEHUB_DEMO": "http://127.0.0.1:18080", "HOMEHUB_HA": "http://127.0.0.1:8124", "HOMEHUB_HA_TOKEN": "x"]; hub.launch()
            let e = hub.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", tekst)).firstMatch
            XCTAssert(e.waitForExistence(timeout: 90), "geen \(tekst): \(hub.debugDescription.prefix(3000))"); print("SCHERM", scherm, tekst); sleep(9)
        }
        open("x-stock", "Koelkast, "); hub.swipeUp(); hub.swipeUp(); sleep(7)
        let kop = hub.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Keukenkast, '")).firstMatch; XCTAssert(hub.staticTexts["Pindakaas"].exists); kop.tap(); sleep(2); XCTAssertFalse(hub.staticTexts["Pindakaas"].exists); kop.tap(); sleep(7)
        open("recepten", "Voorgerecht, 1"); hub.swipeUp(); sleep(7)
        hub.staticTexts["Pasta pesto met kip"].tap(); sleep(9); print("SCHERM soort", hub.buttons["Soort gerecht"].exists)
        open("games", "Prijzenkast"); sleep(7)
    }
    /// Een pdf met drie recepten: bewaren, overslaan, bewaren.
    func testBoek() {
        let hub = XCUIApplication(bundleIdentifier: "nl.homehub.app"); hub.terminate()
        hub.launchEnvironment = ["HOMEHUB_SCREEN": "receptenpdf", "HOMEHUB_DEMO": "http://127.0.0.1:18080", "HOMEHUB_HA": "http://127.0.0.1:8124", "HOMEHUB_HA_TOKEN": "x"]
        hub.launch()
        func wacht(_ t: String, _ s: TimeInterval = 90) { XCTAssert(hub.staticTexts[t].firstMatch.waitForExistence(timeout: s), "geen \(t): \(hub.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label))"); print("SCHERM", t) }
        let bewaar = hub.buttons["Bewaar"].firstMatch
        wacht("Recept 1 van 3"); XCTAssert(bewaar.waitForExistence(timeout: 60)); sleep(7); bewaar.tap()
        wacht("Recept 2 van 3"); XCTAssert(bewaar.waitForExistence(timeout: 60)); sleep(7)
        hub.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sla over'")).firstMatch.tap()
        wacht("Recept 3 van 3"); XCTAssert(bewaar.waitForExistence(timeout: 60)); sleep(3); bewaar.tap(); sleep(5)
        XCTAssertFalse(hub.staticTexts["Recept 3 van 3"].exists); print("SCHERM klaar", hub.staticTexts.matching(NSPredicate(format: "label CONTAINS 'bewaard'")).firstMatch.exists)
    }
    private func share(_ address: String) {
        app.terminate()
        safari.launch(); sleep(6); if safari.buttons["Close"].exists { safari.buttons["Close"].tap() }; XCUIDevice.shared.system.open(URL(string: address)!)
        XCTAssert(safari.wait(for: .runningForeground, timeout: 40)); sleep(14)
        for name in ["Continue", "Ga door", "Not Now", "Niet nu"] where safari.buttons[name].exists { safari.buttons[name].tap(); sleep(1) }
        var knop = safari.buttons["ShareButton"]
        if !knop.exists { if safari.buttons["Close"].exists { safari.buttons["Close"].tap(); sleep(1) }; let meer = safari.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'MoreMenuButton' OR label IN {'More', 'Page Menu', 'Meer'}")).firstMatch; if meer.waitForExistence(timeout: 5) { meer.tap(); sleep(2) }; knop = safari.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Share', 'Deel'} OR identifier == 'ShareButton'")).firstMatch }
        XCTAssert(knop.waitForExistence(timeout: 10), safari.debugDescription); knop.tap(); sleep(5)
        let onze = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'HomeHub'")).firstMatch
        XCTAssert(onze.waitForExistence(timeout: 15), safari.debugDescription)
        sleep(3); onze.tap(); sleep(4)
        if onze.exists, onze.isHittable { print("NOG EEN TIK"); safari.cells["HomeHub"].firstMatch.exists ? safari.cells["HomeHub"].firstMatch.tap() : onze.tap(); sleep(4) }
        for bron in [XCUIApplication(bundleIdentifier: "com.apple.springboard"), safari] { let b = bron.buttons["Open"]; if b.waitForExistence(timeout: 4) { print("OPENVRAAG"); b.tap(); break } }
        XCTAssert(app.wait(for: .runningForeground, timeout: 25), "HomeHub ging niet open"); sleep(6)
        for name in ["Allow Paste", "Sta plakken toe"] { let b = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons[name]; if b.exists { print("PLAKVRAAG"); b.tap(); sleep(3) } }
        print("SCHERM", app.staticTexts.allElementsBoundByIndex.prefix(25).map(\.label))
        XCTAssert(app.staticTexts.matching(NSPredicate(format: address.hasSuffix("pdf") ? "label CONTAINS 'Wat wil je hiermee doen'" : "label CONTAINS 'Mealie' OR label CONTAINS 'Recept'")).firstMatch.exists, app.debugDescription)
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.lifetime = .keepAlways; add(s); sleep(3)
    }
}
