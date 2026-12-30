import XCTest

/// Runs through a session with the made-up data, and takes the pictures.
final class DemoTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment = ["DEMO": "1"]
        app.launch()
    }
    private func shoot(_ name: String, after: UInt32 = 900_000) {
        usleep(after)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func drag(_ from: Double, _ to: Double, y: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)), withVelocity: .fast, thenHoldForDuration: 0)
        usleep(700_000)
    }
    private func set(_ n: Int, _ says: String) -> XCUIElement { app.buttons["Set \(n), \(says)"] }

    func testSession() {
        let confirm = app.buttons["confirm"]
        XCTAssert(confirm.waitForExistence(timeout: 20))
        shoot("1-start")
        XCTAssertEqual(confirm.label, "Confirm 6 reps")
        confirm.tap()
        shoot("2-ripple", after: 120_000)
        XCTAssert(set(1, "6 reps").waitForExistence(timeout: 5))
        app.buttons["One rep less"].tap()
        XCTAssertEqual(confirm.label, "Confirm 5 reps")
        confirm.tap()
        // The next set starts from the one that fell short.
        XCTAssert(set(2, "5 reps").waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, "Confirm 5 reps")
        shoot("3-two-sets")
        // Correct the first one.
        set(1, "6 reps").tap()
        app.buttons["One rep less"].tap(); confirm.tap()
        XCTAssert(set(1, "5 reps").waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssert(app.staticTexts["Bench press  ·  set 1 of 3"].waitForExistence(timeout: 5))
        for _ in 1...3 { confirm.tap() }
        XCTAssert(app.staticTexts["Pull-ups  ·  set 1 of 3"].waitForExistence(timeout: 5))
        shoot("4-third")
        for _ in 1...3 { confirm.tap() }
        // To failure: what was done last time, not the top of the range.
        XCTAssert(app.staticTexts["Lateral raise  ·  set 1 of 3"].waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, "Confirm 13 reps")
        for _ in 1...3 { confirm.tap() }
        XCTAssert(app.staticTexts["Cable crunch  ·  set 1 of 2"].waitForExistence(timeout: 5))
        for _ in 1...2 { confirm.tap() }
        shoot("5-finished", after: 450_000)
        XCTAssert(confirm.waitForNonExistence(timeout: 5))
        shoot("6-done", after: 2_500_000)
    }

    /// A session planned for tomorrow can be done today.
    func testAnotherDay() {
        XCTAssert(app.buttons["confirm"].waitForExistence(timeout: 20))
        app.buttons["Sunday, Long run"].tap()
        XCTAssertFalse(app.buttons["Start"].exists)
        app.buttons["Saturday, Lift A"].tap()
        XCTAssert(app.buttons["Start"].waitForExistence(timeout: 5))
        app.buttons["Wednesday, Lift B"].tap()
        // Already done: undo a set to have something left.
        app.staticTexts["Overhead press"].tap()
        app.buttons["Set 3, 6 reps"].press(forDuration: 1.2)
        app.buttons["Clear this set"].tap()
        app.buttons["Do it today"].tap()
        // It moves to today, next to what was planned.
        XCTAssert(app.buttons["On lock screen"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Saturday"].exists)
        XCTAssert(app.buttons["Saturday, Lift B, Lift A"].exists)
        XCTAssert(app.staticTexts["Overhead press  ·  set 3 of 3"].exists)
        shoot("18-two-lifts")
    }

    /// Your own exercise, your own order, another day.
    func testEdit() {
        XCTAssert(app.buttons["confirm"].waitForExistence(timeout: 20))
        app.buttons["Change Lift A"].tap(); shoot("19-menu")
        app.buttons["Add an exercise"].tap()
        let name = app.textFields["Name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Face pull")
        shoot("20-add")
        app.buttons["Add"].tap()
        XCTAssert(app.staticTexts["Face pull  ·  set 1 of 3"].waitForExistence(timeout: 5))
        app.buttons["confirm"].tap()
        XCTAssert(app.staticTexts["Face pull  ·  set 2 of 3"].waitForExistence(timeout: 5))
        app.swipeDown(); app.swipeDown()
        app.buttons["Change Lift A"].tap(); app.buttons["Reorder"].tap()
        let squat = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reorder' AND label CONTAINS 'Squat'")).firstMatch
        XCTAssert(squat.waitForExistence(timeout: 5), app.debugDescription)
        let pull = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Reorder' AND label CONTAINS 'Pull-ups'")).firstMatch
        squat.press(forDuration: 0.6, thenDragTo: pull)
        shoot("21-reorder")
        app.buttons["Done"].tap()
        let bench = app.staticTexts["Bench press"].firstMatch, moved = app.staticTexts["Squat"].firstMatch
        XCTAssert(bench.waitForExistence(timeout: 5))
        XCTAssertLessThan(bench.frame.minY, moved.frame.minY)
        app.buttons["Change Lift A"].tap(); app.buttons["Move to another day"].tap(); app.buttons["Thursday"].tap()
        XCTAssert(app.buttons["Thursday, Easy ride, Lift A"].waitForExistence(timeout: 5) || app.buttons["Thursday, Lift A, Easy ride"].exists)
        XCTAssert(app.buttons["Saturday, nothing planned"].exists)
        shoot("22-moved")
    }

    /// Swiping the week strip changes the week and keeps the day. Swiping below it changes the day.
    func testWeeks() {
        XCTAssert(app.buttons["confirm"].waitForExistence(timeout: 20))
        let week2 = app.buttons["Week 2  ·  January 10"], week1 = app.buttons["Week 1  ·  January 3"]
        week2.tap()
        XCTAssert(app.staticTexts["Easy week. Leave one or two reps in the tank on the big lifts."].waitForExistence(timeout: 5))
        shoot("16-week-note")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        sleep(1)
        let y = app.buttons["Wednesday, Lift B"].frame.midY / app.frame.height
        for _ in 1...2 {
            drag(0.3, 0.75, y: y); XCTAssert(week1.waitForExistence(timeout: 5))
            drag(0.75, 0.3, y: y); XCTAssert(week2.waitForExistence(timeout: 5))
        }
        drag(0.3, 0.75, y: y)
        XCTAssert(week1.waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Saturday"].isHittable)
        shoot("17-last-week")
        drag(0.75, 0.3, y: y)
        XCTAssert(week2.waitForExistence(timeout: 5))
        app.buttons["Monday, Rest"].tap()
        XCTAssert(app.buttons["Week 2  ·  January 5"].waitForExistence(timeout: 5))
        drag(0.2, 0.8, y: 0.7)
        XCTAssert(app.buttons["Week 1  ·  January 4"].waitForExistence(timeout: 5))
        app.buttons["Back to today"].tap()
        XCTAssert(week2.waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Saturday, Lift A"].isHittable)
    }

    func testRest() {
        XCTAssert(app.buttons["confirm"].waitForExistence(timeout: 20))
        app.buttons["Tuesday, Easy run"].tap(); shoot("7-run", after: 1_800_000)
        app.buttons["Wednesday, Lift B"].tap(); shoot("23-wednesday")
        XCTAssertLessThan(app.staticTexts["Wednesday"].frame.height, 60)     // on one line
        app.buttons["Sunday, Long run"].tap(); shoot("8-planned")
        app.buttons["Done as planned"].tap(); shoot("9-reported")
        app.buttons["Friday, Rest"].tap(); shoot("10-rest")
        app.buttons["History"].tap(); shoot("11-history", after: 1_500_000)
        app.staticTexts["Squat"].tap(); shoot("12-squat", after: 1_500_000)
    }

    func testLockScreen() {
        XCTAssert(app.buttons["confirm"].waitForExistence(timeout: 20))
        app.buttons["Start"].tap()
        sleep(1)
        XCUIDevice.shared.press(.home)
        shoot("13-island", after: 1_500_000)
        // The notification centre shows the same thing as the lock screen.
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
        let confirm = springboard.buttons["Confirm 6 reps"]
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        shoot("14-lock", after: 1_500_000)
        XCTAssert(confirm.waitForExistence(timeout: 5), springboard.debugDescription)
        springboard.buttons["One rep less"].firstMatch.tap()
        XCTAssert(springboard.buttons["Confirm 5 reps"].waitForExistence(timeout: 8))
        springboard.buttons["Confirm 5 reps"].firstMatch.tap()
        shoot("15-lock-after", after: 2_000_000)
        app.activate()
        XCTAssert(set(1, "5 reps").waitForExistence(timeout: 8))
    }
}
