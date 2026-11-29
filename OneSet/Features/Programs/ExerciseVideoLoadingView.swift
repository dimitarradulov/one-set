import SwiftUI

/// Shown in the video frame while a missing exercise video downloads. The indicator waits a
/// moment before appearing so a cached video never flashes a spinner.
struct ExerciseVideoLoadingView: View {
  @State private var showsIndicator = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 12) {
      ProgressView()
        .tint(OneSetColors.textSecondary)
      Text("Loading exercise video")
        .font(OneSetTypography.caption)
        .foregroundStyle(OneSetColors.textSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(20)
    .opacity(showsIndicator ? 1 : 0)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Loading exercise video")
    .accessibilityIdentifier("exerciseDetail.videoLoading")
    .task {
      try? await Task.sleep(for: .milliseconds(300))
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showsIndicator = true }
    }
  }
}
