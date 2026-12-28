import Foundation
import PostHog

@MainActor
final class PostHogAnalyticsService: AnalyticsService {
  private let isConfigured: Bool
  private var identifiedAccountID: String?

  init(configuration: PostHogConfiguration) {
    guard case .configured(let apiKey, let host) = configuration else {
      isConfigured = false
      return
    }
    let config = PostHogConfig(projectToken: apiKey, host: host)
    config.captureApplicationLifecycleEvents = false
    config.captureScreenViews = false
    config.sessionReplay = false
    #if DEBUG
    config.flushAt = 1
    #endif
    PostHogSDK.shared.setup(config)
    isConfigured = true
  }

  func identify(accountID: String) {
    guard isConfigured, identifiedAccountID != accountID else { return }
    identifiedAccountID = accountID
    PostHogSDK.shared.identify(accountID)
  }

  func reset() {
    guard isConfigured, identifiedAccountID != nil else { return }
    identifiedAccountID = nil
    PostHogSDK.shared.reset()
  }

  func track(_ event: AnalyticsEvent) {
    guard isConfigured else { return }
    let properties = event.properties.mapValues(\.anyValue)
    if properties.isEmpty {
      PostHogSDK.shared.capture(event.name)
    } else {
      PostHogSDK.shared.capture(event.name, properties: properties)
    }
    switch event {
    case .onboardingCompleted, .cycleStarted, .sessionCompleted:
      PostHogSDK.shared.flush()
    case .onboardingStarted, .onboardingStepCompleted, .sessionStarted:
      break
    }
  }
}
