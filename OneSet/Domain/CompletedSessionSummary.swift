import Foundation

struct CompletedSessionSummary: Hashable, Identifiable, Sendable {
  let id: UUID
  let workoutName: String
  let programName: String
  let completedAt: Date
  let durationSeconds: Int
  let completedExerciseCount: Int
  let totalExerciseCount: Int
  let totalVolume: Double
  let weightUnit: WeightUnit
  let personalRecordCount: Int

  var formattedTotalVolume: String {
    totalVolume.formatted(.number.precision(.fractionLength(0...1)))
  }

  var formattedDuration: String {
    let clamped = max(0, durationSeconds)
    if clamped >= 3_600 {
      return String(format: "%d:%02d:%02d", clamped / 3_600, (clamped % 3_600) / 60, clamped % 60)
    }
    return String(format: "%d:%02d", clamped / 60, clamped % 60)
  }

  var formattedCompletedExercises: String {
    "\(completedExerciseCount)/\(totalExerciseCount)"
  }

  var prPillText: String {
    personalRecordCount == 1 ? "1 NEW PR" : "\(personalRecordCount) NEW PRs"
  }

  var sharePRBadgeText: String {
    personalRecordCount == 1 ? "1 PR HIT" : "\(personalRecordCount) PRs HIT"
  }

  var prAccessibilityLabel: String {
    personalRecordCount == 1 ? "1 new personal record" : "\(personalRecordCount) new personal records"
  }

  var shareTitle: String {
    "\(workoutName) · OneSet"
  }

  var shareDateText: String {
    completedAt.formatted(.dateTime.month(.abbreviated).day().year()).uppercased()
  }

  static func make(
    session: WorkoutSession,
    programName: String,
    priorSessions: [WorkoutSession]
  ) -> CompletedSessionSummary {
    let targetUnit = session.weightUnit
    let completedAt = session.finishedAt ?? session.startedAt
    let durationSeconds = max(0, Int(completedAt.timeIntervalSince(session.startedAt)))

    var validCompletedCount = 0
    var totalVolume = 0.0
    var currentSetsByExerciseKey: [String: [(weight: Double, reps: Int)]] = [:]

    for exercise in session.exercises {
      guard let entry = session.setEntries[exercise.slotID],
            let set = parsedCompletedSet(entry, fallbackUnit: session.weightUnit, targetUnit: targetUnit) else {
        continue
      }
      validCompletedCount += 1
      totalVolume += set.weight * Double(set.reps)
      currentSetsByExerciseKey[exercise.exerciseKey, default: []].append(set)
    }

    let eligiblePriorSessions = priorSessions.filter { candidate in
      guard candidate.accountID == session.accountID,
            candidate.id != session.id,
            let candidateFinished = candidate.finishedAt else { return false }
      let targetFinished = session.finishedAt ?? .distantFuture
      if candidateFinished != targetFinished {
        return candidateFinished < targetFinished
      }
      return candidate.startedAt < session.startedAt
    }

    var priorSetsByExerciseKey: [String: [(weight: Double, reps: Int)]] = [:]
    for priorSession in eligiblePriorSessions {
      for exercise in priorSession.exercises {
        guard let entry = priorSession.setEntries[exercise.slotID],
              let set = parsedCompletedSet(entry, fallbackUnit: priorSession.weightUnit, targetUnit: targetUnit) else {
          continue
        }
        priorSetsByExerciseKey[exercise.exerciseKey, default: []].append(set)
      }
    }

    let epsilon = 0.01
    var personalRecordCount = 0
    for (exerciseKey, currentSets) in currentSetsByExerciseKey {
      guard let priorSets = priorSetsByExerciseKey[exerciseKey],
            let maxPriorWeight = priorSets.map(\.weight).max() else {
        // First-time exercise with no prior history does not count as a PR.
        continue
      }
      let hitPR = currentSets.contains { currentSet in
        if currentSet.weight > maxPriorWeight + epsilon {
          return true
        }
        let matchingWeightPriorReps = priorSets
          .filter { abs($0.weight - currentSet.weight) <= epsilon }
          .map(\.reps)
        guard let bestPriorRepsAtWeight = matchingWeightPriorReps.max() else {
          return false
        }
        return currentSet.reps > bestPriorRepsAtWeight
      }
      if hitPR {
        personalRecordCount += 1
      }
    }

    return CompletedSessionSummary(
      id: session.id,
      workoutName: session.workoutName,
      programName: programName,
      completedAt: completedAt,
      durationSeconds: durationSeconds,
      completedExerciseCount: validCompletedCount,
      totalExerciseCount: session.exercises.count,
      totalVolume: totalVolume,
      weightUnit: targetUnit,
      personalRecordCount: personalRecordCount
    )
  }

  private static func parsedCompletedSet(
    _ entry: WorkoutSession.SetEntry,
    fallbackUnit: WeightUnit,
    targetUnit: WeightUnit
  ) -> (weight: Double, reps: Int)? {
    guard entry.completedAt != nil,
          let rawWeight = WorkoutSession.parseWeight(entry.weightInput),
          rawWeight >= 0,
          let reps = Int(entry.repsInput.trimmingCharacters(in: .whitespacesAndNewlines)),
          reps > 0 else {
      return nil
    }
    let sourceUnit = entry.recordedWeightUnit ?? fallbackUnit
    let convertedWeight: Double
    if sourceUnit == targetUnit {
      convertedWeight = rawWeight
    } else {
      let sourceMass: UnitMass = sourceUnit == .kilograms ? .kilograms : .pounds
      let targetMass: UnitMass = targetUnit == .kilograms ? .kilograms : .pounds
      convertedWeight = Measurement(value: rawWeight, unit: sourceMass).converted(to: targetMass).value
    }
    return (convertedWeight, reps)
  }
}
