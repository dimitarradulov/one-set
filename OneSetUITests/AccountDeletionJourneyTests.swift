import XCTest

@MainActor
final class AccountDeletionJourneyTests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    // Relaunches in this journey retain storage; the next test gets a fresh identity.
    app.launchEnvironment["ONESET_UI_TEST_ID"] = UUID().uuidString
    if app.state != .notRunning {
      app.terminate()
    }
  }

  func testConfirmedDeletionReturnsToWelcomeWithMessageOnce() {
    relaunch(with: ["--ui-account-deletion"])
    let delete = app.buttons["accountDeletion.delete"]
    XCTAssertTrue(delete.waitForExistence(timeout: 5))
    delete.tap()
    let dialog = app.alerts["Delete your account?"]
    XCTAssertTrue(dialog.waitForExistence(timeout: 3))
    dialog.buttons["Delete account"].tap()

    XCTAssertTrue(app.buttons["continue.email"].waitForExistence(timeout: 8))
    let notice = app.descendants(matching: .any)["welcome.accountDeletedNotice"]
    XCTAssertTrue(notice.waitForExistence(timeout: 3))
    XCTAssertEqual(notice.label, "Your account was deleted.")

    relaunch(with: ["--ui-welcome"])
    XCTAssertTrue(app.buttons["continue.email"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.descendants(matching: .any)["welcome.accountDeletedNotice"].exists)
  }

  private func relaunch(with additionalArguments: [String]) {
    if app.state != .notRunning {
      app.terminate()
    }
    app.launchArguments = ["--ui-auth-test"] + additionalArguments
    app.launch()
  }
}
