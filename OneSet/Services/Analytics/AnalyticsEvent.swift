import Foundation

enum AnalyticsPropertyValue: Equatable, Sendable {
  case string(String)
  case int(Int)
  case bool(Bool)

  var anyValue: Any {
    switch self {
    case .string(let value): value
    case .int(let value): value
    case .bool(let value): value
    }
  }
}

enum AnalyticsEvent: Equatable, Sendable {
  enum OnboardingAnalyticsStep: String, Equatable, Sendable {
    case preferences
    case programSelection = "program_selection"
  }

  enum CycleStartSource: String, Equatable, Sendable {
    case onboarding
    case programSwitch = "program_switch"
  }

  case onboardingStarted
  case onboardingStepCompleted(step: OnboardingAnalyticsStep)
  case onboardingCompleted(
    trainingFrequency: Int,
    preferredUnit: WeightUnit,
    programID: TrainingProgram.ID,
    programName: String?
  )
  case cycleStarted(
    programID: TrainingProgram.ID,
    programName: String?,
    isNewEnrollment: Bool,
    source: CycleStartSource
  )
  case sessionStarted(
    programID: TrainingProgram.ID,
    programName: String?,
    workoutTemplateID: WorkoutTemplate.ID,
    workoutName: String,
    trainingWeek: Int
  )
  case sessionCompleted(
    programID: TrainingProgram.ID,
    programName: String?,
    workoutTemplateID: WorkoutTemplate.ID,
    workoutName: String,
    trainingWeek: Int,
    sessionDurationSeconds: Int,
    completedWorkingSetsCount: Int,
    unperformedExercisesCount: Int
  )

  var name: String {
    switch self {
    case .onboardingStarted: "onboarding_started"
    case .onboardingStepCompleted: "onboarding_step_completed"
    case .onboardingCompleted: "onboarding_completed"
    case .cycleStarted: "cycle_started"
    case .sessionStarted: "session_started"
    case .sessionCompleted: "session_completed"
    }
  }

  var properties: [String: AnalyticsPropertyValue] {
    switch self {
    case .onboardingStarted:
      return [:]
    case .onboardingStepCompleted(let step):
      return ["step": .string(step.rawValue)]
    case .onboardingCompleted(let trainingFrequency, let preferredUnit, let programID, let programName):
      var values: [String: AnalyticsPropertyValue] = [
        "training_frequency": .int(trainingFrequency),
        "preferred_unit": .string(preferredUnit.rawValue),
        "program_id": .string(programID)
      ]
      if let programName { values["program_name"] = .string(programName) }
      return values
    case .cycleStarted(let programID, let programName, let isNewEnrollment, let source):
      var values: [String: AnalyticsPropertyValue] = [
        "program_id": .string(programID),
        "is_new_enrollment": .bool(isNewEnrollment),
        "source": .string(source.rawValue)
      ]
      if let programName { values["program_name"] = .string(programName) }
      return values
    case .sessionStarted(let programID, let programName, let workoutTemplateID, let workoutName, let trainingWeek):
      var values: [String: AnalyticsPropertyValue] = [
        "program_id": .string(programID),
        "workout_template_id": .string(workoutTemplateID),
        "workout_name": .string(workoutName),
        "training_week": .int(trainingWeek)
      ]
      if let programName { values["program_name"] = .string(programName) }
      return values
    case .sessionCompleted(
      let programID,
      let programName,
      let workoutTemplateID,
      let workoutName,
      let trainingWeek,
      let sessionDurationSeconds,
      let completedWorkingSetsCount,
      let unperformedExercisesCount
    ):
      var values: [String: AnalyticsPropertyValue] = [
        "program_id": .string(programID),
        "workout_template_id": .string(workoutTemplateID),
        "workout_name": .string(workoutName),
        "training_week": .int(trainingWeek),
        "session_duration_seconds": .int(sessionDurationSeconds),
        "completed_working_sets_count": .int(completedWorkingSetsCount),
        "unperformed_exercises_count": .int(unperformedExercisesCount)
      ]
      if let programName { values["program_name"] = .string(programName) }
      return values
    }
  }
}
