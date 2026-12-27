import XCTest

/// Walks through the demo and saves App Store screenshots as test attachments.
/// The iPhone app workflow pulls them out into a "screenshots" download.
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    func testAppStoreScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        pause(5)
        snap("1-map")

        app.tabBars.buttons["Garage"].tap()
        pause(2)
        snap("2-garage")

        let truck = app.staticTexts["The Truck"].firstMatch
        if truck.waitForExistence(timeout: 5) {
            truck.tap()
            pause(3)
            snap("3-vehicle")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }

        app.tabBars.buttons["Activity"].tap()
        pause(3)
        snap("4-drive")

        app.tabBars.buttons["Map"].tap()
        pause(2)
        let settings = app.buttons["Settings"].firstMatch
        if settings.waitForExistence(timeout: 5) {
            settings.tap()
            pause(2)
            snap("7-settings")
        }

        app.terminate()
        let welcome = XCUIApplication()
        welcome.launchArguments = ["-welcome"]
        welcome.launch()
        pause(2)
        snap("6-welcome")
    }

    private func pause(_ seconds: UInt32) {
        sleep(seconds)
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// One picture of each page that hasn't had its redesign yet.
final class PageGalleryTests: XCTestCase {
    func testPages() {
        let names = [
            "start-family", "connect",
            "arrival-rule", "routine", "add-item", "item",
            "sos-intro", "safety-settings", "sos-incoming",
            "document", "odometer", "oil-life", "export", "fuel-detail",
            "dongle-pairing",
            "privacy", "who-looked", "location-sharing", "map-appearance",
            "privacy-security", "about", "credits", "privacy-promise",
            "notifications", "ring-permission", "person",
        ]
        for name in names {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-gallery", name]
            app.launch()
            sleep(4)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "page-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
    }
}
