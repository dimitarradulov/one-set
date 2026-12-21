import XCTest

@MainActor
class OneSetUITestCase: XCTestCase {
  var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    // Relaunches in this journey retain storage; the next test gets a fresh identity.
    app.launchEnvironment["ONESET_UI_TEST_ID"] = UUID().uuidString
    if app.state != .notRunning {
      app.terminate()
    }
  }

  func navigationBack() -> XCUIElement {
    let floating = app.buttons["BackButton"]
    return floating.exists ? floating : app.navigationBars.buttons.firstMatch
  }

  func mainTab(_ name: String) -> XCUIElement {
    let phoneTab = app.tabBars.buttons[name]
    if phoneTab.exists { return phoneTab }
    // iPad's floating tab items are exposed as cells on current runtimes.
    return app.descendants(matching: .any).matching(NSPredicate(
      format: "label == %@ AND (elementType == %d OR elementType == %d)",
      name, XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.cell.rawValue
    )).firstMatch
  }

  func tapAccountSignOut() {
    app.buttons["account.signOut"].tap()
    XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 3))
    let confirmation = app.alerts["Sign out of OneSet?"]
    if confirmation.exists {
      confirmation.buttons["Sign out"].tap()
    }
  }

  func tapSettingsSignOut() {
    mainTab("Settings").tap()
    tapAccountSignOut()
  }

  func completeSetupFromPreferences(acceptPreview: Bool = false) {
    XCTAssertTrue(app.staticTexts["preferences.title"].waitForExistence(timeout: 3))
    app.buttons["preferences.unit.lb"].tap()
    app.buttons["preferences.continue"].tap()
    programCard("full-body").tap()
    app.buttons["program.detail.select"].tap()
    if !acceptPreview { app.buttons["trial.continueWithoutTrial"].tap() } // Verified Pro skips this tap.
    XCTAssertTrue(app.staticTexts["overview.title"].waitForExistence(timeout: 3))
  }

  func relaunch(with additionalArguments: [String]) {
    if app.state != .notRunning {
      app.terminate()
    }
    app.launchArguments = ["--ui-auth-test"] + additionalArguments
    app.launch()
  }

  func attachScreenshot(named name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  func programCard(_ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: "programs.card.\(id)").firstMatch
  }

  func durationSeconds(_ label: String) -> Int {
    let parts = label.replacingOccurrences(of: "Duration · ", with: "").split(separator: ":")
    guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) else {
      XCTFail("Unexpected duration: \(label)")
      return -1
    }
    return minutes * 60 + seconds
  }

  func firstRecordingField(suffix: String) -> XCUIElement {
    app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'recording.input.' AND identifier ENDSWITH %@", suffix)).firstMatch
  }
}
