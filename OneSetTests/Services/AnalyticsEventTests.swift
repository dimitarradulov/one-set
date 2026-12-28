import Testing
@testable import OneSet

struct AnalyticsEventTests {
  private let forbiddenPIIKeys: Set<String> = ["email", "name", "first_name", "last_name", "full_name", "phone"]

  @Test
  func onboardingStartedHasExpectedNameAndNoProperties() {
    let event = AnalyticsEvent.onboardingStarted
    #expect(event.name == "onboarding_started")
    #expect(event.properties.isEmpty)
  }

  @Test
  func onboardingStepCompletedEncodesStep() {
    let preferences = AnalyticsEvent.onboardingStepCompleted(step: .preferences)
    #expect(preferences.name == "onboarding_step_completed")
    #expect(preferences.properties == ["step": .string("preferences")])

    let programSelection = AnalyticsEvent.onboardingStepCompleted(step: .programSelection)
    #expect(programSelection.properties == ["step": .string("program_selection")])
  }

  @Test
  func onboardingCompletedEncodesPreferencesAndProgram() {
    let event = AnalyticsEvent.onboardingCompleted(
      trainingFrequency: 3,
      preferredUnit: .kilograms,
      programID: "machine-full-body",
      programName: "Machine Full Body"
    )
    #expect(event.name == "onboarding_completed")
    #expect(event.properties == [
      "training_frequency": .int(3),
      "preferred_unit": .string("kg"),
      "program_id": .string("machine-full-body"),
      "program_name": .string("Machine Full Body")
    ])
    #expect(Set(event.properties.keys).isDisjoint(with: forbiddenPIIKeys))
  }

  @Test
  func cycleStartedEncodesEnrollmentAndSource() {
    let event = AnalyticsEvent.cycleStarted(
      programID: "push-pull-legs",
      programName: "Push Pull Legs",
      isNewEnrollment: true,
      source: .programSwitch
    )
    #expect(event.name == "cycle_started")
    #expect(event.properties == [
      "program_id": .string("push-pull-legs"),
      "program_name": .string("Push Pull Legs"),
      "is_new_enrollment": .bool(true),
      "source": .string("program_switch")
    ])
    #expect(Set(event.properties.keys).isDisjoint(with: forbiddenPIIKeys))
  }

  @Test
  func sessionStartedEncodesProgramAndWorkout() {
    let event = AnalyticsEvent.sessionStarted(
      programID: "machine-full-body",
      programName: "Machine Full Body",
      workoutTemplateID: "machine-full-body-workout-a",
      workoutName: "Workout A",
      trainingWeek: 2
    )
    #expect(event.name == "session_started")
    #expect(event.properties == [
      "program_id": .string("machine-full-body"),
      "program_name": .string("Machine Full Body"),
      "workout_template_id": .string("machine-full-body-workout-a"),
      "workout_name": .string("Workout A"),
      "training_week": .int(2)
    ])
    #expect(Set(event.properties.keys).isDisjoint(with: forbiddenPIIKeys))
  }

  @Test
  func sessionCompletedEncodesMetricsAndOmitsProgramNameWhenNil() {
    let event = AnalyticsEvent.sessionCompleted(
      programID: "machine-full-body",
      programName: nil,
      workoutTemplateID: "machine-full-body-workout-a",
      workoutName: "Workout A",
      trainingWeek: 1,
      sessionDurationSeconds: 1800,
      completedWorkingSetsCount: 3,
      unperformedExercisesCount: 2
    )
    #expect(event.name == "session_completed")
    #expect(event.properties == [
      "program_id": .string("machine-full-body"),
      "workout_template_id": .string("machine-full-body-workout-a"),
      "workout_name": .string("Workout A"),
      "training_week": .int(1),
      "session_duration_seconds": .int(1800),
      "completed_working_sets_count": .int(3),
      "unperformed_exercises_count": .int(2)
    ])
    #expect(Set(event.properties.keys).isDisjoint(with: forbiddenPIIKeys))
  }
}
