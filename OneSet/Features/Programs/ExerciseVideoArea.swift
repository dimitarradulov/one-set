import SwiftUI

/// The exercise video on the exercise detail screen: a muted looping video from a verified local
/// file, a brief loading state in the same frame, or the placeholder when no video is available.
struct ExerciseVideoArea: View {
  let exerciseName: String
  let videoKey: String?

  @State private var model: ExerciseVideoModel
  @State private var playsUnderReduceMotion = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  /// Without a `model` there is no video store, so the placeholder shows.
  init(exerciseName: String, videoKey: String?, model: ExerciseVideoModel?) {
    self.exerciseName = exerciseName
    self.videoKey = videoKey
    _model = State(initialValue: model ?? ExerciseVideoModel(videoKey: videoKey, store: nil))
  }

  var body: some View {
    ZStack {
      Color.clear
        .aspectRatio(16 / 9, contentMode: .fit)
      switch model.availability {
      case .ready(let url):
        video(url)
      case .unavailable:
        ExerciseVideoPlaceholder()
      case nil:
        ExerciseVideoLoadingView()
      }
    }
    .frame(maxWidth: .infinity)
    .background(OneSetColors.surface)
    .clipShape(.rect(cornerRadius: 12))
    .overlay {
      RoundedRectangle(cornerRadius: 12)
        .strokeBorder(OneSetColors.border, lineWidth: 1)
    }
    .task(id: videoKey) {
      await model.load(videoKey)
    }
  }

  private var isPlaying: Bool {
    (!reduceMotion || playsUnderReduceMotion) && scenePhase == .active
  }

  private func video(_ url: URL) -> some View {
    LoopingVideoPlayer(url: url, isPlaying: isPlaying)
      .aspectRatio(16 / 9, contentMode: .fit)
      .accessibilityElement()
      .accessibilityLabel("Exercise video")
      .accessibilityValue("\(exerciseName) demonstration, \(isPlaying ? "playing" : "paused")")
      .accessibilityAddTraits(.isImage)
      .accessibilityIdentifier("exerciseDetail.video")
      .overlay(alignment: .bottomTrailing) {
        if reduceMotion {
          playbackButton
        }
      }
  }

  /// With Reduce Motion the video starts paused; the lifter chooses when it moves.
  private var playbackButton: some View {
    Button {
      playsUnderReduceMotion.toggle()
    } label: {
      Image(systemName: playsUnderReduceMotion ? "pause.fill" : "play.fill")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(OneSetColors.textPrimary)
        .frame(width: 44, height: 44)
        .background(OneSetColors.overlay, in: .circle)
        .overlay {
          Circle().strokeBorder(OneSetColors.border, lineWidth: 1)
        }
    }
    .buttonStyle(.plain)
    .padding(12)
    .accessibilityLabel(playsUnderReduceMotion ? "Pause exercise video" : "Play exercise video")
    .accessibilityIdentifier("exerciseDetail.videoPlayback")
  }
}
