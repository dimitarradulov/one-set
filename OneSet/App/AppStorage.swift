import Foundation

/// Keeps every persistent adapter in a UI journey under the same test identity.
struct AppStorage {
  let directory: URL
  /// Downloaded exercise videos. Caches, so iOS can reclaim the space under storage pressure.
  let exerciseVideoDirectory: URL
  /// Downloaded exercise thumbnails, also in Caches.
  let exerciseThumbnailDirectory: URL
  let authenticationDefaults: UserDefaults

  init(environment: [String: String] = ProcessInfo.processInfo.environment) {
    #if DEBUG
    if let value = environment["ONESET_UI_TEST_ID"], let id = UUID(uuidString: value) {
      directory = URL.applicationSupportDirectory.appending(path: "UITests/\(id.uuidString)")
      exerciseVideoDirectory = URL.cachesDirectory.appending(path: "UITests/\(id.uuidString)/ExerciseVideos")
      exerciseThumbnailDirectory = URL.cachesDirectory.appending(path: "UITests/\(id.uuidString)/ExerciseThumbnails")
      guard let defaults = UserDefaults(suiteName: "oneset.ui-tests.\(id.uuidString)") else {
        preconditionFailure("Could not open UI test preferences")
      }
      authenticationDefaults = defaults
      return
    }
    #endif
    directory = .applicationSupportDirectory
    exerciseVideoDirectory = URL.cachesDirectory.appending(path: "ExerciseVideos")
    exerciseThumbnailDirectory = URL.cachesDirectory.appending(path: "ExerciseThumbnails")
    authenticationDefaults = .standard
  }
}
