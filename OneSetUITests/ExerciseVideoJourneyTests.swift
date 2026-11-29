import XCTest

@MainActor
final class ExerciseVideoJourneyTests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["ONESET_UI_TEST_ID"] = UUID().uuidString
  }

  func testCachedExerciseVideoPlaysInsteadOfPlaceholder() {
    launch("--ui-exercise-video")

    XCTAssertTrue(app.staticTexts["exerciseDetail.title"].waitForExistence(timeout: 5))
    let video = element("exerciseDetail.video")
    XCTAssertTrue(video.waitForExistence(timeout: 5))
    XCTAssertEqual(video.label, "Exercise video")
    XCTAssertFalse(app.staticTexts["exerciseDetail.videoPlaceholder"].exists)
    XCTAssertFalse(element("exerciseDetail.videoLoading").exists)
    attachScreenshot(named: "exercise-video-playing")

    app.buttons["exerciseDetail.techniqueDisclosure"].tap()
    XCTAssertTrue(app.staticTexts["exerciseDetail.techniqueGuidance"].waitForExistence(timeout: 3))
  }

  func testUnavailableExerciseVideoShowsPlaceholderAndKeepsGuidance() {
    launch("--ui-exercise-video-unavailable")

    XCTAssertTrue(app.staticTexts["exerciseDetail.title"].waitForExistence(timeout: 5))
    let placeholder = app.staticTexts["exerciseDetail.videoPlaceholder"]
    XCTAssertTrue(placeholder.waitForExistence(timeout: 5))
    XCTAssertTrue(placeholder.label.contains("No exercise video yet"))
    XCTAssertFalse(element("exerciseDetail.video").exists)
    attachScreenshot(named: "exercise-video-unavailable")

    app.buttons["exerciseDetail.techniqueDisclosure"].tap()
    XCTAssertTrue(app.staticTexts["exerciseDetail.techniqueGuidance"].waitForExistence(timeout: 3))
  }

  func testDownloadingExerciseVideoShowsLoadingWithoutBlockingGuidance() {
    launch("--ui-exercise-video-loading")

    XCTAssertTrue(app.staticTexts["exerciseDetail.title"].waitForExistence(timeout: 5))
    let loading = element("exerciseDetail.videoLoading")
    XCTAssertTrue(loading.waitForExistence(timeout: 5))
    XCTAssertEqual(loading.label, "Loading exercise video")
    XCTAssertFalse(element("exerciseDetail.video").exists)
    XCTAssertFalse(app.staticTexts["exerciseDetail.videoPlaceholder"].exists)

    app.buttons["exerciseDetail.techniqueDisclosure"].tap()
    XCTAssertTrue(app.staticTexts["exerciseDetail.techniqueGuidance"].waitForExistence(timeout: 3))
  }

  private func launch(_ route: String) {
    app.launchArguments = [route]
    app.launch()
  }

  private func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any)[identifier]
  }

  private func attachScreenshot(named name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
