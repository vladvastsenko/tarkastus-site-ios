import XCTest

final class LaunchPersistenceTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func ready(_ app: XCUIApplication) throws {
        let start = app.buttons["onboarding-continue"]
        if start.waitForExistence(timeout: 5) { start.tap() }
        XCTAssertEqual(app.state, .runningForeground)
        try reveal(app.descendants(matching: .any)["home-clients"].firstMatch, in: app)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) throws {
        // List rows may be virtualized, particularly on a small iPhone.
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Screen or record missing: " + element.debugDescription)
        XCTAssertTrue(element.isHittable)
    }

    private func open(_ id: String, in app: XCUIApplication) throws {
        let element = app.descendants(matching: .any)[id].firstMatch
        try reveal(element, in: app)
        element.tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testFreeKeepsPDFLayoutAndHidesDriveEntry() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-siteLanguage", "en", "-siteTestPremium", "NO"]
        app.launch()
        try ready(app)
        try open("home-settings", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["settings-drive"].firstMatch.exists)
        try open("settings-pdf-layout", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["pdf-layout-header"].firstMatch.waitForExistence(timeout: 10))
    }

    func testPremiumKeepsPersonalBackupsUnderDrive() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-siteLanguage", "en", "-siteTestPremium", "YES"]
        app.launch()
        try ready(app)
        try open("home-settings", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["drive-personal-backups"].firstMatch.exists)
        try open("settings-drive", in: app)
        try open("drive-personal-backups", in: app)
        let backup = app.buttons["Export local backup"]
        XCTAssertTrue(backup.waitForExistence(timeout: 10))
        XCTAssertTrue(backup.isEnabled)
    }

    func testBrandFooterIsVisibleInFreeAndPremiumSettings() throws {
        for premium in ["NO", "YES"] {
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-siteLanguage", "en", "-siteTestPremium", premium]
            app.launch()
            try ready(app)
            try open("home-settings", in: app)
            let footer = app.descendants(matching: .any)["settings-vladi-website"].firstMatch
            try reveal(footer, in: app)
            XCTAssertTrue(footer.isEnabled)
            XCTAssertEqual(footer.label, "VLADI Mobile Tools & Vision · vladi.fi")
            // No external Safari or network interaction in this regression test.
            app.terminate()
        }
    }


        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-siteLanguage", "en"]
        app.launch()
        try ready(app)
        let marker = "CI-" + UUID().uuidString.prefix(8)
        try open("home-clients", in: app)
        try open("add-client", in: app)
        let field = app.textFields["client-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(marker)
        try open("save-client", in: app)
        XCTAssertTrue(app.staticTexts[marker].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        try ready(app)
        try open("home-clients", in: app)
        XCTAssertTrue(app.staticTexts[marker].waitForExistence(timeout: 10), "Saved client lost after restart")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
