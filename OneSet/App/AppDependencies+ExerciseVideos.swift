import Foundation

extension AppDependencies {
  /// The exercise video store for a live or development launch. UI tests and `--ui-*` simulator
  /// routes get an offline store in Debug builds, so they never download from the media domain.
  static func exerciseVideoStore(
    storage: AppStorage, arguments: [String], environment: [String: String]
  ) -> any ExerciseVideoStore {
    #if DEBUG
    if usesOfflineExerciseVideos(arguments: arguments, environment: environment) {
      return offlineExerciseVideoStore(directory: storage.exerciseVideoDirectory)
    }
    #endif
    return CachedExerciseVideoStore.live(directory: storage.exerciseVideoDirectory)
  }

  #if DEBUG
  /// True for a UI test identity or any `--ui-*` launch route.
  nonisolated static func usesOfflineExerciseVideos(arguments: [String], environment: [String: String]) -> Bool {
    environment["ONESET_UI_TEST_ID"] != nil || arguments.contains { $0.hasPrefix("--ui-") }
  }

  /// A store that never reaches the media domain. It serves videos already verified in `directory`
  /// and fetches every other key with `download`, which by default fails as if offline.
  nonisolated static func offlineExerciseVideoStore(
    directory: URL,
    download: @escaping CachedExerciseVideoStore.Download = { _, _ in throw URLError(.notConnectedToInternet) }
  ) -> CachedExerciseVideoStore {
    CachedExerciseVideoStore(baseURL: URL(string: "https://media.invalid"), directory: directory, download: download)
  }
  #endif
}
