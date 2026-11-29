import Foundation

/// Whether an exercise video can be played from a verified file on this device.
enum ExerciseVideoAvailability: Equatable, Sendable {
  case ready(URL)
  case unavailable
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
}
