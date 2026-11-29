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
}
