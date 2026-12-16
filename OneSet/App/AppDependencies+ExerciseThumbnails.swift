import Foundation
import UIKit

extension AppDependencies {
  /// The exercise thumbnail store for a live or development launch. UI tests and `--ui-*` simulator
  /// routes get the bundled preview image in Debug builds, so they never reach the media domain.
  static func exerciseThumbnailStore(
    storage: AppStorage, arguments: [String], environment: [String: String]
  ) -> any ExerciseThumbnailStore {
    #if DEBUG
    if usesOfflineExerciseVideos(arguments: arguments, environment: environment) {
      return PreviewExerciseThumbnailStore()
    }
    #endif
    return CachedExerciseThumbnailStore(
      baseURL: CachedExerciseVideoStore.mediaBaseURL(), directory: storage.exerciseThumbnailDirectory
    )
  }
}

#if DEBUG
/// Answers every well-formed thumbnail key with one bundled poster, so routes and UI tests show the
/// thumbnail layout offline. Release builds exclude the image.
struct PreviewExerciseThumbnailStore: ExerciseThumbnailStore {
  func cachedThumbnail(for thumbnailKey: String) async -> UIImage? {
    await thumbnail(for: thumbnailKey)
  }

  func thumbnail(for thumbnailKey: String) async -> UIImage? {
    guard ExerciseThumbnailKey(thumbnailKey) != nil,
          let url = Bundle.main.url(forResource: "exercise-thumbnail-preview", withExtension: "jpg") else { return nil }
    return UIImage(contentsOfFile: url.path)
  }
}
#endif
