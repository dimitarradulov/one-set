#if DEBUG
import CryptoKit
import Foundation

/// Exercise video states for the `AppLaunchConfiguration.exerciseVideoRoutes`, served without network access.
///
/// - `--ui-exercise-video` seeds the bundled preview video into the cache, so the hack squat plays offline.
/// - `--ui-exercise-video-unavailable` gives the hack squat a video key that can't be fetched.
/// - `--ui-exercise-video-loading` gives it a video key whose download never finishes.
struct ExerciseVideoPreview {
  static let programID = "machine-full-body"
  static let workoutID = "machine-full-body-workout-a"
  static let exerciseID = "machine-full-body-workout-a-hack-squat-machine"
  private static let exerciseKey = "hack-squat-machine"

  /// The video key given to the previewed exercise, or nil when no video route is requested.
  let videoKey: String?
  let store: any ExerciseVideoStore

  init(arguments: [String], directory: URL) {
    let fixture = Bundle.main.url(forResource: "exercise-video-preview", withExtension: "mp4")
    let missingKey = "exercise-videos/\(Self.exerciseKey)/\(String(repeating: "0", count: 64)).mp4"
    if arguments.contains("--ui-exercise-video"), let fixture, let hash = Self.sha256Hex(of: fixture) {
      // Start each launch from an empty cache, then seed it from the bundle instead of the network.
      try? FileManager.default.removeItem(at: directory)
      let key = "exercise-videos/\(Self.exerciseKey)/\(hash).mp4"
      let store = CachedExerciseVideoStore(
        baseURL: URL(string: "https://media.invalid"), directory: directory,
        download: { request in try Self.serve(fixture, for: request) }
      )
      Task { _ = await store.localVideo(for: key) }
      videoKey = key
      self.store = store
    } else if arguments.contains("--ui-exercise-video-loading") {
      videoKey = missingKey
      store = CachedExerciseVideoStore(
        baseURL: URL(string: "https://media.invalid"), directory: directory,
        download: { _ in
          try await Task.sleep(for: .seconds(3_600))
          throw URLError(.timedOut)
        }
      )
    } else {
      videoKey = arguments.contains("--ui-exercise-video-unavailable") ? missingKey : nil
      store = CachedExerciseVideoStore(
        baseURL: URL(string: "https://media.invalid"), directory: directory,
        download: { _ in throw URLError(.notConnectedToInternet) }
      )
    }
  }

  /// Gives the previewed exercise this route's video key.
  func applying(to program: TrainingProgram) -> TrainingProgram {
    guard let videoKey, program.id == Self.programID else { return program }
    return program.replacingWorkouts(program.workouts.map { workout in
      guard workout.id == Self.workoutID else { return workout }
      let exercises = workout.exercises.map { exercise in
        guard exercise.id == Self.exerciseID else { return exercise }
        return WorkoutExercise(
          id: exercise.id, exerciseKey: exercise.exerciseKey, name: exercise.name, repTarget: exercise.repTarget,
          instructions: exercise.instructions, stoppingGuidance: exercise.stoppingGuidance,
          warmupGuidance: exercise.warmupGuidance, restSeconds: exercise.restSeconds,
          defaultRepTarget: exercise.defaultRepTarget, videoKey: videoKey
        )
      }
      return WorkoutTemplate(
        id: workout.id, name: workout.name, banner: workout.banner, weekParity: workout.weekParity,
        exercises: exercises, supersets: workout.supersets
      )
    })
  }

  private static func serve(_ fixture: URL, for request: URLRequest) throws -> (URL, URLResponse) {
    let copy = FileManager.default.temporaryDirectory.appending(path: "exercise-video-preview-\(UUID().uuidString)")
    try FileManager.default.copyItem(at: fixture, to: copy)
    guard let url = request.url,
          let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
      throw URLError(.badURL)
    }
    return (copy, response)
  }

  private static func sha256Hex(of file: URL) -> String? {
    guard let data = try? Data(contentsOf: file) else { return nil }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
#endif
