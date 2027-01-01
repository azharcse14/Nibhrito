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

    /// The system's own audit on every screen: contrast, clipped text, labels, touch targets.
    @MainActor func testAccessibilityLight() throws { try audit(.light) }
    @MainActor func testAccessibilityDark() throws { try audit(.dark) }

    @MainActor private func audit(_ appearance: XCUIDevice.Appearance) throws {
        let before = XCUIDevice.shared.appearance
        XCUIDevice.shared.appearance = appearance
        defer { XCUIDevice.shared.appearance = before }
        let app = XCUIApplication()
        let language = ["-AppleLanguages", "(bn)", "-AppleLocale", "bn_BD", "-lockEnabled", "NO"]
        let style = appearance == .dark ? "dark" : "light"
        func check(_ screen: String) throws {
            attach(app, "\(style)-\(screen)")
            let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch, app.buttons["start"]].filter(\.exists).map { $0.frame.insetBy(dx: -40, dy: -80) }
            // Text size is checked by eye in testLargestText: the audit also flags system bars and rows that do scale.
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .trait, .elementDetection]) { issue in
                guard let element = issue.element else { return issue.auditType == .contrast }
                // Rows sliding under a translucent bar are measured through its blur.
                let ignored = issue.auditType == .contrast && (!element.isEnabled || bars.contains { $0.intersects(element.frame) })
                if !ignored { print("AUDIT \(style) \(screen): \(issue.compactDescription) | \(element.debugDescription.prefix(160))") }
                return ignored
            }
        }
        app.launchArguments = language + ["-setupDone", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["later"].waitForExistence(timeout: 10))
        try check("setup")
        app.terminate()

        app.launchArguments = language + ["-setupDone", "YES"]
        app.launch()
        let draft = app.descendants(matching: .any)["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        draft.tap()
        draft.typeText("audit")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout: 10))
        try check("today")
        app.tabBars.buttons["দিনলিপি"].tap()
        try check("timeline")
        app.staticTexts["audit"].firstMatch.tap()
        XCTAssertTrue(app.buttons["সম্পাদনা"].waitForExistence(timeout: 5))
        try check("entry")
        app.tabBars.buttons["জিজ্ঞাসা"].tap()
        let field = app.descendants(matching: .any)["ask-field"].firstMatch
        field.tap()
        field.typeText("audit")
        app.buttons["ask"].tap()
        try check("ask")
        app.tabBars.buttons["সেটিংস"].tap()
        try check("settings")
        app.swipeUp()
        try check("settings-end")
    }

    /// Runs the real App Shortcut from Apple's Shortcuts app. Without voice files, asking to
    /// listen shows them, which proves the request arrived without using a microphone.
    @MainActor func testShortcutStartsEntry() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-lockEnabled", "NO", "-setupDone", "YES"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCUIDevice.shared.press(.home)
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launchArguments = ["-AppleLanguages", "(en)"]
        shortcuts.launch()
        let welcome = shortcuts.buttons["Continue"]
        if welcome.waitForExistence(timeout: 5) { welcome.tap() }
        sleep(2)
        attach(shortcuts, "shortcuts")
        if shortcuts.buttons["BackButton"].exists { shortcuts.buttons["BackButton"].tap() }
        let named = { (names: [String]) in
            shortcuts.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", names)).firstMatch
        }
        let section = named(["Nibhrito", "নিভৃত"])
        for _ in 0..<4 where !section.exists { shortcuts.swipeUp() }
        if !section.exists { print(shortcuts.debugDescription) }
        attach(shortcuts, "shortcuts-library")
        section.tap()
        let tile = named(["New entry", "নতুন লেখা", "Start a diary entry", "ডায়েরিতে নতুন লেখা শুরু করুন"])
        if !tile.waitForExistence(timeout: 5) { print(shortcuts.debugDescription) }
        attach(shortcuts, "shortcuts-app")
        tile.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        let voiceFiles = app.buttons["download-asr-bn"]
        XCTAssertTrue(voiceFiles.waitForExistence(timeout: 10))
        sleep(1)
        XCTAssertTrue(voiceFiles.isHittable)
        attach(app, "shortcut-result")

        // While the diary is locked, the same request must wait.
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-lockEnabled", "YES", "-setupDone", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Open diary"].waitForExistence(timeout: 10))
        shortcuts.activate()
        tile.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertFalse(voiceFiles.waitForExistence(timeout: 4))
        attach(app, "shortcut-locked")
    }

    /// Needs a real language model already installed in the simulator. Run with TEST_RUNNER_LLM=1.
    @MainActor func testWithLanguageModel() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LLM"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(bn)", "-AppleLocale", "bn_BD", "-lockEnabled", "NO", "-setupDone", "YES"]
        app.launch()
        let draft = app.descendants(matching: .any)["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        sleep(1)
        draft.tap()
        draft.typeText("চাকরিটা পেয়ে গেছি! মাকে ফোন করে জানালাম, মা খুশিতে কেঁদে ফেলেছে।")
        app.buttons["save"].tap()
        XCTAssertTrue(app.staticTexts["summary"].waitForExistence(timeout: 90), "a bundled question has no summary")
        sleep(2)
        attach(app, "real-today")
        app.tabBars.buttons["জিজ্ঞাসা"].tap()
        let field = app.descendants(matching: .any)["ask-field"].firstMatch
        field.tap()
        field.typeText("চাকরি নিয়ে কী বলেছিলাম?")
        app.buttons["ask"].tap()
        XCTAssertTrue(app.staticTexts["reply"].waitForExistence(timeout: 90))
        sleep(2)
        attach(app, "real-ask")
        app.tabBars.buttons["দিনলিপি"].tap()
        sleep(1)
        attach(app, "real-timeline")
        app.tabBars.buttons["সেটিংস"].tap()
        sleep(1)
        attach(app, "real-settings")
    }

    /// The largest text size, to look at: everything must stay readable and reachable.
    @MainActor func testLargestText() {
        let app = XCUIApplication()
        let arguments = ["-AppleLanguages", "(bn)", "-lockEnabled", "NO",
                         "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = arguments + ["-setupDone", "NO"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        attach(app, "large-setup")
        for _ in 0..<12 where !app.buttons["later"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["later"].isHittable)
        attach(app, "large-setup-end")
        app.terminate()
        app.launchArguments = arguments + ["-setupDone", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["mic"].waitForExistence(timeout: 10))
        attach(app, "large-today")
        app.buttons["mic"].tap()
        XCTAssertTrue(app.buttons["download-asr-bn"].waitForExistence(timeout: 5))
        attach(app, "large-voice")
        app.buttons["বন্ধ করুন"].tap()
        app.tabBars.buttons["সেটিংস"].tap()
        attach(app, "large-settings")
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
