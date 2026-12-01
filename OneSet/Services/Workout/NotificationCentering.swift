import Foundation
import OSLog
import UserNotifications

enum NotificationAuthorization: Equatable, Sendable {
  case notDetermined
  case denied
  case authorized
}

/// What iOS currently allows OneSet to deliver.
struct NotificationStatus: Equatable, Sendable {
  var authorization: NotificationAuthorization
  /// Whether time-sensitive notifications may break through Focus modes, including Do Not Disturb.
  var allowsTimeSensitive: Bool
}

/// The notification center operations rest alerts use.
@MainActor
protocol NotificationCentering: AnyObject {
  func status() async -> NotificationStatus
  /// Asks iOS for permission. Returns whether alerts are now allowed.
  func requestAuthorization() async throws -> Bool
  /// Submits a one-shot request synchronously so a later removal can find it. The center decides how
  /// the alert is delivered.
  func addRestAlert(identifier: String, title: String, after interval: TimeInterval)
  func removeRestAlert(identifier: String)
}

/// The system notification center. Delivers rest alerts as time-sensitive notifications so Focus modes
/// let them through, and presents them as a sound while OneSet is in the foreground.
@MainActor
final class SystemNotificationCenter: NSObject, NotificationCentering, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private let logger = Logger(subsystem: "OneSet", category: "NotificationCenter")

  override init() {
    super.init()
    center.delegate = self
  }

  func status() async -> NotificationStatus {
    let settings = await center.notificationSettings()
    let authorization: NotificationAuthorization = switch settings.authorizationStatus {
    case .authorized: .authorized
    case .notDetermined: .notDetermined
    default: .denied
    }
    // Only an explicit iOS "off" warrants a warning; "not supported" is treated as allowed.
    return NotificationStatus(
      authorization: authorization, allowsTimeSensitive: settings.timeSensitiveSetting != .disabled
    )
  }

  func requestAuthorization() async throws -> Bool {
    try await center.requestAuthorization(options: [.alert, .sound])
  }

  func addRestAlert(identifier: String, title: String, after interval: TimeInterval) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.sound = .default
    content.interruptionLevel = .timeSensitive
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    center.add(request) { [logger] error in
      if let error {
        logger.error("Could not schedule rest alert: \(error.localizedDescription)")
      }
    }
  }

  func removeRestAlert(identifier: String) {
    center.removePendingNotificationRequests(withIdentifiers: [identifier])
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    notification.request.identifier == RestAlertsModel.identifier ? [.sound] : []
  }
}

/// Stands in for the system center in UI tests, which must never show system prompts.
@MainActor
final class InertNotificationCenter: NotificationCentering {
  private var granted: Bool
  private let allowsTimeSensitive: Bool

  /// UI tests use the defaults; development routes may preset a permission state to preview it.
  init(granted: Bool = false, allowsTimeSensitive: Bool = true) {
    self.granted = granted
    self.allowsTimeSensitive = allowsTimeSensitive
  }

  func status() async -> NotificationStatus {
    NotificationStatus(
      authorization: granted ? .authorized : .notDetermined, allowsTimeSensitive: allowsTimeSensitive
    )
  }
  func requestAuthorization() async throws -> Bool {
    granted = true
    return true
  }
  func addRestAlert(identifier: String, title: String, after interval: TimeInterval) {}
  func removeRestAlert(identifier: String) {}
}
