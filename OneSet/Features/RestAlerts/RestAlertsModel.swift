import Foundation
import OSLog

/// The single problem the Rest alerts screen explains, most important first.
enum RestAlertsWarning: Equatable {
  /// The setting is on but iOS will not deliver alerts.
  case notificationsOff
  /// The setting is on and alerts are allowed, but Focus modes may hold them silently.
  case timeSensitiveOff
  /// Turning the setting on was refused, until the lifter tries again or leaves.
  case permissionDenied
}

/// Owns the device-local rest alerts setting, the permission flow and rest alert scheduling.
@MainActor @Observable
final class RestAlertsModel {
  nonisolated static let identifier = "workout.rest.complete"

  private(set) var isEnabled = false
  private(set) var status = NotificationStatus(authorization: .notDetermined, allowsTimeSensitive: true)
  /// True after turning the setting on was refused, until the lifter tries again or leaves.
  private var permissionWasDenied = false

  var warning: RestAlertsWarning? {
    if isEnabled && status.authorization == .denied { return .notificationsOff }
    if isEnabled && status.authorization == .authorized && !status.allowsTimeSensitive { return .timeSensitiveOff }
    if permissionWasDenied { return .permissionDenied }
    return nil
  }

  @ObservationIgnored private let center: any NotificationCentering
  @ObservationIgnored private let store: any RestAlertsPreferenceStore
  @ObservationIgnored private let logger = Logger(subsystem: "OneSet", category: "RestAlerts")
  @ObservationIgnored private var restDeadline: Date?
  @ObservationIgnored private var scheduling: Task<Void, Never>?

  init(center: any NotificationCentering, store: any RestAlertsPreferenceStore) {
    self.center = center
    self.store = store
    isEnabled = store.isEnabled ?? false
  }

  /// Reads the saved choice. The first launch with this setting turns it on only for lifters who
  /// already allowed notifications, so they keep their alerts.
  func load() async {
    await readStatus()
    if let saved = store.isEnabled {
      isEnabled = saved
    } else {
      isEnabled = status.authorization == .authorized
      store.isEnabled = isEnabled
    }
    reschedule()
  }

  /// Re-reads the iOS permission, for example after the lifter returns from iOS Settings.
  func refreshStatus() async {
    await readStatus()
    reschedule()
  }

  private func readStatus() async {
    status = await center.status()
  }

  func setEnabled(_ enabled: Bool) async {
    permissionWasDenied = false
    guard enabled else {
      disable()
      reschedule()
      return
    }
    do {
      let granted = try await center.requestAuthorization()
      await readStatus()
      if granted {
        isEnabled = true
        store.isEnabled = true
      } else {
        disable()
        permissionWasDenied = true
      }
    } catch {
      logger.error("Could not request rest alert permission: \(error.localizedDescription)")
      disable()
      permissionWasDenied = true
    }
    reschedule()
  }

  private func disable() {
    isEnabled = false
    store.isEnabled = false
  }

  /// Called when the active rest changes. Never asks for permission.
  func restDeadlineChanged(_ deadline: Date?) {
    restDeadline = deadline
    reschedule()
  }

  private func reschedule() {
    scheduling?.cancel()
    center.removeRestAlert(identifier: Self.identifier)
    guard isEnabled, let deadline = restDeadline, deadline > .now else { return }

    scheduling = Task {
      guard await center.status().authorization == .authorized else { return }
      let remaining = deadline.timeIntervalSinceNow
      guard !Task.isCancelled, remaining > 0 else { return }
      // Submit before yielding so a later change can remove this request.
      center.addRestAlert(identifier: Self.identifier, title: "Rest complete", after: remaining)
    }
  }
}
