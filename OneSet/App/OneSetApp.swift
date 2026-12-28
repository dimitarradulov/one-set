import SwiftUI
import ClerkKit
#if DEBUG
import UIKit
#endif

@main
struct OneSetApp: App {
  private let restAlerts: RestAlertsModel
  private let sessionLiveActivity: SessionLiveActivityModel
  @State private var onboarding: OnboardingModel
  @State private var authentication: AuthenticationModel
  @State private var subscriptionSettings: SubscriptionSettingsModel
  @Environment(\.scenePhase) private var scenePhase
  private let subscriptionAccounts: (any SubscriptionAccountSelecting)?

  #if DEBUG
  @State private var isDevelopmentSession = false
  #endif

  init() {
    #if DEBUG
    if ProcessInfo.processInfo.environment["ONESET_UI_TEST_ID"] != nil {
      UIView.setAnimationsEnabled(false)
    }
    #endif
    // Without a key Clerk stays unconfigured, so sign-in is unavailable instead of using the wrong instance.
    if let publishableKey = AppLaunchConfiguration.clerkPublishableKey() {
      Clerk.configure(publishableKey: publishableKey)
    }

    ExerciseVideoAudioSession.configure()
    let arguments = ProcessInfo.processInfo.arguments
    let dependencies = AppDependencies.live(arguments: arguments)
    let launch = AppLaunchConfiguration(arguments: arguments)
    let restAlerts = Self.makeRestAlerts(launch: launch)
    self.restAlerts = restAlerts
    let sessionLiveActivity = Self.makeSessionLiveActivity()
    self.sessionLiveActivity = sessionLiveActivity
    let model = OnboardingModel(
      catalog: dependencies.catalog,
      setupService: dependencies.accountSetup,
      cycleService: dependencies.accountCycles,
      previousPerformanceService: dependencies.previousPerformance,
      progressService: dependencies.accountProgress,
      completedSessionUploadService: dependencies.completedSessionUpload,
      sessionHistoryService: dependencies.sessionHistory,
      subscriptionAccess: dependencies.subscriptionAccess,
      paywallHost: dependencies.paywallHost,
      paywallApproval: dependencies.paywallApproval,
      progressStore: dependencies.onboardingProgress,
      workoutRepositoryFactory: dependencies.workoutRepositoryFactory,
      restAlerts: restAlerts,
      sessionLiveActivity: sessionLiveActivity,
      initialPath: launch.onboardingPath,
      initialSelectedProgramID: launch.selectedProgramID,
      initialProgramPath: launch.programPath,
      initialSettingsPath: launch.settingsPath,
      initialMainTab: launch.selectedMainTab
    )
    model.trainingDays = launch.trainingDays
    model.accountDeletion = dependencies.accountDeletion
    model.exerciseVideos = dependencies.exerciseVideos
    model.exerciseThumbnails = dependencies.exerciseThumbnails
    model.analytics = dependencies.analytics
    #if DEBUG
    if arguments.contains("--ui-welcome-account-deleted") { model.noteAccountDeleted() }
    #endif
    let accounts = dependencies.subscriptionAccess as? any SubscriptionAccountSelecting
    subscriptionAccounts = accounts
    Self.connect(model, to: accounts, analytics: dependencies.analytics)
    if let accounts { model.accountSelectionProvider = { accounts.selection } }
    _onboarding = State(initialValue: model)
    _subscriptionSettings = State(initialValue: Self.subscriptionSettings(for: dependencies))
    _authentication = State(initialValue: AuthenticationModel(
      service: dependencies.authentication
    ))
  }

  private static func makeRestAlerts(launch: AppLaunchConfiguration) -> RestAlertsModel {
    #if DEBUG
    if launch.restAlertsTimeSensitiveOff {
      return RestAlertsModel(
        center: InertNotificationCenter(granted: true, allowsTimeSensitive: false),
        store: InMemoryRestAlertsPreferenceStore(isEnabled: true)
      )
    }
    if ProcessInfo.processInfo.environment["ONESET_UI_TEST_ID"] != nil {
      return RestAlertsModel(center: InertNotificationCenter(), store: InMemoryRestAlertsPreferenceStore())
    }
    #endif
    return RestAlertsModel(center: SystemNotificationCenter(), store: UserDefaultsRestAlertsPreferenceStore())
  }

  private static func makeSessionLiveActivity() -> SessionLiveActivityModel {
    #if DEBUG
    if ProcessInfo.processInfo.environment["ONESET_UI_TEST_ID"] != nil {
      return SessionLiveActivityModel(center: InertLiveActivityCenter())
    }
    #endif
    return SessionLiveActivityModel(center: SystemLiveActivityCenter())
  }

  /// Tells the account owner and analytics about account changes and confirmed sign-outs, and
  /// lets the account owner finish a purchase before an explicit sign-out changes identity.
  private static func connect(
    _ model: OnboardingModel,
    to accounts: (any SubscriptionAccountSelecting)?,
    analytics: any AnalyticsService
  ) {
    model.onResolvedAccountChange = { accountID in
      accounts?.selectAccount(accountID)
      if let accountID { analytics.identify(accountID: accountID) }
    }
    model.beforeSignOut = { await accounts?.waitUntilNoInteractiveOperation() }
    model.onConfirmedSignOut = { accountID in
      accounts?.removeSavedAccessAfterSignOut(accountID: accountID)
      analytics.reset()
    }
  }

