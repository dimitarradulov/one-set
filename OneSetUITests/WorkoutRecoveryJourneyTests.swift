import XCTest

@MainActor
final class WorkoutRecoveryJourneyTests: OneSetUITestCase {
  func testRecordingDiscardZeroSetFinishSignOutGuardAndRestRecovery() {
    relaunch(with: ["--ui-auth-restored", "--ui-setup-completed", "--ui-workouts-reset", "--ui-elapsed-session"])
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))
    app.buttons["overview.day.1.preview"].tap()
    XCTAssertFalse(app.staticTexts["recording.duration"].exists)
    app.buttons["workoutPreview.start"].tap()
    XCTAssertTrue(app.buttons["recording.discard"].waitForExistence(timeout: 3))

    mainTab("Settings").tap()
    tapAccountSignOut()
    XCTAssertTrue(app.alerts["Couldn’t sign out"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.alerts["Couldn’t sign out"].staticTexts.containing(
      NSPredicate(format: "label CONTAINS[c] 'finish or discard'")
    ).firstMatch.exists)
    app.alerts["Couldn’t sign out"].buttons["OK"].tap()
    mainTab("Program").tap()
    XCTAssertTrue(app.buttons["recording.discard"].waitForExistence(timeout: 3))

    XCTAssertGreaterThanOrEqual(durationSeconds(app.staticTexts["recording.duration"].label), 120)
    app.buttons["recording.discard"].tap()
    let keepWorkout = app.alerts.buttons.matching(
      NSPredicate(format: "label CONTAINS[c] 'Keep'")
    ).firstMatch
    XCTAssertTrue(keepWorkout.waitForExistence(timeout: 3), app.debugDescription)
    keepWorkout.tap()
    XCTAssertTrue(app.buttons["recording.finish"].exists)
    app.buttons["recording.finish"].tap()
    app.buttons["finish.confirm"].tap()
    XCTAssertTrue(app.alerts.buttons["Keep recording"].waitForExistence(timeout: 3))
    attachScreenshot(named: "recording-finish-empty-discard")
    app.alerts.buttons["Keep recording"].tap()
    app.buttons["recording.discard"].tap()
    app.alerts.buttons["Discard workout"].tap()
    XCTAssertTrue(app.staticTexts["workoutPreview.title"].waitForExistence(timeout: 3))
    mainTab("History").tap()
    XCTAssertTrue(app.staticTexts["No completed workouts yet"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history.session.")).firstMatch.exists)
    relaunch(with: ["--ui-auth-restored", "--ui-setup-completed", "--ui-main-tabs"])
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))
    app.buttons["overview.day.1.preview"].tap()
    app.buttons["workoutPreview.start"].tap()
    XCTAssertLessThan(durationSeconds(app.staticTexts["recording.duration"].label), 60)
    let weight = firstRecordingField(suffix: ".weight")
    XCTAssertTrue(weight.waitForExistence(timeout: 3))
    weight.tap()
    weight.typeText("100")
    let reps = firstRecordingField(suffix: ".reps")
    reps.tap()
    reps.typeText("10")
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recording.set.toggle.")).firstMatch.tap()
    XCTAssertTrue(app.otherElements["recording.rest.countdown"].waitForExistence(timeout: 3))
    attachScreenshot(named: "recording-rest-active")

    relaunch(with: ["--ui-auth-restored", "--ui-setup-completed"])
    XCTAssertTrue(app.otherElements["recording.rest.countdown"].waitForExistence(timeout: 5))
    app.buttons["recording.discard"].tap()
    app.alerts.buttons["Discard workout"].tap()
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["overview.day.1.preview"].waitForExistence(timeout: 3))
  }
}
