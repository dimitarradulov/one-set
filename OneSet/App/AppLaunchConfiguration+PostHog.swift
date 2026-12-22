import Foundation

/// Outcome of reading the PostHog project configuration from the app's build configuration.
enum PostHogConfiguration: Equatable, Sendable {
  case configured(apiKey: String, host: String)
  /// The API key is missing, empty, unexpanded, or still a build placeholder.
  case unconfigured
}

extension AppLaunchConfiguration {
  static let postHogAPIKeyInfoKey = "PostHogAPIKey"
  static let postHogHostInfoKey = "PostHogHost"
  static let defaultPostHogHost = "https://eu.i.posthog.com"

  /// Reads the PostHog API key and host without failing. `.unconfigured` keeps analytics disabled.
  static func postHogConfiguration(
    infoDictionary: [String: Any]? = Bundle.main.infoDictionary
  ) -> PostHogConfiguration {
    guard let apiKey = configuredValue(for: postHogAPIKeyInfoKey, in: infoDictionary) else {
      return .unconfigured
    }
    let host = configuredValue(for: postHogHostInfoKey, in: infoDictionary) ?? defaultPostHogHost
    return .configured(apiKey: apiKey, host: host)
  }
}
