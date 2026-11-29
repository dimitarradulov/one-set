import Foundation
import Observation

/// Whether the exercise detail screen can play its exercise video, loading it from the injected store.
@MainActor
@Observable
final class ExerciseVideoModel {
  /// The video's availability, or nil while it is still loading.
  private(set) var availability: ExerciseVideoAvailability?
  @ObservationIgnored private let store: (any ExerciseVideoStore)?

  init(videoKey: String?, store: (any ExerciseVideoStore)?) {
    self.store = store
    // Without a key or a store there is nothing to load, so the placeholder shows immediately.
    availability = videoKey == nil || store == nil ? .unavailable : nil
  }

  /// Looks up the video for `videoKey`, downloading it when it is missing. Never fails: a video that
  /// can't be fetched or verified becomes `.unavailable`.
  func load(_ videoKey: String?) async {
    guard let videoKey, let store else { return }
    availability = await store.localVideo(for: videoKey)
  }
}
