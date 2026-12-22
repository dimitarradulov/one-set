import Foundation

// MARK: - Exercise videos

extension OnboardingModel {
  /// The exercise video shown on an exercise detail screen, loaded from the app's video store.
  func exerciseVideo(for videoKey: String?) -> ExerciseVideoModel {
    ExerciseVideoModel(videoKey: videoKey, store: exerciseVideos)
  }

  /// Exercises whose videos may be kept in the device cache: the current catalog library plus
  /// the active workout session (so a mid-session superseded video is preserved and named).
  func cachedVideoReferences() -> [DownloadedVideoReference] {
    let library = catalog.exerciseLibrary
    var references = library.values.map {
      DownloadedVideoReference(name: $0.name, thumbnailKey: $0.thumbnailKey, videoKey: $0.videoKey)
    }
    if let activeWorkoutSession {
      references.append(contentsOf: activeWorkoutSession.exercises.map {
        DownloadedVideoReference(
          name: $0.name,
          thumbnailKey: library[$0.exerciseKey]?.thumbnailKey,
          videoKey: $0.videoKey
        )
      })
    }
    return references
  }

  // MARK: Prefetch

  /// Prefetches the exercise videos of each workout preview or recording screen that `path` opens.
  /// A screen already open in `previous` stays open, so returning to it from exercise detail fetches nothing.
  /// Neither the screen nor logging waits on the prefetch, and its failures stay silent.
  func prefetchExerciseVideos(openedBy path: [OnboardingRoute], previously previous: [OnboardingRoute]) {
    guard let exerciseVideos else { return }
    for route in path where !previous.contains(route) {
      if let videoKeys = exerciseVideoKeys(on: route) { exerciseVideos.prefetch(videoKeys) }
    }
  }

  /// Prefetches the video of an exercise that replaced another mid-session, so it plays offline later
  /// even though the recording screen showing it is already open.
  func prefetchExerciseVideo(of replacement: WorkoutExercise) {
    exerciseVideos?.prefetch([replacement.videoKey])
  }

  /// The video keys of the exercises a workout screen shows, in order. A recording screen shows its
  /// session's exercises, which already include session and remembered replacements.
  private func exerciseVideoKeys(on route: OnboardingRoute) -> [String?]? {
    switch route {
    case .workoutPreview(let programID, let workoutID, _), .switchingWorkoutPreview(let programID, let workoutID):
      catalog.program(id: programID)?.workouts.first { $0.id == workoutID }?.exercises.map(\.videoKey)
    case .workoutRecording(let sessionID):
      activeWorkoutSession.flatMap { $0.id == sessionID ? $0.exercises.map(\.videoKey) : nil }
    default:
      nil
    }
  }
}
