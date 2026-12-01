import SwiftUI
import UIKit

struct RestAlertsScreen: View {
  @Bindable var model: RestAlertsModel
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    Form {
      Section {
        Toggle("Rest alerts", isOn: toggleBinding)
          .accessibilityHint("Notifies you on this device when your rest ends. The explanation below has details.")
          .accessibilityIdentifier("restAlerts.toggle")
      } footer: {
        Text(
          "Get a notification on this device when your rest ends. Alerts vibrate instead of playing a sound when the silent switch is on. This setting applies to this device only."
        )
          .accessibilityIdentifier("restAlerts.explanation")
      }
      .listRowBackground(OneSetColors.surface)

      if let warning = model.warning {
        RestAlertsWarningSection(warning: warning, openSettings: openSystemSettings)
      }
    }
    .scrollContentBackground(.hidden)
    .background(OneSetColors.background)
    .navigationTitle("Rest alerts")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .tabBar)
    .accessibilityIdentifier("restAlerts.screen")
    .task(id: scenePhase) {
      if scenePhase == .active { await model.refreshStatus() }
    }
    .onChange(of: model.warning) { _, warning in
      if let warning { AccessibilityNotification.Announcement(warning.announcement).post() }
    }
  }

  private var toggleBinding: Binding<Bool> {
    Binding(
      get: { model.isEnabled },
      set: { newValue in Task { await model.setEnabled(newValue) } }
    )
  }

  private func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
  }
}

/// Explains why rest alerts may not arrive and links to iOS Settings.
private struct RestAlertsWarningSection: View {
  let warning: RestAlertsWarning
  let openSettings: () -> Void

  var body: some View {
    Section {
      message
      Button("Open Settings", action: openSettings)
        .accessibilityIdentifier("restAlerts.openSettings")
    }
    .listRowBackground(OneSetColors.surface)
  }

  @ViewBuilder private var message: some View {
    switch warning {
    case .notificationsOff:
      headline("Notifications are off for OneSet")
        .accessibilityIdentifier("restAlerts.notificationsOff")
      detail("Rest alerts stay on. Allow notifications for OneSet in iOS Settings to receive them.")
    case .timeSensitiveOff:
      headline("Time-sensitive alerts are off for OneSet, so Focus modes may silence rest alerts")
        .accessibilityIdentifier("restAlerts.timeSensitiveOff")
    case .permissionDenied:
      detail(
        "Rest alerts need notification permission. Allow notifications for OneSet in iOS Settings, then turn this on again."
      )
        .accessibilityIdentifier("restAlerts.denied")
    }
  }

  private func headline(_ text: String) -> some View {
    Text(text)
      .font(OneSetTypography.body)
      .foregroundStyle(OneSetColors.textPrimary)
  }

  private func detail(_ text: String) -> some View {
    Text(text)
      .font(OneSetTypography.label)
      .foregroundStyle(OneSetColors.textSecondary)
  }
}

private extension RestAlertsWarning {
  /// Read by VoiceOver when the warning appears.
  var announcement: String {
    switch self {
    case .notificationsOff:
      "Notifications are off for OneSet. Rest alerts stay on. Allow notifications in iOS Settings to receive them."
    case .timeSensitiveOff:
      "Time-sensitive alerts are off for OneSet, so Focus modes may silence rest alerts. Allow them in iOS Settings."
    case .permissionDenied:
      "Rest alerts stay off. Allow notifications for OneSet in iOS Settings, then turn this on again."
    }
  }
}
