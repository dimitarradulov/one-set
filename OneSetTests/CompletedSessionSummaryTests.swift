import Foundation
import Testing
@testable import OneSet

struct CompletedSessionSummaryTests {
  private let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

  private func makeExercise(
    slotID: String,
    exerciseKey: String,
    name: String = "Exercise",
    order: Int = 0
  ) -> WorkoutSession.Exercise {
    WorkoutSession.Exercise(
      slotID: slotID,
      exerciseKey: exerciseKey,
      name: name,
      order: order,
      repTarget: RepTarget(minimum: 6, maximum: 10),
      instructions: "",
      stoppingGuidance: "",
      warmupGuidance: "",
      restSeconds: 180,
      videoKey: nil
    )
  }

  private func makeSession(
    id: UUID = UUID(),
    accountID: String = "user-1",
    programID: String = "ppl",
    programName: String = "Push / Pull / Legs",
    workoutName: String = "Push A",
    startedOffset: TimeInterval,
    duration: TimeInterval = 2_400,
    finished: Bool = true,
    unit: WeightUnit = .kilograms,
    note: String? = nil,
    exercises: [WorkoutSession.Exercise],
    sets: [String: WorkoutSession.SetEntry]
  ) -> WorkoutSession {
    let start = baseDate.addingTimeInterval(startedOffset)
    let finish = start.addingTimeInterval(duration)
    return WorkoutSession(
      id: id,
      accountID: accountID,
      cycleID: UUID(),
      programID: programID,
      resolvedProgramName: programName,
      week: 1,
      workoutID: "w1",
      dayNumber: 1,
      workoutName: workoutName,
      startedAt: start,
      finishedAt: finished ? finish : start,
      note: note,
      exercises: exercises,
      setEntries: sets,
      weightUnit: unit
    )
  }

  @Test
  func totalVolumeSumsValidCompletedSetsAndExcludesUnperformed() {
    let exercises = [
      makeExercise(slotID: "s1", exerciseKey: "bench", name: "Bench Press", order: 0),
      makeExercise(slotID: "s2", exerciseKey: "row", name: "Row", order: 1),
      makeExercise(slotID: "s3", exerciseKey: "dip", name: "Dip", order: 2),
      makeExercise(slotID: "s4", exerciseKey: "curl", name: "Curl", order: 3)
    ]
    let sets: [String: WorkoutSession.SetEntry] = [
      "s1": .init(weightInput: "82.5", repsInput: "8", completedAt: baseDate, recordedWeightUnit: .kilograms),
      "s2": .init(weightInput: "60", repsInput: "10", completedAt: baseDate, recordedWeightUnit: .kilograms),
      "s3": .init(weightInput: "0", repsInput: "12", completedAt: baseDate, recordedWeightUnit: .kilograms),
      "s4": .init(weightInput: "20", repsInput: "10", completedAt: nil, recordedWeightUnit: .kilograms)
    ]
    let session = makeSession(startedOffset: 0, duration: 2_535, exercises: exercises, sets: sets)

    let summary = CompletedSessionSummary.make(session: session, programName: "Push / Pull / Legs", priorSessions: [])

    #expect(summary.totalVolume == 1_260)
    #expect(summary.weightUnit == .kilograms)
    #expect(summary.completedExerciseCount == 3)
    #expect(summary.totalExerciseCount == 4)
    #expect(summary.formattedDuration == "42:15")
    #expect(summary.personalRecordCount == 0)
  }

  @Test
  func firstTimeExerciseDoesNotCountAsPR() {
    let bench = makeExercise(slotID: "s1", exerciseKey: "bench")
    let session = makeSession(
      startedOffset: 0,
      exercises: [bench],
      sets: ["s1": .init(weightInput: "100", repsInput: "8", completedAt: baseDate, recordedWeightUnit: .kilograms)]
    )

    let summary = CompletedSessionSummary.make(session: session, programName: "Full Body", priorSessions: [])
    #expect(summary.personalRecordCount == 0)
  }

  @Test
  func heavierWeightAndMoreRepsAtSameWeightCountAsPRs() {
    let bench = makeExercise(slotID: "s1", exerciseKey: "bench")
    let squat = makeExercise(slotID: "s2", exerciseKey: "squat", order: 1)
    let press = makeExercise(slotID: "s3", exerciseKey: "press", order: 2)

    let prior = makeSession(
      programID: "full-body",
      programName: "Full Body",
      startedOffset: -86_400,
      exercises: [bench, squat, press],
      sets: [
        "s1": .init(weightInput: "100", repsInput: "8", completedAt: baseDate.addingTimeInterval(-86_000), recordedWeightUnit: .kilograms),
        "s2": .init(weightInput: "120", repsInput: "6", completedAt: baseDate.addingTimeInterval(-86_000), recordedWeightUnit: .kilograms),
        "s3": .init(weightInput: "50", repsInput: "10", completedAt: baseDate.addingTimeInterval(-86_000), recordedWeightUnit: .kilograms)
      ]
    )

    let current = makeSession(
      programID: "ppl",
      programName: "Push / Pull / Legs",
      startedOffset: 0,
      exercises: [bench, squat, press],
      sets: [
        "s1": .init(weightInput: "102.5", repsInput: "6", completedAt: baseDate, recordedWeightUnit: .kilograms),
        "s2": .init(weightInput: "120", repsInput: "7", completedAt: baseDate, recordedWeightUnit: .kilograms),
        "s3": .init(weightInput: "50", repsInput: "10", completedAt: baseDate, recordedWeightUnit: .kilograms)
      ]
    )

    let summary = CompletedSessionSummary.make(session: current, programName: "Push / Pull / Legs", priorSessions: [prior])
    #expect(summary.personalRecordCount == 2)
  }

  @Test
  func crossUnitComparisonAvoidsFalsePRAndIgnoresLaterOrOtherAccountSessions() {
    let bench = makeExercise(slotID: "s1", exerciseKey: "bench")
    // 220.462 lb == 100 kg
    let priorPounds = makeSession(
      startedOffset: -86_400,
      unit: .pounds,
      exercises: [bench],
      sets: ["s1": .init(weightInput: "220.46", repsInput: "8", completedAt: baseDate.addingTimeInterval(-86_000), recordedWeightUnit: .pounds)]
    )
    let otherAccount = makeSession(
      accountID: "user-2",
      startedOffset: -40_000,
      unit: .kilograms,
      exercises: [bench],
      sets: ["s1": .init(weightInput: "50", repsInput: "1", completedAt: baseDate.addingTimeInterval(-39_000), recordedWeightUnit: .kilograms)]
    )
    let target = makeSession(
      startedOffset: 0,
      unit: .kilograms,
      exercises: [bench],
      sets: ["s1": .init(weightInput: "100", repsInput: "8", completedAt: baseDate, recordedWeightUnit: .kilograms)]
    )
    let later = makeSession(
      startedOffset: 86_400,
      unit: .kilograms,
      exercises: [bench],
      sets: ["s1": .init(weightInput: "140", repsInput: "5", completedAt: baseDate.addingTimeInterval(86_500), recordedWeightUnit: .kilograms)]
    )

    let summary = CompletedSessionSummary.make(
      session: target,
      programName: "Full Body",
      priorSessions: [priorPounds, otherAccount, later]
    )
    #expect(summary.personalRecordCount == 0)
  }
}
