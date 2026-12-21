import Foundation
import Testing
@testable import OneSet

struct WorkoutBannerAndWarmupTests {
  @Test(arguments: [
    ("general-gym", "WorkoutBannerGeneralGym"),
    ("upper-body", "WorkoutBannerUpperBody"),
    ("lower-body", "WorkoutBannerLowerBody"),
    ("chest-push", "WorkoutBannerChestPush"),
    ("back-pull", "WorkoutBannerBackPull"),
    ("shoulders", "WorkoutBannerShoulders"),
    ("arms", "WorkoutBannerArms"),
  ])
  func knownBannerIdentifiersResolveToMatchingAsset(identifier: String, expected: String) {
    #expect(WorkoutBannerAsset.assetName(for: identifier) == expected)
  }

  @Test(arguments: [nil, "", "unknown-focus"])
  func missingOrUnknownBannerIdentifiersFallBackToGeneralGym(identifier: String?) {
    #expect(WorkoutBannerAsset.assetName(for: identifier) == "WorkoutBannerGeneralGym")
  }

  @Test
  func warmupRangesComputeExpectedLoadsForValidWorkingWeights() {
    let exercise = WorkoutSession.Exercise(
      slot: WorkoutExercise(
        id: "slot-squat",
        exerciseKey: "squat",
        name: "Hack Squat Machine",
        repTarget: RepTarget(minimum: 8, maximum: 12)
      ),
      order: 1
    )

    let ranges100 = exercise.warmupRanges(for: "100")
    #expect(ranges100.count == 3)
    #expect(ranges100[0] == .init(minimumLoad: 40, maximumLoad: 50, reps: 6...8))
    #expect(ranges100[1] == .init(minimumLoad: 65, maximumLoad: 70, reps: 3...5))
    #expect(ranges100[2] == .init(minimumLoad: 80, maximumLoad: 85, reps: 1...3))

    let ranges200 = exercise.warmupRanges(for: "200")
    #expect(ranges200.count == 3)
    #expect(ranges200[0] == .init(minimumLoad: 80, maximumLoad: 100, reps: 6...8))
    #expect(ranges200[1] == .init(minimumLoad: 130, maximumLoad: 140, reps: 3...5))
    #expect(ranges200[2] == .init(minimumLoad: 160, maximumLoad: 170, reps: 1...3))
  }

  @Test(arguments: ["", "0", "-50", "abc", "nan", "inf"])
  func warmupRangesReturnEmptyForInvalidWorkingWeights(input: String) {
    let exercise = WorkoutSession.Exercise(
      slot: WorkoutExercise(
        id: "slot-squat",
        exerciseKey: "squat",
        name: "Hack Squat Machine",
        repTarget: RepTarget(minimum: 8, maximum: 12)
      ),
      order: 1
    )

    #expect(exercise.warmupRanges(for: input).isEmpty)
  }

  @Test
  @MainActor
  func finishedSessionDurationStaysFrozenAtFinishedAt() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let repository = try WorkoutRepository(databaseURL: directory.appending(path: "workouts.sqlite"))
    let workout = WorkoutTemplate(id: "day-1", name: "Day 1", exercises: [
      WorkoutExercise(
        id: "slot-a",
        exerciseKey: "press",
        name: "Chest Press",
        repTarget: RepTarget(minimum: 8, maximum: 12)
      ),
    ])
    let program = TrainingProgram(
      id: "program-1",
      name: "Full Body",
      format: "A",
      emphasis: "Strength",
      workouts: [workout]
    )
    let startedAt = Date(timeIntervalSince1970: 1_800_000_000)
    let finishedAt = startedAt.addingTimeInterval(150)
    let session = WorkoutSession(
      accountID: "duration-account",
      cycleID: UUID(),
      program: program,
      workout: workout,
      week: 1,
      day: 1,
      weightUnit: .pounds,
      startedAt: startedAt
    )

    _ = try repository.start(session)
    _ = try repository.saveDraft(
      sessionID: session.id,
      accountID: session.accountID,
      slotID: "slot-a",
      weightInput: "100",
      repsInput: "10"
    )
    _ = try repository.completeSet(
      sessionID: session.id,
      accountID: session.accountID,
      slotID: "slot-a",
      at: startedAt.addingTimeInterval(60)
    )
    let finished = try repository.finish(
      sessionID: session.id,
      accountID: session.accountID,
      note: nil,
      at: finishedAt
    )

    let model = HistoryModel(
      accountID: session.accountID,
      displayUnit: .pounds,
      loadSessions: { try repository.completedSessions(accountID: $0) },
      resolveProgramName: { _ in program.name }
    )
    #expect(finished.finishedAt == finishedAt)
    #expect(finishedAt.timeIntervalSince(finished.startedAt) == 150)
    #expect(model.duration(for: finished) == "2m")

    let unfinished = session
    #expect(model.duration(for: unfinished) == "Duration unavailable")
  }
}
