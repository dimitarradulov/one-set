import XCTest

extension OnboardingJourneyTests {
  func testEmailSignInCompletesOnboardingAndSignsOut() {
    relaunch(with: [])
    app.buttons["continue.email"].tap()
    XCTAssertEqual(app.staticTexts["login.title"].label, "Continue with email")
    app.textFields["login.email"].tap()
    app.textFields["login.email"].typeText("new@example.com")
    app.buttons["login.sendCode"].tap()

    XCTAssertTrue(app.buttons["login.createAccount"].waitForExistence(timeout: 3))
    app.buttons["login.createAccount"].tap()
    XCTAssertTrue(app.textFields["login.code"].waitForExistence(timeout: 3))
    app.textFields["login.code"].tap()
    app.textFields["login.code"].typeText("123456")
    app.buttons["login.verifyCode"].tap()

    completeSetupFromPreferences()
    XCTAssertEqual(app.staticTexts["overview.title"].label, "Full Body")

    tapSettingsSignOut()
    XCTAssertTrue(app.buttons["continue.email"].waitForExistence(timeout: 5))
  }
}