  private static func subscriptionSettings(for dependencies: AppDependencies) -> SubscriptionSettingsModel {
    SubscriptionSettingsModel(
      access: dependencies.subscriptionAccess, host: dependencies.paywallHost,
      approval: dependencies.paywallApproval)
  }

  private var onboardingFlow: OnboardingFlowView {
    var flow = OnboardingFlowView(model: onboarding, authentication: authentication, subscription: subscriptionSettings)
    #if DEBUG
    flow.onDevelopmentSignIn = {
      let dependencies = AppDependencies.development()
      onboarding = OnboardingModel(
        catalog: dependencies.catalog,
        setupService: dependencies.accountSetup,
      cycleService: dependencies.accountCycles,
        previousPerformanceService: dependencies.previousPerformance,
        progressService: dependencies.accountProgress,
        completedSessionUploadService: dependencies.completedSessionUpload,
        sessionHistoryService: dependencies.sessionHistory,
        subscriptionAccess: dependencies.subscriptionAccess,
        paywallHost: dependencies.paywallHost,
        paywallApproval: dependencies.paywallApproval,
        progressStore: dependencies.onboardingProgress,
        workoutRepositoryFactory: dependencies.workoutRepositoryFactory,
        restAlerts: restAlerts,
        sessionLiveActivity: sessionLiveActivity
      )
      onboarding.accountDeletion = dependencies.accountDeletion
      onboarding.exerciseVideos = dependencies.exerciseVideos
      onboarding.exerciseThumbnails = dependencies.exerciseThumbnails
      onboarding.analytics = dependencies.analytics
      authentication = AuthenticationModel(service: dependencies.authentication)
      subscriptionSettings = Self.subscriptionSettings(for: dependencies)
      let accounts = dependencies.subscriptionAccess as? any SubscriptionAccountSelecting
      Self.connect(onboarding, to: accounts, analytics: dependencies.analytics)
      isDevelopmentSession = true
    }
    flow.onDevelopmentSignOut = {
      guard isDevelopmentSession else { return }
      let dependencies = AppDependencies.live(arguments: ProcessInfo.processInfo.arguments)
      onboarding = OnboardingModel(
        catalog: dependencies.catalog,
        setupService: dependencies.accountSetup,
      cycleService: dependencies.accountCycles,
        previousPerformanceService: dependencies.previousPerformance,
        progressService: dependencies.accountProgress,
        completedSessionUploadService: dependencies.completedSessionUpload,
        sessionHistoryService: dependencies.sessionHistory,
        subscriptionAccess: dependencies.subscriptionAccess,
        paywallHost: dependencies.paywallHost,
        paywallApproval: dependencies.paywallApproval,
        progressStore: dependencies.onboardingProgress,
        workoutRepositoryFactory: dependencies.workoutRepositoryFactory,
        restAlerts: restAlerts,
        sessionLiveActivity: sessionLiveActivity
      )
      onboarding.accountDeletion = dependencies.accountDeletion
      onboarding.exerciseVideos = dependencies.exerciseVideos
      onboarding.exerciseThumbnails = dependencies.exerciseThumbnails
      onboarding.analytics = dependencies.analytics
      authentication = AuthenticationModel(service: dependencies.authentication)
      subscriptionSettings = Self.subscriptionSettings(for: dependencies)
      let accounts = dependencies.subscriptionAccess as? any SubscriptionAccountSelecting
      Self.connect(onboarding, to: accounts, analytics: dependencies.analytics)
      isDevelopmentSession = false
    }
    #endif
    return flow
  }

  var body: some Scene {
    WindowGroup {
      #if DEBUG
      if let paywallPreview = AppLaunchConfiguration(arguments: ProcessInfo.processInfo.arguments).paywallPreview {
        PaywallPreviewRoute(state: paywallPreview).tint(OneSetColors.accent)
      } else {
        mainContent
      }
      #else
      mainContent
      #endif
    }
  }

  @ViewBuilder private var mainContent: some View {
    onboardingFlow
      .id(ObjectIdentifier(authentication))
      .tint(OneSetColors.accent)
      .task { await restAlerts.load() }
      .task { onboarding.reconcileSessionLiveActivity() }
      .environment(Clerk.shared)
      .onChange(of: authentication.signedInUser?.id) { _, accountID in
        // Clerk lost or changed identity: drop the old account's access right away.
        if accountID != subscriptionAccounts?.selection?.accountID { subscriptionAccounts?.selectAccount(nil) }
        if accountID == nil { onboarding.analytics.reset() }
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active {
          subscriptionAccounts?.appDidReturnToForeground()
          onboarding.reconcileSessionLiveActivity()
        } else if phase == .background {
          sessionLiveActivity.appDidEnterBackground()
        }
      }
      #if DEBUG
      .task {
        if ProcessInfo.processInfo.arguments.contains("--ui-apple-auth-error") {
          await authentication.signInWithApple()
        } else if ProcessInfo.processInfo.arguments.contains("--ui-google-auth-error") {
          await authentication.signInWithGoogle()
        }
      }
      #endif
  }
}
