import SwiftUI

struct OnboardingFlowView: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var networkMonitor = WorkoutNetworkMonitor()
  @Bindable var model: OnboardingModel
  @Bindable var authentication: AuthenticationModel
  @Bindable var subscription: SubscriptionSettingsModel

  #if DEBUG
  var onDevelopmentSignIn: (() -> Void)?
  var onDevelopmentSignOut: (() -> Void)?
  #endif

  var body: some View {
    monitoredContent
    .alert("Sign out of OneSet?", isPresented: $model.signOutConfirmationPresented) {
      Button("Cancel", role: .cancel) { }
      Button("Sign out", role: .destructive) {
        Task { await model.confirmSignOut(using: authentication) }
      }
    } message: {
      Text("You’ll need to sign in again to access your account.")
    }
    .alert(model.discardsOnlyPreferenceChanges ? "Discard unsent changes?" : "Discard setup awaiting upload?",
           isPresented: $model.discardSetupPresented) {
      Button("Cancel", role: .cancel) { }
      Button("Sign out and discard", role: .destructive) {
        Task { await model.signOut(using: authentication, discardPending: true) }
      }
    } message: {
      Text(model.discardsOnlyPreferenceChanges
        ? "Your latest unit or training frequency change has not been saved to your account. If you sign out, it will be discarded."
        : "Your setup has not been saved to your account. If you sign out, this device’s setup and pending upload will be deleted.")
    }
    .alert("Keep workouts on this device?", isPresented: $model.pendingSessionSignOutPresented) {
      Button("Cancel", role: .cancel) { }
      Button("Sign out and keep workouts") {
        Task { await model.confirmPendingSessionSignOut(using: authentication) }
      }
    } message: {
      Text(model.pendingSessionSignOutMessage)
    }
    .alert("Couldn’t sign out", isPresented: $model.signOutErrorPresented) {
      Button("OK", role: .cancel) { }
    } message: {
      Text(model.signOutErrorMessage)
    }
    .alert("Couldn’t save progress", isPresented: $model.progressErrorPresented) { } message: {
      Text(model.progressErrorMessage)
    }
    .alert("Workout wasn’t uploaded", isPresented: $model.sessionUploadErrorPresented) {
      Button("OK", role: .cancel) { }
    } message: {
      Text(model.sessionUploadErrorMessage)
    }
    .alert("Workout unavailable", isPresented: $model.workoutErrorPresented) {
      if model.workoutStorageOpenFailed {
        Button("Retry storage") { model.retryWorkoutStorage() }
      }
      Button("OK", role: .cancel) {}
    } message: {
      Text(model.workoutErrorMessage)
    }
    .fullScreenCover(item: $model.completedSessionSummary) { summary in
      CompletedSessionSummaryScreen(summary: summary) {
        model.dismissCompletedSessionSummary()
      }
    }
    .preferredColorScheme(.dark)
  }

  private var monitoredContent: some View {
    Group {
      switch model.setupResolution {
      case .loading, .failed:
        AccountSetupScreen(model: model, authentication: authentication)
      case .idle:
        if model.hasCompletedSetup {
          CompletedSetupTabsView(model: model, authentication: authentication, subscription: subscription)
        } else {
          journey
        }
      }
    }
    .environment(networkMonitor)
    .task {
      networkMonitor.start()
      await model.refreshCatalog()
    }
    .task(id: authentication.signedInUser?.id) {
      await model.resolveAccountSetup(using: authentication)
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-signout-confirmation")
        || ProcessInfo.processInfo.arguments.contains("--ui-setup-upload-discard") {
        await model.signOut(using: authentication)
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-session-signout-confirmation")
        || ProcessInfo.processInfo.arguments.contains("--ui-session-signout-error") {
        await model.signOut(using: authentication)
        if ProcessInfo.processInfo.arguments.contains("--ui-session-signout-error") {
          await model.confirmPendingSessionSignOut(using: authentication)
        }
      }
      #endif
    }
    .task(id: model.resolvedAccountID) {
      guard model.resolvedAccountID == authentication.signedInUser?.id,
            model.resolvedAccountID != nil else { return }
      await model.resumeDeferredSessionUploads(using: authentication)
      await model.retryCompletedUploads(using: authentication)
    }
    #if DEBUG
    .onChange(of: authentication.signedInUser) { oldUser, newUser in
      if oldUser != nil, newUser == nil {
        onDevelopmentSignOut?()
      }
    }
    #endif
    .onChange(of: model.resolvedAccountID) { oldAccount, _ in
      if oldAccount != nil { model.clearSubscriptionPresentation() }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background, let sessionID = model.activeWorkoutSession?.id {
        Task { await model.flushWorkoutEdits(sessionID: sessionID) }
      }
      if phase == .active {
        Task { await model.refreshCatalog() }
        Task {
          await model.uploadCompletedSetup(using: authentication)
          await model.uploadPendingCycles(using: authentication)
        }
        Task { await model.retryPendingSessionUploads(using: authentication) }
      }
    }
    .onChange(of: networkMonitor.isConnected) { _, isConnected in
      guard isConnected else { return }
      Task {
        await model.uploadCompletedSetup(using: authentication)
        await model.uploadPendingCycles(using: authentication)
        await model.retryPendingSessionUploads(using: authentication)
      }
    }
    .onChange(of: authentication.didCompleteAuthentication) { _, didComplete in
      guard didComplete else { return }
      Task {
        await model.resumeDeferredSessionUploads(using: authentication)
      }
    }
  }

  private var welcomeScreen: WelcomeScreen {
    var screen = WelcomeScreen(
      isAuthenticating: authentication.isWorking,
      authenticationError: authentication.errorMessage,
      notice: model.accountDeletedNoticePending ? "Your account was deleted." : nil,
      onContinueWithApple: {
        model.dismissAccountDeletedNotice()
        Task { await authentication.signInWithApple() }
      },
      onContinueWithGoogle: {
        model.dismissAccountDeletedNotice()
        Task { await model.continueWithGoogle(using: authentication) }
      },
      onContinueWithEmail: {
        model.dismissAccountDeletedNotice()
        authentication.begin()
        model.showEmailAuthentication()
      }
    )
    #if DEBUG
    screen.onDevelopmentSignIn = onDevelopmentSignIn
    #endif
    return screen
  }
}

