import XCTest

/// Settings > Subscription with the subscription fakes. Nothing here touches RevenueCat.
@MainActor
final class SubscriptionSettingsTests: XCTestCase {
  private var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["ONESET_UI_TEST_ID"] = UUID().uuidString
  }

  func testInactiveOffersPlansAfterAFreshCheck() {
    openSubscription("--ui-settings-subscription-inactive")
    XCTAssertTrue(status(contains: "No active subscription"))
    let plans = app.buttons["subscription.primaryAction"]
    XCTAssertEqual(plans.label, "See plans")
    plans.tap()
    XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: 5))
    app.buttons["paywall.close"].tap()
    XCTAssertTrue(app.buttons["subscription.primaryAction"].waitForExistence(timeout: 5))
  }

  // MARK: Helpers

  private func openSubscription(_ route: String) {
    launch(route)
    XCTAssertTrue(app.navigationBars["Subscription"].waitForExistence(timeout: 8))
  }

  private func launch(_ arguments: String...) {
    app.launchArguments = ["--ui-auth-test"] + arguments
    app.launch()
  }

  private func status(contains text: String) -> Bool {
    let element = app.descendants(matching: .any)["subscription.status"]
    guard element.waitForExistence(timeout: 5) else { return false }
    let predicate = NSPredicate(format: "label CONTAINS %@", text)
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
  }
}
