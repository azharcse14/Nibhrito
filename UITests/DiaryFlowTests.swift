import XCTest

final class DiaryFlowTests: XCTestCase {
    @MainActor func testWriteRelaunchFindDelete() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(bn)", "-AppleLocale", "bn_BD", "-lockEnabled", "NO"]
        app.launch()
        let text = "entry \(UUID().uuidString.prefix(8))"

        let draft = app.descendants(matching: .any)["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        draft.tap()
        draft.typeText(text)
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5))
        attach(app, "today")

        app.terminate()
        app.launch()
        app.tabBars.buttons["দিনলিপি"].tap()
        let row = app.staticTexts[text]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        attach(app, "timeline")

        // The privacy cover must go away again after a short trip to the home screen.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        row.tap()
        attach(app, "entry")
        app.buttons["লেখাটি মুছুন"].tap()
        app.buttons["মুছে ফেলুন"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))

        app.tabBars.buttons["সেটিংস"].tap()
        attach(app, "settings")
    }

    @MainActor func testLockedLaunchHidesDiary() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-lockEnabled", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Open diary"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        attach(app, "locked")
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
