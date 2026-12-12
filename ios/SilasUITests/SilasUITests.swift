// UI checks run by `xcodebuild test` on the iPhone 17 simulator (see ios/README.md). Each test
// keeps a screenshot; ios/scripts/screenshots.sh exports them to ios/docs/.

import XCTest

final class SilasUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").terminate()
    }

    private func screen(_ fixture: String, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-screen", fixture]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let view = ["intent", "writing"].contains(fixture) ? "silas.preview" : "silas.transcript"
        XCTAssertTrue(element(app, view).waitForExistence(timeout: 20))
        return app
    }

    private func unavailable(_ app: XCUIApplication) {
        XCTAssertFalse(app.buttons["silas.hold"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'speak'")).firstMatch.exists)
        let field = app.textViews["silas.transcript"]
        XCTAssertTrue(field.isHittable)
        XCTAssertGreaterThan(field.frame.height, 44)
    }

    func testDiscardConfirmation() {
        let app = screen("failed", large: true)
        let discard = app.buttons["silas.discard"]
        let retry = app.buttons["Try again"]
        XCTAssertTrue(discard.isHittable && retry.isHittable)
        keep("recovery")
        discard.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["Delete 2 recordings?"].exists)
        keep("confirm-discard")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(discard.isHittable && retry.isHittable)
        discard.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete"].tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
    }

    func testSetup() {
        for (state, label) in [("download", "37%"), ("loading", "Loading model"), ("error", "Dictation unavailable")] {
            let app = screen(state)
            unavailable(app)
            XCTAssertTrue(element(app, "silas.status").label.contains(label))
            keep(state)
            if state == "error" {
                app.buttons["Try again"].tap()
                XCTAssertTrue(app.buttons["silas.allow"].waitForExistence(timeout: 5))
                XCUIDevice.shared.press(.home)
                app.activate()
                XCTAssertTrue(app.buttons["silas.allow"].exists)
            }
        }
    }

    func testMicrophoneAccess() {
        let app = screen("initial")
        unavailable(app)
        keep("first")
        app.buttons["silas.allow"].tap()
        let settings = app.buttons["silas.settings.mic"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        unavailable(app)
        XCTAssertEqual(app.textViews["silas.transcript"].label, "Type instead")
        keep("denied")
        settings.tap()
        unavailable(app)
        settings.tap()
        let mic = app.buttons["silas.hold"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        XCTAssertEqual(mic.label, "Record")
        let frame = mic.frame
        XCTAssertGreaterThanOrEqual(frame.height, 56)
        XCTAssertEqual(frame.midX, app.textViews["silas.transcript"].frame.midX, accuracy: 1)
        let type = app.buttons["silas.type"].frame
        let words = app.buttons["silas.dictionary"].frame
        XCTAssertEqual(frame.midX - words.midX, type.midX - frame.midX, accuracy: 1)
        XCTAssertFalse(words.intersects(frame) || type.intersects(frame))
        keep("allowed")
        mic.tap()
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertEqual(mic.label, "Stop and write")
        XCTAssertEqual(mic.frame, frame)
        XCTAssertFalse(mic.frame.intersects(cancel.frame))
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 56)
        keep("listening")
        cancel.tap()
        XCTAssertFalse(element(app, "silas.selftest").exists)
        XCTAssertTrue(app.textViews["silas.transcript"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        unavailable(app)
    }

    func testSlideToCancel() {
        let app = screen("ready")
        let key = app.buttons["silas.hold"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        let from = key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Cancel replaces Type without moving the recording key, including in RTL.
        let neighbor = app.buttons["silas.type"]
        XCTAssertTrue(neighbor.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(neighbor.frame.height, 56)
        let target = from.withOffset(CGVector(dx: neighbor.frame.midX - key.frame.midX, dy: 0))
        let finished = element(app, "silas.selftest")
        from.press(forDuration: 0.65, thenDragTo: target)
        XCTAssertTrue(app.textViews["silas.transcript"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertEqual(key.label, "Record")
        XCTAssertFalse(finished.exists, "Dropping on Cancel must not finish a recording")

        from.press(forDuration: 0.65, thenDragTo: target.withOffset(CGVector(dx: 0, dy: -100)))
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        XCTAssertEqual(finished.label, "Recording finished")
    }

    func testGrantAndDictationControls() {
        let app = screen("allow")
        app.buttons["silas.allow"].tap()
        let mic = app.buttons["silas.hold"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        mic.press(forDuration: 0.6)
        XCTAssertEqual(element(app, "silas.selftest").label, "Recording finished")
        XCTAssertTrue(app.textViews["silas.transcript"].waitForExistence(timeout: 5))
        let intent = screen("intent")
        XCTAssertTrue(intent.buttons["Cancel"].exists)
        intent.buttons["silas.hold"].tap()
        XCTAssertEqual(element(intent, "silas.selftest").label, "Recording finished")
        XCTAssertTrue(intent.textViews["silas.transcript"].waitForExistence(timeout: 5))
        let writing = screen("writing")
        XCTAssertFalse(writing.buttons["silas.hold"].exists)
        keep("writing")
    }

    func testLargeText() {
        let app = screen("denied", large: true)
        XCTAssertTrue(app.buttons["silas.settings.mic"].isHittable)
        keep("large")
        let ready = screen("ready", large: true)
        let key = ready.buttons["silas.hold"]
        XCTAssertTrue(key.isHittable)
        XCTAssertGreaterThanOrEqual(key.frame.height, 56)
        XCTAssertEqual(key.frame.midX, ready.textViews["silas.transcript"].frame.midX, accuracy: 1)
        keep("large-ready")
        key.tap()
        let cancel = ready.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(cancel.isHittable)
        XCTAssertFalse(key.frame.intersects(cancel.frame))
        keep("large-listening")
        cancel.tap()
    }

    func testShortEditor() {
        let app = screen("short")
        checkPunctuation(app, prefix: "short-")
        unavailable(app)
        XCTAssertTrue(app.buttons["silas.settings.mic"].isHittable)
    }

    func testSpokenPunctuation() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
        checkPunctuation(app, prefix: "")
    }

    func testEditWithRecordAvailable() {
        let app = screen("ready")
        checkPunctuation(
            app, prefix: "page-",
            sample: "Can you meet me at the library tomorrow question mark New paragraph I found the original map of the river period The old trail follows the east bank period",
            formatted: "Can you meet me at the library tomorrow?\n\nI found the original map of the river. The old trail follows the east bank."
        )
        XCTAssertTrue(app.buttons["silas.hold"].isHittable)
        XCTAssertTrue(app.buttons["silas.type"].isHittable)
        XCTAssertEqual(app.buttons["silas.hold"].frame.midX, app.textViews["silas.transcript"].frame.midX, accuracy: 1)
        app.buttons["silas.dictionary"].tap()
        XCTAssertTrue(app.navigationBars["Dictionary"].waitForExistence(timeout: 5))
    }

    private func checkPunctuation(
        _ app: XCUIApplication, prefix: String,
        sample: String = "Are we still on question mark New paragraph Meet at noon period",
        formatted: String = "Are we still on?\n\nMeet at noon."
    ) {
        let field = app.textViews["silas.transcript"]
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
        let done = app.buttons["silas.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(field.frame.height, 100)
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboard.frame.minY + 1)
        XCTAssertTrue(done.isHittable)
        // Allow a repeat run on the fixture. Never edit another dictation.
        let prior = field.value as? String ?? ""
        guard prior.isEmpty || prior == sample else {
            return XCTFail("Run with empty history or the previous test fixture")
        }
        if prior.isEmpty { field.typeText(sample) }
        keep(prefix + "editing")
        XCTAssertGreaterThanOrEqual(done.frame.width, 44)
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        let left = done.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        left.withOffset(CGVector(dx: -32, dy: 0)).tap()
        XCTAssertTrue(done.isHittable)
        XCTAssertTrue(keyboard.exists)
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.05)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        field.tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.95)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        let format = app.buttons["silas.format"]
        XCTAssertTrue(format.waitForExistence(timeout: 5))
        format.tap()
        let result = element(app, "silas.formatted")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, formatted)
        XCTAssertEqual(element(app, "silas.original").label, sample)
        keep(prefix + "preview")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitFor(field, toRead: sample))
        format.tap()
        app.buttons["silas.apply"].tap()
        XCTAssertTrue(waitFor(field, toRead: formatted))
        if prefix == "short-" {
            // Three title3 lines, spacing and text container insets.
            XCTAssertGreaterThanOrEqual(field.frame.height, 104)
        }
        for name in ["silas.undo", "Copy", "Share", "Save to Obsidian"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.isHittable, name)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, name)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, name)
        }
        keep(prefix + "formatted")
        app.buttons["silas.undo"].tap()
        XCTAssertTrue(waitFor(field, toRead: sample))
    }

    /// The app opens to the dictation screen.
    func testLaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-screen", "ready"]
        app.launch()
        XCTAssertTrue(app.buttons["silas.hold"].waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "silas.status").exists)
        keep("launch")
        let type = app.buttons["silas.type"]
        XCTAssertTrue(type.isHittable)
        type.tap()
        let done = app.buttons["silas.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.isHittable)
        done.tap()
        XCTAssertTrue(type.waitForExistence(timeout: 5))
    }

    /// The speech model loads (downloading it on a fresh simulator) and the bundled clip,
    /// made with `say "Silas writes what you say."`, comes back as text.
    func testModelReadyAndSelfTest() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-selftest-bundled"]
        app.launch()
        let result = element(app, "silas.selftest")
        // A fresh simulator downloads about 480 MB first.
        XCTAssertTrue(result.waitForExistence(timeout: 1800), "the self-test never finished")
        XCTAssertTrue(["silas.hold", "silas.allow", "silas.settings.mic"].contains { app.buttons[$0].exists })
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists)
        let text = result.label.lowercased()
        XCTAssertTrue(text.contains("writes what you say"), "self-test heard: \(result.label)")
        keep("ready")
    }

    /// Turn on the Silas Keyboard with Full Access, then show it on a text field: the mic starts
    /// a dictation, its text is typed there, and "type last again" types it once more.
    func testKeyboardTypesHandedOffText() {
        let sentence = "Hello from Silas."
        let app = launchWithKeyboard(answering: sentence)
        let field = element(app, "silas.testfield")
        let mic = showSilasKeyboard(on: field, in: app)
        mic.tap()
        let typed = waitFor(field, toRead: sentence)
        keep("keyboard")
        XCTAssertTrue(typed, "field reads: \(field.value as? String ?? ""):\n\(app.debugDescription)")

        app.buttons["silas.kb.last"].tap()
        XCTAssertTrue(waitFor(field, toRead: sentence + " " + sentence), "field reads: \(field.value as? String ?? "")")
    }

    /// A dictation started in one field and finished after the person moved to another is not
    /// typed into the new field; "type last again" types it there when asked.
    func testKeyboardKeepsTextForItsOwnField() {
        let sentence = "Meant for the first field."
        let app = launchWithKeyboard(answering: sentence)
        let first = element(app, "silas.testfield")
        let second = element(app, "silas.testfield2")
        let mic = showSilasKeyboard(on: first, in: app)
        mic.tap()
        second.tap()
        // The answer comes 4 s after the start; give it time to arrive and be (wrongly) typed.
        sleep(8)
        XCTAssertFalse(value(of: second).contains(sentence), "typed into the field it wasn't for: \(value(of: second))")
        XCTAssertFalse(value(of: first).contains(sentence), "typed into a field not in use: \(value(of: first))")

        app.buttons["silas.kb.last"].tap()
        XCTAssertTrue(waitFor(second, toRead: sentence), "field reads: \(value(of: second))")
        // A dictation started here is typed here.
        mic.tap()
        XCTAssertTrue(waitFor(second, toRead: sentence + " " + sentence), "field reads: \(value(of: second))")
        keep("keyboard-own-field")
    }

    // MARK: Helpers

    /// Turn the keyboard on, then launch the keyboard test screen with a session whose every
    /// dictation comes back as `sentence`.
    private func launchWithKeyboard(answering sentence: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-keyboardtest"]
        app.launch()
        XCTAssertEqual(element(app, "silas.appgroup").label, "App Group: on")
        enableKeyboard(from: app)
        app.terminate()
        app.launchArguments = ["-uitest", "-keyboardtest", "-handoff", sentence]
        app.launch()
        return app
    }

    /// Focus `field`, pick the Silas Keyboard from the globe key's list, and return its mic key
    /// once a session is armed.
    private func showSilasKeyboard(on field: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        let globe = app.keys["Next keyboard"].exists ? app.keys["Next keyboard"] : app.buttons["Next keyboard"]
        XCTAssertTrue(globe.waitForExistence(timeout: 10), "no globe key:\n\(app.debugDescription)")
        globe.press(forDuration: 1.2)
        let choice = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Silas'")).firstMatch
        if choice.waitForExistence(timeout: 5) {
            choice.tap()
        } else {
            keep("keyboard-list")
            XCTFail("no Silas in the keyboard list:\n\(app.debugDescription)")
        }
        let mic = app.buttons["silas.kb.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 10), "the Silas Keyboard's keys aren't visible:\n\(app.debugDescription)")
        let armed = NSPredicate(format: "value == 'armed'")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: armed, object: mic)], timeout: 15), .completed,
            "the keyboard never saw the session: \(mic.value as? String ?? "")")
        return mic
    }

    private func value(of field: XCUIElement) -> String { field.value as? String ?? "" }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func waitFor(_ field: XCUIElement, toRead text: String, timeout: TimeInterval = 15) -> Bool {
        let p = NSPredicate(format: "value == %@", text)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: p, object: field)], timeout: timeout) == .completed
    }

    /// Settings › General › Keyboard › Keyboards: add Silas, then turn on Allow Full Access.
    private func enableKeyboard(from app: XCUIApplication) {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.terminate()
        settings.launch()
        // Settings reopens where it was left: go back to the top first.
        let general = settings.buttons["com.apple.settings.general"]
        for _ in 0..<6 where !(general.waitForExistence(timeout: 2) && general.isHittable) {
            let back = settings.navigationBars.buttons.firstMatch
            guard back.exists else { break }
            back.tap()
        }
        tap("com.apple.settings.general", in: settings)
        tap("com.apple.settings.general.keyboard", in: settings)
        tap("Keyboards", in: settings, prefix: true)
        // The Silas row is identified by the keyboard's bundle id once it has been added.
        let row = "com.baney.silas.ios.keyboard"
        if !settings.cells[row].waitForExistence(timeout: 3) {
            tap("AddNewKeyboard", in: settings)
            tap("com.baney.silas.ios", in: settings)
        }
        tap(row, in: settings)
        turnOn(settings.switches["Allow Full Access"], in: settings)
        let allow = settings.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        let full = settings.switches["Allow Full Access"]
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertEqual(full.value as? String, "1", "Full Access is off:\n\(settings.debugDescription)")
        keep("keyboard-settings")
        app.activate()
    }

    /// Tap the first hittable button, cell or text labelled `label` (or starting with it),
    /// scrolling down to find it.
    private func tap(_ label: String, in app: XCUIApplication, prefix: Bool = false) {
        let p = prefix
            ? NSPredicate(format: "label BEGINSWITH %@ OR identifier == %@", label, label)
            : NSPredicate(format: "label == %@ OR identifier == %@", label, label)
        func find() -> XCUIElement? {
            for query in [app.buttons, app.cells, app.staticTexts] {
                if let hit = query.matching(p).allElementsBoundByIndex.first(where: { $0.exists && $0.frame.width > 0 && $0.isHittable }) {
                    return hit
                }
            }
            return nil
        }
        let deadline = Date().addingTimeInterval(8)
        var target = find()
        while target == nil && Date() < deadline {
            usleep(300_000)
            target = find()
        }
        var swipes = 0
        while target == nil && swipes < 5 {
            app.swipeUp()
            swipes += 1
            target = find()
        }
        guard let target else {
            XCTFail("no \(label) in Settings:\n\(app.debugDescription)")
            return
        }
        target.tap()
    }

    private func turnOn(_ toggle: XCUIElement, in settings: XCUIApplication) {
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "no switch \(toggle):\n\(settings.debugDescription)")
        if toggle.value as? String != "1" {
            // The switch's frame covers the whole row; tap the knob end.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
    }

    private func keep(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
