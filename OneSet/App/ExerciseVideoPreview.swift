#if DEBUG
import Foundation

/// Exercise video states for the `AppLaunchConfiguration.exerciseVideoRoutes`, served without network access.
///
/// - `--ui-exercise-video` seeds the bundled preview video into the cache, so the hack squat plays offline.
/// - `--ui-exercise-video-unavailable` gives the hack squat a video key that can't be fetched.
/// - `--ui-exercise-video-loading` gives it a video key whose download never finishes.
/// - `--ui-main-settings-downloaded-videos` seeds several cached videos into the store for Settings inspection.
/// - `--ui-main-settings-downloaded-videos-empty` clears the cache directory so Settings shows the empty state.
@MainActor
struct ExerciseVideoPreview {
  static let programID = "machine-full-body"
  static let workoutID = "machine-full-body-workout-a"
  static let exerciseID = "machine-full-body-workout-a-hack-squat-machine"
  private static let exerciseKey = "hack-squat-machine"

  /// The video keys given to previewed exercises by slot ID or exercise key.
  let videoKeysByExerciseID: [WorkoutExercise.ID: String]
  let videoKeysByExerciseKey: [String: String]
  let store: any ExerciseVideoStore

  init(arguments: [String], directory: URL) {
    let fixture = Bundle.main.url(forResource: "exercise-video-preview", withExtension: "mp4")
    let missingKey = ExerciseVideoKey(
      exerciseKey: Self.exerciseKey, contentHash: String(repeating: "0", count: 64)
    )?.path
    if arguments.contains("--ui-main-settings-downloaded-videos") {
      try? FileManager.default.removeItem(at: directory)
      let seeded = Self.seedDownloadedVideos(in: directory)
      videoKeysByExerciseID = [:]
      videoKeysByExerciseKey = seeded
      store = AppDependencies.offlineExerciseVideoStore(directory: directory)
    } else if arguments.contains("--ui-main-settings-downloaded-videos-empty") {
      try? FileManager.default.removeItem(at: directory)
      videoKeysByExerciseID = [:]
      videoKeysByExerciseKey = [:]
      store = AppDependencies.offlineExerciseVideoStore(directory: directory)
    } else if arguments.contains("--ui-exercise-video"), let fixture,
       let hash = try? ExerciseVideoKey.contentHash(ofFileAt: fixture),
       let key = ExerciseVideoKey(exerciseKey: Self.exerciseKey, contentHash: hash)?.path {
      // Start each launch from an empty cache, then seed it from the bundle instead of the network.
      try? FileManager.default.removeItem(at: directory)
      let store = AppDependencies.offlineExerciseVideoStore(directory: directory) { request, _ in
        try Self.serve(fixture, for: request)
      }
      Task { _ = await store.localVideo(for: key) }
      videoKeysByExerciseID = [Self.exerciseID: key]
      videoKeysByExerciseKey = [:]
      self.store = store
    } else if arguments.contains("--ui-exercise-video-loading") {
      videoKeysByExerciseID = missingKey.map { [Self.exerciseID: $0] } ?? [:]
      videoKeysByExerciseKey = [:]
      store = AppDependencies.offlineExerciseVideoStore(directory: directory) { _, _ in
        try await Task.sleep(for: .seconds(3_600))
        throw URLError(.timedOut)
      }
    } else {
      videoKeysByExerciseID = arguments.contains("--ui-exercise-video-unavailable")
        ? (missingKey.map { [Self.exerciseID: $0] } ?? [:]) : [:]
      videoKeysByExerciseKey = [:]
      store = AppDependencies.offlineExerciseVideoStore(directory: directory)
    }
  }

  /// Gives the previewed exercises this route's video keys.
  func applying(to program: TrainingProgram) -> TrainingProgram {
    var updated = program
    if program.id == Self.programID {
      for (exerciseID, key) in videoKeysByExerciseID {
        updated = updated.replacingVideoKey(key, forExercise: exerciseID)
      }
    }
    if !videoKeysByExerciseKey.isEmpty {
      for workout in updated.workouts {
        for exercise in workout.exercises {
          if let key = videoKeysByExerciseKey[exercise.exerciseKey] {
            updated = updated.replacingVideoKey(key, forExercise: exercise.id)
          }
        }
      }
    }
    return updated
  }

  private static func seedDownloadedVideos(in directory: URL) -> [String: String] {
    guard let program = ProgramCatalog.bundled.program(id: programID),
          let workout = program.workouts.first(where: { $0.id == workoutID }) else { return [:] }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let sizesMB = [42, 24, 16, 8]
    var keys: [String: String] = [:]
    for (index, exercise) in workout.exercises.prefix(sizesMB.count).enumerated() {
      let byteCount = sizesMB[index] * 1024 * 1024
      let data = Data(repeating: UInt8(index + 1), count: byteCount)
      let tempURL = directory.appending(path: "seed-\(index).mp4")
      do {
        try data.write(to: tempURL, options: .atomic)
        let hash = try ExerciseVideoKey.contentHash(ofFileAt: tempURL)
        guard let videoKey = ExerciseVideoKey(exerciseKey: exercise.exerciseKey, contentHash: hash)?.path else {
          try? FileManager.default.removeItem(at: tempURL)
          continue
        }
        let finalURL = directory.appending(path: "\(hash).mp4")
        try FileManager.default.moveItem(at: tempURL, to: finalURL)
        keys[exercise.exerciseKey] = videoKey
      } catch {
        try? FileManager.default.removeItem(at: tempURL)
      }
    }
    return keys
  }

  nonisolated private static func serve(_ fixture: URL, for request: URLRequest) throws -> (URL, URLResponse) {
    let copy = FileManager.default.temporaryDirectory.appending(path: "exercise-video-preview-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: fixture, to: copy)
    guard let url = request.url,
          let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
      throw URLError(.badURL)
    }
    return (copy, response)
  }
}
#endif
