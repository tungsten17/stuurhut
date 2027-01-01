import XCTest

/// Deelt echt iets vanuit Safari en kijkt of HomeHub opengaat.
final class DeelTest: XCTestCase {
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"), app = XCUIApplication(bundleIdentifier: "nl.homehub.app")
    func testLink() { share("http://127.0.0.1:18081/recept.html") }
    func testPdf() { share("http://127.0.0.1:18081/label.pdf") }
    private func share(_ address: String) {
        app.terminate()
        XCUIDevice.shared.system.open(URL(string: address)!)
        XCTAssert(safari.wait(for: .runningForeground, timeout: 40)); sleep(8)
        for name in ["Continue", "Ga door", "Not Now", "Niet nu"] where safari.buttons[name].exists { safari.buttons[name].tap(); sleep(1) }
        var knop = safari.buttons["ShareButton"]
        if !knop.exists { if safari.buttons["Close"].exists { safari.buttons["Close"].tap(); sleep(1) }; let meer = safari.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'MoreMenuButton' OR label IN {'More', 'Page Menu', 'Meer'}")).firstMatch; if meer.waitForExistence(timeout: 5) { meer.tap(); sleep(2) }; knop = safari.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Share', 'Deel'} OR identifier == 'ShareButton'")).firstMatch }
        XCTAssert(knop.waitForExistence(timeout: 10), safari.debugDescription); knop.tap(); sleep(5)
        let onze = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'HomeHub'")).firstMatch
        XCTAssert(onze.waitForExistence(timeout: 15), safari.debugDescription)
        onze.tap(); sleep(3)
        for bron in [XCUIApplication(bundleIdentifier: "com.apple.springboard"), safari] { let b = bron.buttons["Open"]; if b.waitForExistence(timeout: 4) { print("OPENVRAAG"); b.tap(); break } }
        XCTAssert(app.wait(for: .runningForeground, timeout: 25), "HomeHub ging niet open"); sleep(6)
        for name in ["Allow Paste", "Sta plakken toe"] { let b = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons[name]; if b.exists { print("PLAKVRAAG"); b.tap(); sleep(3) } }
        print("SCHERM", app.staticTexts.allElementsBoundByIndex.prefix(25).map(\.label))
        XCTAssert(app.staticTexts.matching(NSPredicate(format: address.hasSuffix("pdf") ? "label CONTAINS 'Wat wil je hiermee doen'" : "label CONTAINS 'Mealie' OR label CONTAINS 'Recept'")).firstMatch.exists, app.debugDescription)
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); s.lifetime = .keepAlways; add(s); sleep(3)
    }
}
