import Foundation

@MainActor
protocol AnalyticsService {
  func identify(accountID: String)
  func reset()
  func track(_ event: AnalyticsEvent)
}

@MainActor
struct NoOpAnalyticsService: AnalyticsService {
  func identify(accountID: String) {}
  func reset() {}
  func track(_ event: AnalyticsEvent) {}
}
