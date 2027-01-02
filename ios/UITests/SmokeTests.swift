import XCTest

/// A tap-through on the fixture backend, for devices nobody holds in their hand (old
/// iPhones, iPad): do the buttons still answer, and does the shell stay on screen?
/// Run with `ios/scripts/sim.sh --device "iPad (A16)" --smoke`.
@MainActor
final class SmokeTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = true }

    private func launch(_ screen: String, scenario: String = "default") {
        app.launchArguments = ["-IntentScreen", screen, "-IntentMock", "-IntentMockScenario", scenario]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ label: String, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        guard button.waitForExistence(timeout: 15) else { return XCTFail("no button '\(label)'", line: line) }
        guard button.isHittable else {
            // isHittable goes by the accessibility tree, a finger doesn't: press the spot
            // itself, so what follows tells "dead button" from "hidden from VoiceOver".
            XCTFail("'\(label)' isn't reachable for assistive tech, at \(button.frame); pressing the spot", line: line)
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: button.frame.midX - window.frame.minX, dy: button.frame.midY - window.frame.minY))
                .tap()
            return
        }
        button.tap()
    }

    private func checkTabsOnScreen(_ note: String, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        print("SMOKE window \(note): \(window) screen: \(XCUIScreen.main.screenshot().image.size)")
        for label in ["Home", "Program", "Start a workout", "Nutrition", "You"] {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.exists, "\(note): no '\(label)'", line: line)
            XCTAssertTrue(window.contains(button.frame), "\(note): '\(label)' \(button.frame) outside \(window)", line: line)
        }
    }

    func testTabsAndStart() {
        launch("dashboard")
        XCTAssertTrue(app.buttons["Program"].firstMatch.waitForExistence(timeout: 20))
        checkTabsOnScreen("portrait")
        for tab in ["Program", "Nutrition", "You", "Home"] {
            tap(tab)
            XCTAssertTrue(app.buttons[tab].firstMatch.wait(for: \.isSelected, toEqual: true, timeout: 5), "\(tab) not selected")
            shoot("tab-\(tab)")
        }
        tap("Start a workout")
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 5), "Start didn't open the picker")
        shoot("start-open")
        tap("Close")
        XCTAssertTrue(app.buttons["Start a workout"].firstMatch.waitForExistence(timeout: 5), "the picker didn't close")
        print("SMOKE picker closed: \(!app.buttons["Close"].firstMatch.exists)")
        shoot("start-closed")
    }

    /// The paywall's X in the top left corner, where iPadOS 27 draws its window buttons.
    /// Pressed by position, as a finger would: whatever lies on top takes the tap.
    func testPaywallCloses() {
        launch("settings", scenario: "settings-independent") // a free-plan user
        let upgrade = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Upgrade to Pro'")).firstMatch
        XCTAssertTrue(upgrade.waitForExistence(timeout: 20), "no Upgrade row")
        // Clear of the tab bar too: a row behind it counts as hittable, but the bar takes the tap.
        let bar = app.buttons["Nutrition"].firstMatch.frame.minY - 30
        for _ in 0..<8 where !upgrade.isHittable || upgrade.frame.maxY > bar { app.swipeUp(velocity: .slow) }
        upgrade.tap()
        let title = app.staticTexts["Your own program and meal plan, updated every week."].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "the paywall didn't open")
        sleep(6) // the X fades in
        shoot("paywall-open")
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), "no X")
        let window = app.windows.firstMatch
        print("SMOKE paywall X \(close.frame) window \(window.frame) hittable \(close.isHittable)")
        for (spot, dx, dy) in [("centre", 0.5, 0.5), ("lower left", 0.25, 0.85), ("bottom", 0.5, 0.95)] {
            guard title.exists else { break }
            let x = close.frame.minX + close.frame.width * dx, y = close.frame.minY + close.frame.height * dy
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: x - window.frame.minX, dy: y - window.frame.minY)).tap()
            sleep(3)
            shoot("paywall-after-\(spot)")
            print("SMOKE paywall X pressed \(spot): closed \(!title.exists), app state \(app.state.rawValue)")
            if spot == "centre" { XCTAssertFalse(title.exists, "pressing the middle of the X didn't close the paywall") }
        }
    }

    /// Signed out: the welcome screen's email button opens Clerk's sign-in sheet.
    func testWelcomeOpensSignIn() {
        launch("welcome")
        XCTAssertTrue(app.buttons["Continue with Apple"].firstMatch.waitForExistence(timeout: 20), "no Apple button")
        shoot("welcome")
        tap("Continue with email")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 20), "the sign-in sheet didn't open")
        shoot("welcome-sign-in")
    }

    func testRotation() {
        launch("dashboard")
        XCTAssertTrue(app.buttons["Program"].firstMatch.waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shoot("landscape")
        checkTabsOnScreen("landscape")
        tap("Nutrition")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        shoot("portrait-again")
        checkTabsOnScreen("portrait again")
        tap("Program")
    }

    func testBackgroundAndReturn() {
        launch("log-midsession")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "the logger didn't load")
        let typed = field.value as? String
        shoot("log-before")
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the logger is gone after coming back")
        XCTAssertEqual(field.value as? String, typed, "the first set changed")
        sleep(3)
        shoot("log-after")
    }

    /// The keyboard must leave the field being typed in visible.
    func testKeyboard() {
        launch("log-midsession")
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 15) else { return XCTFail("no text field in the logger") }
        field.tap()
        sleep(2)
        shoot("keyboard")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            XCTAssertFalse(keyboard.frame.intersects(field.frame), "keyboard \(keyboard.frame) covers field \(field.frame)")
            // The tab bar makes way for the keyboard and is back after Done.
            let tab = app.buttons["Nutrition"].firstMatch
            XCTAssertFalse(tab.exists, "the tab bar is still up while typing")
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(tab.waitForExistence(timeout: 5), "the tab bar didn't come back")
            sleep(1)
            shoot("keyboard-closed")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(tab.frame), "the tab bar came back off the screen")
        }
    }

    // MARK: Nutrition cards

    private static let breakfast = [("Oats and berries", "Peanut butter"), ("Protein pancakes", "Honey"), ("Egg white scramble", "Avocado")]

    private func option(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT label CONTAINS 'foods' AND NOT label CONTAINS 'logged'", name)).firstMatch
    }

    private func toggles(_ verb: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(verb) foods"))
    }

    /// The chevron on the same row as the option's name.
    private func toggle(_ name: String) -> XCUIElement {
        let row = option(name).frame
        return app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show foods' OR label BEGINSWITH 'Hide foods'"))
            .allElementsBoundByIndex.first { abs($0.frame.midY - row.midY) < 12 } ?? toggles("Show").firstMatch
    }

    /// Where the page can be read: under the clock, above the dictation box.
    private var readable: ClosedRange<CGFloat> {
        let window = app.windows.firstMatch.frame
        let box = app.textFields.firstMatch.frame
        return (window.minY + 20)...(box.minY - 6)
    }

    /// Scrolls until the row is clear of the dictation box: a row behind it counts as
    /// hittable, but the box (and its microphone) takes the tap.
    private func toggleByHand(_ name: String, line: UInt = #line) {
        bringUp(name, line: line)
        toggle(name).tap()
    }

    private func bringUp(_ name: String, line: UInt) {
        for _ in 0..<6 where option(name).frame.maxY > readable.upperBound { app.swipeUp(velocity: .slow) }
        XCTAssertLessThanOrEqual(option(name).frame.maxY, readable.upperBound, "\(name) can't be reached", line: line)
    }

    private func checkInView(_ element: XCUIElement, _ note: String, line: UInt = #line) {
        guard element.exists else { return XCTFail("\(note): not there", line: line) }
        let frame = element.frame, band = readable
        print("SMOKE \(note): \(Int(frame.minY))-\(Int(frame.maxY)) in \(Int(band.lowerBound))-\(Int(band.upperBound))")
        XCTAssertTrue(frame.minY >= band.lowerBound && frame.maxY <= band.upperBound, "\(note): off the readable part", line: line)
    }

    /// Opening a card brings all of it into view, whichever card was open before.
    func testNutritionCardOpensInView() {
        launch("nutrition")
        XCTAssertTrue(option("Egg white scramble").waitForExistence(timeout: 20))
        // The macros open too: the least room there is.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calories today'")).firstMatch.tap()
        sleep(1)
        for (step, i) in [2, 0, 1, 2].enumerated() {
            let (name, lastFood) = Self.breakfast[i]
            toggleByHand(name)
            sleep(2)
            shoot("nutrition-open-\(step)-\(name)")
            XCTAssertEqual(toggles("Hide").count, 1, "one card open at a time")
            checkInView(option(name), "\(step) \(name), name")
            checkInView(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", lastFood)).firstMatch,
                        "\(step) \(name), last food")
        }
        toggle("Egg white scramble").tap()
        sleep(2)
        shoot("nutrition-closed")
        XCTAssertEqual(toggles("Hide").count, 0, "the card didn't close")
        checkInView(option("Egg white scramble"), "closed card")
    }

    /// Logging, unlogging and paging leave no other card open behind them.
    func testNutritionSelecting() {
        launch("nutrition")
        XCTAssertTrue(option("Egg white scramble").waitForExistence(timeout: 20))
        toggleByHand("Protein pancakes")
        sleep(2)
        XCTAssertEqual(toggles("Hide").count, 1, "the card didn't open")
        option("Oats and berries").tap()
        XCTAssertTrue(option("Oats and berries").wait(for: \.isSelected, toEqual: true, timeout: 5), "not logged")
        sleep(1)
        shoot("nutrition-logged-other-open")
        XCTAssertEqual(toggles("Hide").count, 0, "the card that wasn't picked is still open")
        checkInView(option("Oats and berries"), "logged card")
        option("Oats and berries").tap()
        XCTAssertTrue(option("Oats and berries").wait(for: \.isSelected, toEqual: false, timeout: 5), "not unlogged")
        sleep(1)
        shoot("nutrition-unlogged")

        launch("nutrition") // the fixture's answer to a log has lunch eaten too
        XCTAssertTrue(option("Egg white scramble").waitForExistence(timeout: 20))
        toggleByHand("Egg white scramble")
        sleep(2)
        XCTAssertEqual(toggles("Hide").count, 1, "the card didn't open")
        if !app.buttons["Next meal"].firstMatch.isHittable { app.swipeDown(velocity: .slow) }
        tap("Next meal")
        XCTAssertTrue(option("Chicken burrito bowl").waitForExistence(timeout: 5))
        sleep(1)
        shoot("nutrition-next-meal")
        checkInView(app.buttons["Previous meal"].firstMatch, "pager after turning")
        tap("Previous meal")
        sleep(1)
        XCTAssertEqual(toggles("Hide").count, 0, "a card stayed open on a meal that was left")
        shoot("nutrition-back")
    }

    /// The Basics card and "View more alternatives" open in view, and so do the meals in them.
    func testNutritionBasicsAndMore() {
        launch("nutrition")
        XCTAssertTrue(option("Egg white scramble").waitForExistence(timeout: 20))
        tap("Next meal")
        XCTAssertTrue(option("Chicken burrito bowl").waitForExistence(timeout: 5))
        sleep(1)
        let basics = app.buttons["Basics"].firstMatch
        for _ in 0..<6 where basics.frame.maxY > readable.upperBound { app.swipeUp(velocity: .slow) }
        basics.tap()
        sleep(2)
        shoot("nutrition-basics-open")
        checkInView(basics, "Basics")
        checkInView(option("Chicken and rice"), "first of Basics")

        toggleByHand("Beef and potatoes")
        sleep(2)
        shoot("nutrition-basics-foods")
        XCTAssertEqual(toggles("Hide").count, 1, "the meal in Basics didn't open")
        checkInView(option("Beef and potatoes"), "meal in Basics, name")
        checkInView(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Mixed vegetables'")).firstMatch,
                    "meal in Basics, last food")

        let more = app.buttons["View more alternatives"].firstMatch
        for _ in 0..<6 where more.frame.maxY > readable.upperBound { app.swipeUp(velocity: .slow) }
        more.tap()
        sleep(2)
        shoot("nutrition-more-open")
        checkInView(option("Tuna pasta"), "first of the alternatives")
    }

    /// A log the server turns down goes back to how it was, and says so.
    func testNutritionFailedLog() {
        launch("nutrition", scenario: "write-error")
        XCTAssertTrue(option("Protein pancakes").waitForExistence(timeout: 20))
        bringUp("Protein pancakes", line: #line)
        option("Protein pancakes").tap()
        sleep(2)
        shoot("nutrition-log-failed")
        XCTAssertFalse(option("Protein pancakes").isSelected, "a failed log still looks logged")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Couldn't log that")).firstMatch.exists, "no message")
    }
}
