import Testing
@testable import OneSet

struct PostHogConfigurationTests {
  @Test
  func readsConfiguredAPIKeyAndHost() {
    let result = AppLaunchConfiguration.postHogConfiguration(infoDictionary: [
      "PostHogAPIKey": "phc_example_key",
      "PostHogHost": "https://us.i.posthog.com"
    ])
    #expect(result == .configured(apiKey: "phc_example_key", host: "https://us.i.posthog.com"))
  }

  @Test(arguments: [nil, "", "   ", "$(POSTHOG_HOST)", "POSTHOG_HOST_PLACEHOLDER"])
  func fallsBackToEUCloudHostWhenHostIsMissingOrUnconfigured(host: String?) {
    var info: [String: Any] = ["PostHogAPIKey": "phc_example_key"]
    if let host { info["PostHogHost"] = host }
    let result = AppLaunchConfiguration.postHogConfiguration(infoDictionary: info)
    #expect(result == .configured(apiKey: "phc_example_key", host: AppLaunchConfiguration.defaultPostHogHost))
  }

  @Test
  func trimsSurroundingWhitespace() {
    let result = AppLaunchConfiguration.postHogConfiguration(infoDictionary: [
      "PostHogAPIKey": " phc_example_key \n",
      "PostHogHost": " https://eu.i.posthog.com \t"
    ])
    #expect(result == .configured(apiKey: "phc_example_key", host: "https://eu.i.posthog.com"))
  }

  @Test(arguments: [
    "",
    "   ",
    "$(POSTHOG_API_KEY)",
    "POSTHOG_DEBUG_API_KEY_PLACEHOLDER",
    "POSTHOG_RELEASE_API_KEY_PLACEHOLDER"
  ])
  func emptyUnexpandedOrPlaceholderAPIKeysAreUnconfigured(value: String) {
    let result = AppLaunchConfiguration.postHogConfiguration(infoDictionary: [
      "PostHogAPIKey": value,
      "PostHogHost": "https://eu.i.posthog.com"
    ])
    #expect(result == .unconfigured)
  }

  @Test
  func missingOrNonStringAPIKeysAreUnconfigured() {
    #expect(AppLaunchConfiguration.postHogConfiguration(infoDictionary: nil) == .unconfigured)
    #expect(AppLaunchConfiguration.postHogConfiguration(infoDictionary: [:]) == .unconfigured)
    #expect(AppLaunchConfiguration.postHogConfiguration(infoDictionary: ["PostHogAPIKey": 42]) == .unconfigured)
  }
}
