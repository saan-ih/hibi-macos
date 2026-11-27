import XCTest

@MainActor
final class HibiUITests: XCTestCase {
    private func capture(_ title: String, app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ app: XCUIApplication) {
        app.launch()
        if !app.windows["main"].waitForExistence(timeout: 2) {
            app.typeKey("0", modifierFlags: .command)
        }
    }

    private func progress(_ text: String, app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", text, text)).firstMatch
    }

    private func check(_ name: String, app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH 'habit.toggle.'", name)).firstMatch
    }

    func testAddCompleteHistoryAndEdit() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-light"]
        launch(app)
        let add = app.buttons["today.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        capture("Light empty Today", app: app)
        add.click()
        let field = app.textFields["habit.name"]
        let save = app.buttons["habit.save"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        field.click()
        field.typeText("Read ten pages")
        capture("Light new habit", app: app)
        save.click()
        let toggle = check("Read ten pages", app: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        toggle.click()
        XCTAssertTrue(progress("1 of 1 complete", app: app).waitForExistence(timeout: 5))
        toggle.click()
        XCTAssertTrue(progress("0 of 1 complete", app: app).waitForExistence(timeout: 5))
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(app.datePickers["journey.date"].waitForExistence(timeout: 5))
        check("Read ten pages", app: app).click()
        XCTAssertTrue(app.staticTexts["journey.opportunities"].waitForExistence(timeout: 5)
                      && app.staticTexts["journey.opportunities"].value as? String == "1 completed · 1 opportunity")
        app.typeKey("2", modifierFlags: .command)
        let edit = app.buttons["Read ten pages"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("Read fifteen pages")
        save.click()
        XCTAssertTrue(app.buttons["Read fifteen pages"].firstMatch.waitForExistence(timeout: 5))
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(check("Read fifteen pages", app: app).waitForExistence(timeout: 5))
        XCTAssertTrue(progress("1 of 1 complete", app: app).exists)
    }

    private func openStatusItem(_ app: XCUIApplication) throws {
        // Click the on-screen button rather than its AX action because the latter
        // may be routed as an app activation when no main window is open.
        let status = app.statusItems.firstMatch
        let frame: CGRect
        if status.exists && !status.frame.isEmpty {
            frame = status.frame
        } else {
            // Some macOS versions expose AXExtrasMenuBar only in the app snapshot.
            let description = app.debugDescription
            let pattern = #"StatusItem,[^\n]*?\{\{([0-9.]+), ([0-9.]+)\}, \{([0-9.]+), ([0-9.]+)\}\}"#
            let expression = try NSRegularExpression(pattern: pattern)
            let match = try XCTUnwrap(expression.firstMatch(in: description, range: NSRange(description.startIndex..., in: description)))
            let coordinates = try (1...4).map { group in
                let range = try XCTUnwrap(Range(match.range(at: group), in: description))
                return try XCTUnwrap(Double(description[range]))
            }
            frame = CGRect(x: coordinates[0], y: coordinates[1], width: coordinates[2], height: coordinates[3])
        }
        let menuBar = app.menuBars.firstMatch
        let origin = menuBar.frame.origin
        menuBar.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: frame.midX - origin.x,
            dy: frame.midY - origin.y
        )).click()
    }

    func testMenuBarSharesCompletionAndReopensMainWindow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-ui-testing", "-" + appearance, "-sample"]
            launch(app)
            XCTAssertTrue(progress("2 of 4 complete", app: app).waitForExistence(timeout: 8))
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(app.windows["main"].waitForNonExistence(timeout: 5))
            let open = app.buttons["Open Hibi"].firstMatch
            for _ in 0..<3 {
                try openStatusItem(app)
                if open.waitForExistence(timeout: 2) { break }
            }
            capture("\(appearance) menu bar", app: app)
            XCTAssertTrue(open.exists)
            let toggle = check("Walk in the morning", app: app)
            XCTAssertTrue(toggle.exists)
            toggle.click()
            XCTAssertTrue(progress("3 of 4 complete", app: app).waitForExistence(timeout: 5))
            open.click()
            XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 6))
            XCTAssertTrue(progress("3 of 4 complete", app: app).waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testCompletionPersistsAcrossRelaunch() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-test-store=" + UUID().uuidString]
        launch(app)
        XCTAssertTrue(app.buttons["today.add"].waitForExistence(timeout: 8))
        app.typeKey("n", modifierFlags: .command)
        let field = app.textFields["habit.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Stretch")
        app.buttons["habit.save"].click()
        let toggle = check("Stretch", app: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.click()
        XCTAssertTrue(progress("1 of 1 complete", app: app).waitForExistence(timeout: 5))
        app.terminate()
        launch(app)
        XCTAssertTrue(progress("1 of 1 complete", app: app).waitForExistence(timeout: 8))
        toggle.click()
        XCTAssertTrue(progress("0 of 1 complete", app: app).waitForExistence(timeout: 5))
    }

    func testScreensInBothAppearances() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            for size in ["default", "minimum"] {
                app.launchArguments = ["-ui-testing", "-" + appearance, "-sample", size == "minimum" ? "-minimum" : "-default-size"]
                launch(app)
                XCTAssertTrue(progress("2 of 4 complete", app: app).waitForExistence(timeout: 10))
                capture("\(appearance) \(size) Today", app: app)
                app.typeKey("2", modifierFlags: .command)
                XCTAssertTrue(app.staticTexts["habits.active"].waitForExistence(timeout: 5))
                capture("\(appearance) \(size) Habits", app: app)
                app.typeKey("3", modifierFlags: .command)
                XCTAssertTrue(app.datePickers["journey.date"].waitForExistence(timeout: 5))
                capture("\(appearance) \(size) Journey", app: app)
                let frame = app.windows["main"].frame
                XCTAssertEqual(frame.width, size == "minimum" ? 760 : 1100, accuracy: 2)
                XCTAssertEqual(frame.height, size == "minimum" ? 560 : 760, accuracy: 2)
                if size == "default" {
                    app.typeKey(",", modifierFlags: .command)
                    XCTAssertTrue(app.buttons["settings.export"].waitForExistence(timeout: 5))
                    capture("\(appearance) Settings", app: app)
                }
                app.terminate()
            }
        }
    }
}
