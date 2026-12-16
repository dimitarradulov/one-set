struct WorkoutTemplate: Codable, Hashable, Identifiable, Sendable {
  enum WeekParity: String, Codable, Sendable {
    case odd
    case even

    func includes(_ week: Int) -> Bool {
      week.isMultiple(of: 2) == (self == .even)
    }
  }

  let id: String
  let name: String
  let banner: String?
  let weekParity: WeekParity?
  let exercises: [WorkoutExercise]
  let supersets: [SupersetPair]?

  init(
    id: String? = nil, name: String, banner: String? = nil, weekParity: WeekParity? = nil,
    exercises: [WorkoutExercise], supersets: [SupersetPair]? = nil
  ) {
    self.id = id ?? name
    self.name = name
    self.banner = banner
    self.weekParity = weekParity
    self.exercises = exercises
    self.supersets = supersets
  }

  /// The same workout with `videoKey` given to the exercise in slot `exerciseID`.
  func replacingVideoKey(_ videoKey: String?, forExercise exerciseID: WorkoutExercise.ID) -> WorkoutTemplate {
    guard exercises.contains(where: { $0.id == exerciseID }) else { return self }
    return WorkoutTemplate(
      id: id, name: name, banner: banner, weekParity: weekParity,
      exercises: exercises.map { $0.id == exerciseID ? $0.replacingVideoKey(videoKey) : $0 },
      supersets: supersets
    )
  }

  var movements: [String] {
    exercises.map(\.name)
  }

  var summary: String {
    let firstMovements = movements.prefix(2).joined(separator: " · ")
    let remainingCount = movements.count - min(movements.count, 2)
    guard remainingCount > 0 else { return firstMovements }
    return "\(firstMovements) · +\(remainingCount) more"
  }
}

struct WorkoutExercise: Codable, Hashable, Identifiable, Sendable {
  let id: String
  let exerciseKey: String
  let name: String
  let repTarget: RepTarget

  let instructions: String
  let stoppingGuidance: String
  let warmupGuidance: String
  let restSeconds: Int?
  let defaultRepTarget: RepTarget?
  let videoKey: String?
  /// The catalog `thumbnail_key`: a square poster of the exercise served from the media host.
  let thumbnailKey: String?

  init(
    id: String? = nil,
    exerciseKey: String? = nil,
    name: String,
    repTarget: RepTarget,
    instructions: String = "",
    stoppingGuidance: String = "",
    warmupGuidance: String = "",
    restSeconds: Int? = nil,
    defaultRepTarget: RepTarget? = nil,
    videoKey: String? = nil,
    thumbnailKey: String? = nil
  ) {
    self.id = id ?? name
    self.exerciseKey = exerciseKey ?? name
    self.name = name
    self.repTarget = repTarget
    self.instructions = instructions
    self.stoppingGuidance = stoppingGuidance
    self.warmupGuidance = warmupGuidance
    self.restSeconds = restSeconds
    self.defaultRepTarget = defaultRepTarget
    self.videoKey = videoKey
    self.thumbnailKey = thumbnailKey
  }

  /// The same exercise with a different exercise video.
  func replacingVideoKey(_ videoKey: String?) -> Self {
    Self(
      id: id, exerciseKey: exerciseKey, name: name, repTarget: repTarget,
      instructions: instructions, stoppingGuidance: stoppingGuidance, warmupGuidance: warmupGuidance,
      restSeconds: restSeconds, defaultRepTarget: defaultRepTarget, videoKey: videoKey,
      thumbnailKey: thumbnailKey
    )
  }

  func replacementOption(authoredScope: RepTarget.Scope?) -> Self {
    let defaults = defaultRepTarget ?? repTarget
    let scope = authoredScope ?? defaults.scope
    let target = RepTarget(minimum: defaults.minimum, maximum: defaults.maximum, scope: scope)
    return Self(
      id: id, exerciseKey: exerciseKey, name: name, repTarget: target,
      instructions: instructions, stoppingGuidance: stoppingGuidance, warmupGuidance: warmupGuidance,
      restSeconds: restSeconds, defaultRepTarget: target, videoKey: videoKey,
      thumbnailKey: thumbnailKey
    )
  }
}

struct RepTarget: Codable, Hashable, Sendable {
  enum Scope: String, Codable, Hashable, Sendable {
    case reps
    case eachLeg
    case eachSide
  }

  let minimum: Int
  let maximum: Int
  let scope: Scope

  init(minimum: Int, maximum: Int, scope: Scope = .reps) {
    precondition(minimum > 0 && maximum >= minimum, "Rep target must be a positive range")
    self.minimum = minimum
    self.maximum = maximum
    self.scope = scope
  }

  var label: String {
    let range = minimum == maximum ? "\(minimum) " + (minimum == 1 ? "rep" : "reps") : "\(minimum)–\(maximum) reps"
    switch scope {
    case .reps:
      return range
    case .eachLeg:
      return "\(range) each leg"
    case .eachSide:
      return "\(range) each side"
    }
  }
}
