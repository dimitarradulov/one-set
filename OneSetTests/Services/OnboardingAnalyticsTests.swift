import Foundation
import Testing
@testable import OneSet

@MainActor
final class RecordingAnalyticsService: AnalyticsService {
  private(set) var identifiedAccountIDs: [String] = []
  private(set) var resetCount = 0
  private(set) var events: [AnalyticsEvent] = []
  private(set) var timeline: [String] = []

  func identify(accountID: String) {
    identifiedAccountIDs.append(accountID)
    timeline.append("identify:\(accountID)")
  }

  func reset() {
    resetCount += 1
    timeline.append("reset")
  }

  func track(_ event: AnalyticsEvent) {
    events.append(event)
    timeline.append("event:\(event.name)")
  }
}

@MainActor
private struct EmptyAccountSetupService: AccountSetupService {
  func lookup(for user: AuthenticatedUser) async throws -> AccountSetup? { nil }
  func save(_ setup: AccountSetup, for user: AuthenticatedUser) async throws -> AccountSetup { setup }
}

@MainActor
struct OnboardingAnalyticsTests {
  private func makeDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  @Test
  func newAccountOnboardingFlowEmitsStartedStepsAndCompletedWithCycle() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let analytics = RecordingAnalyticsService()
    let store = FileOnboardingProgressStore(fileURL: directory.appending(path: "progress.json"))
    let repository = try WorkoutRepository(databaseURL: directory.appending(path: "workouts.sqlite"))
    let authentication = AuthenticationModel(service: PreviewAuthenticationService(startsSignedIn: true))
    let model = OnboardingModel(
      catalog: .bundled,
      setupService: EmptyAccountSetupService(),
      progressStore: store,
      workoutRepository: repository
    )
    model.analytics = analytics
    model.onResolvedAccountChange = { if let id = $0 { analytics.identify(accountID: id) } }

    await model.resolveAccountSetup(using: authentication)
    #expect(analytics.timeline.prefix(2) == ["identify:preview-user", "event:onboarding_started"])
    #expect(analytics.events == [.onboardingStarted])

    model.showPrograms()
    #expect(analytics.events.last == .onboardingStepCompleted(step: .preferences))

    let program = try #require(ProgramCatalog.bundled.program(id: "machine-full-body"))
    model.path.append(.programDetail(program.id))
    model.selectProgram(program.id)
    #expect(analytics.events.last == .onboardingStepCompleted(step: .programSelection))