extension OnboardingFlowView {
  private var journey: some View {
    NavigationStack(path: $model.path) {
      welcomeScreen
      .navigationTitle("Welcome")
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: OnboardingRoute.self) { route in
        Group {
          switch route {
          case .preferences:
            TrainingPreferencesScreen(
              weightUnit: $model.weightUnit,
              trainingDays: $model.trainingDays,
              onContinue: model.showPrograms
            )
            .toolbar {
              ToolbarItem(placement: .principal) {
                ProgressPips()
                  .accessibilityLabel("Training preferences, step 1 of 4")
              }
            }
            .toolbarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
          case .programs:
            ProgramSelectionScreen(
              programs: model.programs,
              trainingDays: model.trainingDays,
              selectedProgramID: model.selectedProgramID,
              recoveryMessage: model.programSelectionMessage
            )
            .navigationTitle("Programs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
              ToolbarItem(placement: .principal) {
                ProgressPips(currentStep: 2)
                  .accessibilityLabel("Program selection, step 2 of 4")
              }
            }
          case .programDetail(let programID):
            if let program = model.program(id: programID) {
              ProgramDetailScreen(
                program: program,
                isSelected: model.selectedProgramID == program.id,
                onSelect: { model.selectProgram(program.id) }
              )
              .navigationTitle(program.name)
              .navigationBarTitleDisplayMode(.inline)
              .toolbar(.visible, for: .navigationBar)
              .toolbar {
                ToolbarItem(placement: .principal) {
                  ProgressPips(currentStep: 2)
                    .accessibilityLabel("Program selection, step 2 of 4")
                }
              }
            } else {
              ContentUnavailableView("Program unavailable", systemImage: "dumbbell")
            }
          case .trialPreview(let programID):
            if let program = model.program(id: programID) {
              TrialPreviewScreen(
                program: program,
                status: model.trialStatus(for: programID),
                onSeePlans: { model.presentTrialPlans(programID: programID, using: authentication) },
                onRetryAccess: { Task { await model.retryTrialAccess(programID: programID, using: authentication) } },
                onRetrySave: { model.retryTrialSetupSave(programID: programID, using: authentication) },
                onContinueWithoutTrial: {
                  model.continueWithoutTrial()
                  Task { await model.uploadCompletedSetup(using: authentication) }
                }
              )
                .task(id: model.resolvedAccountID) {
                  await model.watchTrialAccess(programID: programID, using: authentication)
                }
                .paywallSheet(model: Binding(
                  get: { model.paywallRoute == .trialPreview(programID) ? model.paywall : nil },
                  set: { if $0 == nil { model.paywall = nil } }
                ))
                .navigationTitle("Trial preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                  ToolbarItem(placement: .principal) {
                    ProgressPips(currentStep: 3)
                      .accessibilityLabel("Trial preview, step 3 of 4")
                  }
                }
            } else {
              ContentUnavailableView("Program unavailable", systemImage: "dumbbell")
            }
          case .programOverview(let programID):
            if let program = model.program(id: programID) {
              ProgramOverviewScreen(
                program: program,
                uploadMessage: model.uploadMessage,
                onRetryUpload: { Task { await model.uploadCompletedSetup(using: authentication) } },
                preferencesSummary: "Your preferences: \(model.weightUnit.rawValue) · \(model.trainingDays) training days per week",
                currentWeek: model.currentWorkoutWeek(programID: programID),
                completedWorkoutsForWeek: { model.completedWorkoutIDs(programID: programID, week: $0) },
                onPreviewWorkout: { workout, week in
                  model.previewWorkout(programID: programID, workoutID: workout.id, week: week)
                }
              )
                .navigationBarBackButtonHidden(model.hasCompletedSetup)
                .navigationTitle("Program")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                  ToolbarItem(placement: .principal) {
                    ProgressPips(currentStep: 4)
                      .accessibilityLabel("Program overview, step 4 of 4")
                  }
                }
            } else {
              ContentUnavailableView("Program unavailable", systemImage: "dumbbell")
            }
          case .switchingWorkoutPreview:
            ContentUnavailableView("Page unavailable", systemImage: "dumbbell")
          case .workoutPreview(let programID, let workoutID, let week):
            if let program = model.program(id: programID),
               let workoutIndex = program.workouts.firstIndex(where: { $0.id == workoutID }) {
              WorkoutStartPreviewScreen(
                model: model, authentication: authentication,
                program: program, workout: program.workouts[workoutIndex], week: week
              )
              .navigationTitle("Workout preview")
              .navigationBarTitleDisplayMode(.inline)
              .toolbar(.visible, for: .navigationBar)
            } else {
              ContentUnavailableView("Workout unavailable", systemImage: "dumbbell")
            }
          case .workoutRecording(let sessionID):
            if let session = model.activeWorkoutSession, session.id == sessionID {
              WorkoutRecordingScreen(session: session, model: model, authentication: authentication,
                previousPerformances: model.previousPerformances(for: session))
            } else {
              ContentUnavailableView("Workout unavailable", systemImage: "dumbbell")
            }
          case .recordingExerciseDetail(let sessionID, let slotID):
            if let session = model.activeWorkoutSession, session.id == sessionID {
              RecordingExerciseDetailRouteView(session: session, slotID: slotID, model: model, authentication: authentication)
            } else {
              ContentUnavailableView("Exercise unavailable", systemImage: "dumbbell")
            }
          case .exerciseDetail(let programID, let workoutID, let exerciseID, let guidanceExpanded, let initiallyShowingHistory):
            if let program = model.program(id: programID),
               let workout = program.workouts.first(where: { $0.id == workoutID }) {
              ExerciseDetailRouteView(
                workout: workout,
                exerciseID: exerciseID,
                model: model, authentication: authentication,
                initiallyExpanded: guidanceExpanded,
                initiallyShowingHistory: initiallyShowingHistory
              )
            } else {
              ContentUnavailableView("Exercise unavailable", systemImage: "dumbbell")
            }
          case .emailAuthentication:
            LoginScreen(model: authentication)
            .toolbar(.hidden, for: .navigationBar)
          }
        }
        .toolbar {
          if authentication.signedInUser != nil {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Sign out") {
                Task { await model.signOut(using: authentication) }
              }
              .disabled(authentication.isWorking)
              .accessibilityIdentifier("account.signOut")
            }
          }
        }
        .toolbar(authentication.signedInUser == nil ? .automatic : .visible, for: .navigationBar)
      }
    }
    .preferredColorScheme(.dark)
  }

}

#Preview {
  OnboardingFlowView(
    model: OnboardingModel(catalog: .bundled),
    authentication: AuthenticationModel(service: PreviewAuthenticationService()),
    subscription: SubscriptionSettingsModel(
      access: UnconfiguredSubscriptionAccessService(), host: RevenueCatPaywallHost(),
      approval: UnconfiguredPaywallApproval())
  )
}
