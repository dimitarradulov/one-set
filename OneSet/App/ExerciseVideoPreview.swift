#if DEBUG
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
    let missingKey = ExerciseVideoKey(
      exerciseKey: Self.exerciseKey, contentHash: String(repeating: "0", count: 64)
    )?.path
    if arguments.contains("--ui-exercise-video"), let fixture,
       let hash = try? ExerciseVideoKey.contentHash(ofFileAt: fixture),
       let key = ExerciseVideoKey(exerciseKey: Self.exerciseKey, contentHash: hash)?.path {
      // Start each launch from an empty cache, then seed it from the bundle instead of the network.
      try? FileManager.default.removeItem(at: directory)
      let store = AppDependencies.offlineExerciseVideoStore(directory: directory) { request, _ in
        try Self.serve(fixture, for: request)
      }
      Task { _ = await store.localVideo(for: key) }
      videoKey = key
      self.store = store
    } else if arguments.contains("--ui-exercise-video-loading") {
      videoKey = missingKey
      store = AppDependencies.offlineExerciseVideoStore(directory: directory) { _, _ in
        try await Task.sleep(for: .seconds(3_600))
        throw URLError(.timedOut)
      }
    } else {
      videoKey = arguments.contains("--ui-exercise-video-unavailable") ? missingKey : nil
      store = AppDependencies.offlineExerciseVideoStore(directory: directory)
    }
  }

  /// Gives the previewed exercise this route's video key.
  func applying(to program: TrainingProgram) -> TrainingProgram {
    guard let videoKey, program.id == Self.programID else { return program }
    return program.replacingVideoKey(videoKey, forExercise: Self.exerciseID)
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
}
#endif
