import SwiftUI

/// An exercise's square poster, or a neutral placeholder while it loads or when it has none.
/// Decorative: the exercise name next to it carries the meaning.
struct ExerciseThumbnailImage: View {
  let thumbnailKey: String?
  let store: (any ExerciseThumbnailStore)?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var loaded: (key: String, image: UIImage)?

  /// Only an image loaded for the current key is shown, so a changed key never keeps the old poster.
  private var image: UIImage? {
    guard let loaded, loaded.key == thumbnailKey else { return nil }
    return loaded.image
  }

  var body: some View {
    ZStack {
      OneSetColors.surfaceRaised
      if let image {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .transition(.opacity)
      } else {
        Image(systemName: "figure.strengthtraining.traditional")
          .font(.title2)
          .foregroundStyle(OneSetColors.textTertiary)
      }
    }
    .clipped()
    .accessibilityHidden(true)
    .task(id: thumbnailKey) {
      guard let thumbnailKey, let store else {
        loaded = nil
        return
      }
      // Cached images appear at once. A download waits until the row has stayed on screen briefly,
      // so rows that only flash past during a fast scroll or while typing a search never fetch.
      // Leaving the screen cancels this task and, with it, the download.
      if let cached = await store.cachedThumbnail(for: thumbnailKey) {
        guard !Task.isCancelled else { return }
        loaded = (thumbnailKey, cached)
        return
      }
      do { try await Task.sleep(for: Self.downloadDelay) } catch { return }
      let downloaded = await store.thumbnail(for: thumbnailKey)
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
        loaded = downloaded.map { (thumbnailKey, $0) }
      }
    }
  }

  /// How long a row must stay on screen before its thumbnail is downloaded.
  static let downloadDelay = Duration.milliseconds(150)
}
