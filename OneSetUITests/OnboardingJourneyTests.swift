import XCTest

@MainActor
final class OnboardingJourneyTests: OneSetUITestCase {
  func testProgramSwitchReviewsAndSurvivesOfflineRelaunch() {
    relaunch(with: ["--ui-switch-test", "--ui-progress-keep"])
    XCTAssertTrue(app.buttons["overview.switch"].waitForExistence(timeout: 5))
    app.buttons["overview.switch"].tap()
    XCTAssertTrue(programCard("bro-split").waitForExistence(timeout: 5))
    programCard("bro-split").tap()
    XCTAssertTrue(app.staticTexts["program.detail.title"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["program.detail.title"].label, "Bro Split")
    navigationBack().tap()
    XCTAssertTrue(programCard("bro-split").waitForExistence(timeout: 5))
    programCard("bro-split").tap()
    XCTAssertTrue(app.buttons["program.detail.select"].waitForExistence(timeout: 5))
    app.buttons["program.detail.select"].tap()
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["overview.title"].label, "Bro Split")
    relaunch(with: ["--ui-switch-test", "--ui-progress-keep"])
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.staticTexts["overview.title"].label, "Bro Split")
    app.buttons["overview.switch"].tap()
    XCTAssertTrue(programCard("machine-full-body").waitForExistence(timeout: 5))
    programCard("machine-full-body").tap()
    let resume = app.buttons["program.detail.select"]
    XCTAssertTrue(resume.waitForExistence(timeout: 5))
    XCTAssertEqual(resume.label, "Resume this program")
    resume.tap()
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 5))
    XCTAssertNotEqual(app.staticTexts["overview.title"].label, "Bro Split")
  }
}
