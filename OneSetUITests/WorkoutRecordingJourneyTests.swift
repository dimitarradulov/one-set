import XCTest

@MainActor
final class WorkoutRecordingJourneyTests: OneSetUITestCase {
  func testRecordingShowsEmptyAndPreviousPerformanceWithCapturedGuidance() {
    relaunch(with: ["--ui-auth-restored", "--ui-setup-completed", "--ui-workouts-reset"])
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))

    // First use shows an honest empty result and instructions from the captured template.
    for day in 1...3 {
      app.buttons["overview.day.\(day).preview"].tap()
      XCTAssertTrue(app.buttons["workoutPreview.start"].waitForExistence(timeout: 3))
      app.buttons["workoutPreview.start"].tap()
      let weight = firstRecordingField(suffix: ".weight")
      XCTAssertTrue(weight.waitForExistence(timeout: 3))
      if day == 1 {
        let empty = app.staticTexts["recording.previous.empty.machine-full-body-workout-a-hack-squat-machine"]
        XCTAssertTrue(empty.waitForExistence(timeout: 3))
        weight.tap()
        weight.typeText("100")
        let reps = firstRecordingField(suffix: ".reps")
        reps.tap()
        reps.typeText("10")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recording.set.toggle.")).firstMatch.tap()
        XCTAssertFalse(app.buttons["recording.guidance.machine-full-body-workout-a-hack-squat-machine"].exists)
        let exercise = app.buttons["recording.exercise.machine-full-body-workout-a-hack-squat-machine.open"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 3))
        exercise.tap()
        XCTAssertEqual(app.staticTexts["exerciseDetail.title"].label, "Hack Squat Machine")
        XCTAssertTrue(app.staticTexts["exerciseDetail.techniqueGuidance"].label.contains("Step 1. Load the machine and step onto the platform under the shoulder pads."))
        XCTAssertTrue(app.staticTexts["exerciseDetail.videoPlaceholder"].exists)
        attachScreenshot(named: "recording-exercise-instructions")
        XCTAssertFalse(app.buttons["exerciseDetail.warmupDisclosure"].exists)
        XCTAssertFalse(app.staticTexts["exerciseDetail.warmupLoads"].exists)
        attachScreenshot(named: "recording-exercise-detail")
        navigationBack().tap()
        XCTAssertEqual(firstRecordingField(suffix: ".weight").value as? String, "100")
        XCTAssertEqual(firstRecordingField(suffix: ".reps").value as? String, "10")
        XCTAssertTrue(app.buttons["recording.set.toggle.machine-full-body-workout-a-hack-squat-machine"].label.contains("Undo"))
      } else {
        let weightField = firstRecordingField(suffix: ".weight")
        weightField.tap()
        weightField.typeText("50")
        let reps = firstRecordingField(suffix: ".reps")
        reps.tap()
        reps.typeText("8")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recording.set.toggle.")).firstMatch.tap()
      }
      app.swipeUp()
      if day == 1 {
        app.swipeUp()
        app.swipeUp()
        attachScreenshot(named: "recording-bottom-spacing")
      }
      app.buttons["recording.finish"].tap()
      XCTAssertTrue(app.buttons["finish.confirm"].waitForExistence(timeout: 3))
      app.buttons["finish.confirm"].tap()
      XCTAssertTrue(app.buttons["completedSummary.done"].waitForExistence(timeout: 3))
      XCTAssertTrue(app.otherElements["completedSummary.totalVolume"].exists || app.staticTexts["completedSummary.totalVolume"].exists)
      if day == 1 {
        XCTAssertFalse(app.staticTexts["completedSummary.prCount"].exists)
        XCTAssertFalse(app.otherElements["completedSummary.prCount"].exists)
      }
      app.buttons["completedSummary.done"].tap()
      XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 3))
    }

    // Completing the three required days opens Week 2, where Day 1 has a useful prior set.
    app.buttons["overview.day.1.preview"].tap()
    app.buttons["workoutPreview.start"].tap()
    let previous = app.descendants(matching: .any)["recording.previous.machine-full-body-workout-a-hack-squat-machine"]
    XCTAssertTrue(previous.waitForExistence(timeout: 3))
    XCTAssertTrue(previous.label.contains("100 lb × 10 reps"))
    XCTAssertTrue(previous.label.contains("Previous in this workout"))
    XCTAssertTrue(firstRecordingField(suffix: ".weight").value as? String == "-")
    attachScreenshot(named: "recording-previous-performance")
    app.buttons["recording.exercise.machine-full-body-workout-a-hack-squat-machine.open"].tap()
    let heaviest = app.staticTexts["exerciseDetail.heaviestWeightValue"]
    XCTAssertTrue(heaviest.waitForExistence(timeout: 5))
    XCTAssertTrue(heaviest.label.contains("100 lb"), heaviest.label)
    app.buttons["exerciseDetail.historyTab"].tap()
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "100 lb × 10 reps")).firstMatch.waitForExistence(timeout: 5))
    attachScreenshot(named: "exercise-performance-recorded-history")
  }
}
