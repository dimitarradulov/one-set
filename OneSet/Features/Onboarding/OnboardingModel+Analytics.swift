import Foundation

extension OnboardingModel {
  func trackOnboardingStarted() {
    analytics.track(.onboardingStarted)
  }

  func trackOnboardingStepCompleted(_ step: AnalyticsEvent.OnboardingAnalyticsStep) {
    analytics.track(.onboardingStepCompleted(step: step))
  }

  func trackOnboardingCompleted(setup: AccountSetup) {
    let programName = catalog.program(id: setup.programID)?.name
    analytics.track(
      .onboardingCompleted(
        trainingFrequency: setup.trainingDays,
        preferredUnit: setup.preferredUnit,
        programID: setup.programID,
        programName: programName
      )
    )
    analytics.track(
      .cycleStarted(
        programID: setup.programID,
        programName: programName,
        isNewEnrollment: true,
        source: .onboarding
      )
    )
  }

  func trackProgramSwitchCycleStarted(programID: TrainingProgram.ID, isNewEnrollment: Bool) {
    analytics.track(
      .cycleStarted(
        programID: programID,
        programName: catalog.program(id: programID)?.name,
        isNewEnrollment: isNewEnrollment,
        source: .programSwitch
      )
    )
  }

  func trackSessionStarted(_ session: WorkoutSession, programName: String) {
    analytics.track(
      .sessionStarted(
        programID: session.programID,
        programName: programName,
        workoutTemplateID: session.workoutID,
        workoutName: session.workoutName,
        trainingWeek: session.week
      )
    )
  }

  func trackSessionCompleted(_ session: WorkoutSession) {
    let durationSeconds = max(0, Int((session.finishedAt ?? .now).timeIntervalSince(session.startedAt)))
    let completedCount = session.completedExerciseCount
    let unperformedCount = max(0, session.exercises.count - completedCount)
    analytics.track(
      .sessionCompleted(
        programID: session.programID,
        programName: session.resolvedProgramName ?? catalog.program(id: session.programID)?.name,
        workoutTemplateID: session.workoutID,
        workoutName: session.workoutName,
        trainingWeek: session.week,
        sessionDurationSeconds: durationSeconds,
        completedWorkingSetsCount: completedCount,
        unperformedExercisesCount: unperformedCount
      )
    )
  }
}
