import SwiftUI

struct SettingsNavigationView: View {
  @Bindable var model: OnboardingModel
  @Bindable var authentication: AuthenticationModel
  @Bindable var subscription: SubscriptionSettingsModel

  var body: some View {
    NavigationStack(path: $model.settingsPath) {
      Form {
        Section {
          destinationLink(.units)
            .disabled(!model.canChangeUnits)
            .accessibilityHint(model.canChangeUnits ? "" : OnboardingModel.unitsLockedNote)
          destinationLink(.trainingFrequency)
          destinationLink(.restAlerts)
        } header: {
          Text("Training")
            .accessibilityIdentifier("settings.section.training")
        } footer: {
          if !model.canChangeUnits {
            Text(OnboardingModel.unitsLockedNote)
              .accessibilityIdentifier("settings.units.lockedNote")
          }
        }
        .listRowBackground(OneSetColors.surface)

        Section {
          destinationLink(.downloadedVideos)
        } header: {
          Text("Downloads")
            .accessibilityIdentifier("settings.section.downloads")
        }
        .listRowBackground(OneSetColors.surface)

        Section {
          if let emailAddress = authentication.signedInUser?.emailAddress {
            VStack(alignment: .leading, spacing: 4) {
              Text("Signed in as")
                .font(OneSetTypography.label)
                .foregroundStyle(OneSetColors.textSecondary)
              Text(emailAddress)
                .font(OneSetTypography.body)
                .foregroundStyle(OneSetColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.account.email")
            }
          }
          Button {
            Task { await model.signOut(using: authentication) }
          } label: {
            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
          }
          .disabled(authentication.isWorking)
          .accessibilityIdentifier("account.signOut")
          destinationLink(.subscription)
          destinationLink(.accountDeletion)
        } header: {
          Text("Account")
            .accessibilityIdentifier("settings.section.account")
        }
        .listRowBackground(OneSetColors.surface)
      }
      .scrollContentBackground(.hidden)
      .background(OneSetColors.background)
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.large)
      .navigationDestination(for: SettingsDestination.self) { destination in
        if destination == .subscription {
          SubscriptionSettingsScreen(model: subscription, accountID: model.resolvedAccountID)
        } else if destination == .accountDeletion {
          AccountDeletionRoute(onboarding: model, authentication: authentication)
        } else if destination == .units {
          UnitsSettingsScreen(model: model)
        } else if destination == .trainingFrequency {
          TrainingFrequencySettingsScreen(model: model)
        } else if destination == .restAlerts, let restAlerts = model.restAlerts {
          RestAlertsScreen(model: restAlerts)
        } else if destination == .downloadedVideos {
          DownloadedVideosRoute(onboarding: model)
        } else {
          SettingsDestinationScreen(destination: destination)
        }
      }
    }
  }

  private func destinationLink(_ destination: SettingsDestination) -> some View {
    NavigationLink(value: destination) {
      Label(destination.title, systemImage: destination.symbol)
    }
    .accessibilityIdentifier(destination.accessibilityIdentifier)
  }
}

private struct DownloadedVideosRoute: View {
  let onboarding: OnboardingModel
  @State private var model: DownloadedVideosModel

  init(onboarding: OnboardingModel) {
    self.onboarding = onboarding
    _model = State(initialValue: DownloadedVideosModel(
      store: onboarding.exerciseVideos,
      referencesProvider: { onboarding.cachedVideoReferences() }
    ))
  }

  var body: some View {
    DownloadedVideosScreen(model: model, thumbnailStore: onboarding.exerciseThumbnails)
  }
}

private struct SettingsDestinationScreen: View {
  let destination: SettingsDestination

  var body: some View {
    ContentUnavailableView {
      Label("Coming soon", systemImage: destination.symbol)
    } description: {
      Text(destination.explanation)
        .accessibilityIdentifier("settings.destination.explanation")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(OneSetColors.background)
    .accessibilityIdentifier("settings.destination.comingSoon")
    .navigationTitle(destination.title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .tabBar)
  }
}
