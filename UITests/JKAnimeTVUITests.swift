import XCTest

final class JKAnimeTVUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func attachScreenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func selectTab(_ title: String, app: XCUIApplication) {
        let remote = XCUIRemote.shared
        let allTabs = app.tabBars.buttons
        for _ in 0..<12 {
            if allTabs.allElementsBoundByIndex.contains(where: { $0.hasFocus }) {
                break
            }
            remote.press(.up)
            usleep(180_000)
        }
        let targetButton = allTabs[title]
        XCTAssertTrue(targetButton.waitForExistence(timeout: 8), "Expected tab '\(title)' to exist")

        if !targetButton.hasFocus {
            for _ in 0..<8 {
                if targetButton.hasFocus { break }
                remote.press(.right)
                usleep(180_000)
            }
        }
        if !targetButton.hasFocus {
            for _ in 0..<8 {
                if targetButton.hasFocus { break }
                remote.press(.left)
                usleep(180_000)
            }
        }
        XCTAssertTrue(targetButton.hasFocus, "Should focus tab '\(title)' via Siri Remote")
        remote.press(.select)
        usleep(700_000)
    }

    @MainActor
    func testTabsAndDirectoryLaunchCleanly() throws {
        let app = XCUIApplication()
        app.launch()

        let homeTab = app.tabBars.buttons["Inicio"]
        XCTAssertTrue(homeTab.waitForExistence(timeout: 15), "Root TabBar must render cleanly")
        XCTAssertTrue(app.tabBars.buttons["Directorio"].exists)
        XCTAssertTrue(app.tabBars.buttons["Buscar"].exists)

        sleep(4)
        attachScreenshot("01_Inicio", app: app)

        selectTab("Directorio", app: app)
        sleep(3)
        attachScreenshot("02_Directorio", app: app)

        selectTab("Buscar", app: app)
        sleep(2)
        attachScreenshot("03_Buscar", app: app)
    }
}
