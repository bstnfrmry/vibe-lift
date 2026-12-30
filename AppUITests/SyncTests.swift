import XCTest

/// The whole path in the simulator. tools/test.sh starts a receiver with a plan for today, then checks the database.
final class SyncTests: XCTestCase {
    func testSync() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let url = env["VIBE_URL"], let key = env["VIBE_KEY"] else { throw XCTSkip("Run tools/test.sh") }
        let app = XCUIApplication()
        app.launchEnvironment = ["VIBE_URL": url, "VIBE_KEY": key, "TEST_HEALTH": "1"]
        app.launch()
        let confirm = app.buttons["confirm"], distance = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '10.04'")).firstMatch
        let end = Date.now.addingTimeInterval(90)
        while Date.now < end, !(confirm.exists && confirm.isHittable && distance.exists) {
            for title in ["Turn On All", "Allow"] {
                let b = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
                if b.exists, b.isHittable, b.isEnabled { b.tap() }
            }
            usleep(300_000)
        }
        XCTAssert(distance.exists, app.debugDescription)
        // Imported from last week.
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '6 / 6 / 4'")).firstMatch.exists, app.debugDescription)
        // A weight changed before the first set outlives a sync.
        app.buttons["90 kg"].tap()
        app.buttons["More"].firstMatch.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(app.buttons["92.5 kg"].waitForExistence(timeout: 5))
        sleep(8)
        XCTAssert(app.buttons["92.5 kg"].exists)
        confirm.tap()
        XCTAssert(app.buttons["Set 1, 6 reps"].waitForExistence(timeout: 5))
        app.buttons["One rep less"].tap(); confirm.tap()
        XCTAssert(app.buttons["Set 2, 5 reps"].waitForExistence(timeout: 5))
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Add a note'")).firstMatch
        note.tap(); note.typeText("Knee fine")
        app.buttons["Done"].firstMatch.tap()
        sleep(8)
        // Still there without the Mac's address, and after a restart.
        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssert(app.buttons["Set 2, 5 reps"].waitForExistence(timeout: 20))
        sleep(3)
    }
}
