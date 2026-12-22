import Foundation

/// Whether an exercise video can be played from a verified file on this device.
enum ExerciseVideoAvailability: Equatable, Sendable {
  case ready(URL)
  case unavailable
}

/// Metadata for one verified exercise video file stored on this device.
struct CachedExerciseVideo: Equatable, Sendable {
  let contentHash: String
  let byteCount: Int
  let lastUsed: Date
}

/// Snapshot of the exercise video cache on disk.
struct ExerciseVideoStorageSnapshot: Equatable, Sendable {
  let byteLimit: Int
  let videos: [CachedExerciseVideo]
}

/// Supplies exercise videos as verified local files. Playback never streams from a URL.
protocol ExerciseVideoStore: Sendable {
  /// Returns the verified local file for `videoKey`, downloading it first when it is missing.
  /// Never throws: any failure is reported as `.unavailable`.
  func localVideo(for videoKey: String) async -> ExerciseVideoAvailability

  /// Starts downloading the missing videos for `videoKeys` in the background at low priority, skipping nil keys.
  /// Returns at once and never throws. A later `localVideo(for:)` shares any download still in flight.
  /// The returned task finishes when every key has been tried; callers never need to wait for it.
  @discardableResult
  func prefetch(_ videoKeys: [String?]) -> Task<Void, Never>

  /// Lists verified video files currently on disk, removing any superseded file whose hash is not
  /// in `keptHashes` (and not currently downloading).
  func cachedVideos(pruningHashesNotIn keptHashes: Set<String>) async -> ExerciseVideoStorageSnapshot

  /// Cancels any in-flight download for `contentHash` and deletes its cached file if present.
  func removeCachedVideo(contentHash: String) async throws

  /// Cancels all in-flight downloads and removes all cached and partial video files.
  func removeAllCachedVideos() async throws
}

extension ExerciseVideoStore {
  func cachedVideos(pruningHashesNotIn keptHashes: Set<String>) async -> ExerciseVideoStorageSnapshot {
    ExerciseVideoStorageSnapshot(byteLimit: CachedExerciseVideoStore.defaultByteLimit, videos: [])
  }

  func removeCachedVideo(contentHash: String) async throws {}

  func removeAllCachedVideos() async throws {}
}