    #expect(model.completeSetupFromTrial(alertOnFailure: false))
    #expect(analytics.events == [
      .onboardingStarted,
      .onboardingStepCompleted(step: .preferences),
      .onboardingStepCompleted(step: .programSelection),
      .onboardingCompleted(
        trainingFrequency: 3,
        preferredUnit: .kilograms,
        programID: program.id,
        programName: program.name
      ),
      .cycleStarted(
        programID: program.id,
        programName: program.name,
        isNewEnrollment: true,
        source: .onboarding
      )
    ])
  }

  @Test
  func switchingProgramsEmitsNewAndReturningEnrollmentFlags() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let analytics = RecordingAnalyticsService()
    let store = FileOnboardingProgressStore(fileURL: directory.appending(path: "progress.json"))
    let repository = try WorkoutRepository(databaseURL: directory.appending(path: "workouts.sqlite"))
    let setup = AccountSetup(
      preferredUnit: .kilograms,
      trainingDays: 3,
      programID: "machine-full-body",
      cycleID: UUID()
    )
    var progress = OnboardingProgress(
      weightUnit: setup.preferredUnit,
      trainingDays: setup.trainingDays,
      selectedProgramID: setup.programID,
      nextStep: .overview
    )
    progress.completed = CompletedOnboarding(setup: setup, needsUpload: false)
    progress.cycles = ProgramCycleState(
      selectedProgramID: setup.programID,
      selectedCycleID: setup.cycleID,
      knownCycles: [
        AccountCycle(cycleID: setup.cycleID, programID: setup.programID, startedAt: "2026-01-01T00:00:00Z", preferences: [])
      ],
      discoveryComplete: true,
      pendingCreations: []
    )
    try store.save(progress, accountID: "preview-user")

    let authentication = AuthenticationModel(service: PreviewAuthenticationService(startsSignedIn: true))
    let model = OnboardingModel(
      catalog: .bundled,
      setupService: CatalogAccountSetupStub(setup: setup),
      progressStore: store,
      workoutRepository: repository
    )
    model.analytics = analytics
    await model.resolveAccountSetup(using: authentication)

    let target = try #require(ProgramCatalog.bundled.program(id: "push-pull-legs"))
    let original = try #require(ProgramCatalog.bundled.program(id: "machine-full-body"))

    model.switchToProgram(target.id, using: authentication)
    #expect(analytics.events == [
      .cycleStarted(
        programID: target.id,
        programName: target.name,
        isNewEnrollment: true,
        source: .programSwitch
      )
    ])

    model.switchToProgram(original.id, using: authentication)
    #expect(analytics.events.last == .cycleStarted(
      programID: original.id,
      programName: original.name,
      isNewEnrollment: false,
      source: .programSwitch
    ))
  }

  @Test
  func startingAndFinishingWorkoutEmitsSessionEventsOnlyWhenSaved() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let analytics = RecordingAnalyticsService()
    let store = FileOnboardingProgressStore(fileURL: directory.appending(path: "progress.json"))
    let repository = try WorkoutRepository(databaseURL: directory.appending(path: "workouts.sqlite"))
    let program = try #require(ProgramCatalog.bundled.program(id: "machine-full-body"))
    let workout = try #require(program.workouts.first)
    let firstExercise = try #require(workout.exercises.first)
    let setup = AccountSetup(
      preferredUnit: .kilograms,
      trainingDays: 3,
      programID: program.id,
      cycleID: UUID()
    )
    var progress = OnboardingProgress(
      weightUnit: setup.preferredUnit,
      trainingDays: setup.trainingDays,
      selectedProgramID: setup.programID,
      nextStep: .overview
    )
    progress.completed = CompletedOnboarding(setup: setup, needsUpload: false)
    try store.save(progress, accountID: "preview-user")

    let authentication = AuthenticationModel(service: PreviewAuthenticationService(startsSignedIn: true))
    let model = OnboardingModel(
      catalog: .bundled,
      setupService: CatalogAccountSetupStub(setup: setup),
      progressStore: store,
      workoutRepository: repository
    )
    model.analytics = analytics
    await model.resolveAccountSetup(using: authentication)

    await model.startWorkout(programID: program.id, workoutID: workout.id, accountID: "preview-user")
    #expect(analytics.events == [
      .sessionStarted(
        programID: program.id,
        programName: program.name,
        workoutTemplateID: workout.id,
        workoutName: workout.name,
        trainingWeek: 1
      )
    ])

    // Finishing with no completed sets fails and must not emit session_completed.
    #expect(!model.finishActiveWorkout(note: nil))
    #expect(analytics.events.count == 1)

    let activeSession = try #require(model.activeWorkoutSession)
    _ = try repository.saveDraft(
      sessionID: activeSession.id,
      accountID: "preview-user",
      slotID: firstExercise.id,
      weightInput: "50",
      repsInput: "10"
    )
    #expect(model.completeWorkoutSet(slotID: firstExercise.id))
    #expect(model.finishActiveWorkout(note: nil))
    #expect(analytics.events.count == 2)
    guard case .sessionCompleted(
      let programID,
      let programName,
      let workoutTemplateID,
      let workoutName,
      let trainingWeek,
      let durationSeconds,
      let completedCount,
      let unperformedCount
    ) = analytics.events.last else {
      Issue.record("Expected sessionCompleted event")
      return
    }
    #expect(programID == program.id)
    #expect(programName == program.name)
    #expect(workoutTemplateID == workout.id)
    #expect(workoutName == workout.name)
    #expect(trainingWeek == 1)
    #expect(durationSeconds >= 0)
    #expect(completedCount == 1)
    #expect(unperformedCount == workout.exercises.count - 1)
  }
}
