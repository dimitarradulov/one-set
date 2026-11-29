import SwiftUI

/// Shown when an exercise has no exercise video or it can't be fetched. Instructions and logging stay available.
struct ExerciseVideoPlaceholder: View {
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: "video.slash")
        .font(.system(size: 28, weight: .regular))
        .accessibilityHidden(true)
      Text("No exercise video yet")
        .font(OneSetTypography.bodyStrong)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(OneSetColors.textSecondary)
    .padding(20)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("exerciseDetail.videoPlaceholder")
  }
}
