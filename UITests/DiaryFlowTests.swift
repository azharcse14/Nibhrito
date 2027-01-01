import XCTest

final class DiaryFlowTests: XCTestCase {
    @MainActor func testWriteRelaunchFindDelete() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(bn)", "-AppleLocale", "bn_BD", "-lockEnabled", "NO", "-setupDone", "YES"]
        app.launch()
        let text = "entry \(UUID().uuidString.prefix(8))"

        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH 'because'", text)).firstMatch

        let draft = app.descendants(matching: .any)["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        // Without the voice files the microphone offers them, and typing still works.
        app.buttons["mic"].tap()
        XCTAssertTrue(app.buttons["download-asr-bn"].waitForExistence(timeout: 5))
        attach(app, "voice files")
        app.buttons["বন্ধ করুন"].tap()
        draft.tap()
        draft.typeText(text)
        app.buttons["save"].tap()
        // No language model here, so a bundled question follows, and its answer joins the entry.
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 10))
        attach(app, "question")
        app.buttons["answer"].tap()
        draft.tap()
        draft.typeText("because")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        attach(app, "today")

        app.terminate()
        app.launch()
        app.tabBars.buttons["দিনলিপি"].tap()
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

        app.tabBars.buttons["আজ"].tap()
        draft.tap()
        draft.typeText("my umbrella broke")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 10))

        // Ask: no language model, so the matching entry itself is the answer.
        app.tabBars.buttons["জিজ্ঞাসা"].tap()
        let field = app.descendants(matching: .any)["ask-field"].firstMatch
        field.tap()
        field.typeText("zebra")
        app.buttons["ask"].tap()
        XCTAssertTrue(app.staticTexts["not-found"].waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" umbrella ")  // the cursor may be at either end
        app.buttons["ask"].tap()
        XCTAssertTrue(app.staticTexts["my umbrella broke"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["not-found"].exists)
        attach(app, "ask")

        // Distress: the entry is saved, and support replaces the question.
        app.tabBars.buttons["আজ"].tap()
        app.swipeDown()
        draft.tap()
        draft.typeText("ar bachte chai na")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["support"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["question"].exists)
        attach(app, "support")
    }

    @MainActor func testLockedLaunchHidesDiary() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-lockEnabled", "YES", "-setupDone", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Open diary"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        attach(app, "locked")
    }

    /// Downloads from the real server and kills the app midway. Run with TEST_RUNNER_NETWORK=1.
    @MainActor func testSetupDownloadSurvivesKill() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NETWORK"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(bn)", "-AppleLocale", "bn_BD", "-lockEnabled", "NO", "-wifiOnly", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10), "needs a fresh install")
        attach(app, "setup")
        // The simulator reports the Mac's memory, so a multi-gigabyte model is preselected.
        app.buttons["কোনোটি নয়"].tap()
        app.buttons["start"].tap()
        XCTAssertTrue(app.tabBars.buttons["সেটিংস"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        app.tabBars.buttons["সেটিংস"].tap()
        attach(app, "downloading")
        // Only the 2 MB file: simulator background downloads crawl at about 100 KB/s.
        XCTAssertTrue(app.descendants(matching: .any)["installed-vad"].firstMatch.waitForExistence(timeout: 180))
        attach(app, "models")
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
