import SwiftUI

struct CompletedSessionSummaryScreen: View {
  let summary: CompletedSessionSummary
  let onDone: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealed = false
  @State private var displayedVolume = 0.0
  @State private var displayedPRCount = 0
  @State private var didRevealPR = false
  @State private var shareAsset: (shareImage: CompletedSessionShareImage, preview: Image)?

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        VStack(spacing: 14) {
          ZStack {
            Circle()
              .fill(OneSetColors.accentSubtle)
            Circle()
              .strokeBorder(OneSetColors.accent.opacity(0.38), lineWidth: 1)
            Image(systemName: "checkmark")
              .font(.system(size: 22, weight: .bold))
              .foregroundStyle(OneSetColors.accent)
          }
          .frame(width: 52, height: 52)
          .accessibilityHidden(true)
          .scaleEffect(revealed || reduceMotion ? 1 : 0.88)
          .opacity(revealed || reduceMotion ? 1 : 0)

          VStack(spacing: 6) {
            Text(summary.programName.uppercased())
              .font(OneSetTypography.label)
              .tracking(0.8)
              .foregroundStyle(OneSetColors.textSecondary)
              .multilineTextAlignment(.center)
            Text(summary.workoutName.uppercased())
              .font(OneSetTypography.display)
              .foregroundStyle(OneSetColors.textPrimary)
              .multilineTextAlignment(.center)
              .accessibilityIdentifier("completedSummary.workoutName")
          }
          .offset(y: revealed || reduceMotion ? 0 : 10)
          .opacity(revealed || reduceMotion ? 1 : 0)
        }
        .padding(.top, 24)

        Spacer(minLength: 40)

        VStack(spacing: 20) {
          VStack(spacing: 6) {
            Text("TOTAL VOLUME")
              .font(OneSetTypography.caption)
              .fontWeight(.semibold)
              .tracking(1.6)
              .foregroundStyle(OneSetColors.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(animatedVolumeText)
                .font(OneSetTypography.metricHero)
                .foregroundStyle(OneSetColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(reduceMotion ? .identity : .numericText())
              Text(summary.weightUnit.rawValue)
                .font(OneSetTypography.metric)
                .foregroundStyle(OneSetColors.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(summary.formattedTotalVolume) \(summary.weightUnit.rawValue) total volume")
            .accessibilityIdentifier("completedSummary.totalVolume")
          }
          .offset(y: revealed || reduceMotion ? 0 : 10)
          .opacity(revealed || reduceMotion ? 1 : 0)

          if summary.personalRecordCount > 0 {
            Rectangle()
              .fill(OneSetColors.border)
              .frame(width: 64, height: 1)
              .opacity(revealed || reduceMotion ? 1 : 0)

            HStack(spacing: 8) {
              Image(systemName: "trophy.fill")
                .font(.system(size: 14, weight: .semibold))
              Text(animatedPRText)
                .font(OneSetTypography.label)
                .fontWeight(.semibold)
                .tracking(0.8)
                .monospacedDigit()
            }
            .foregroundStyle(OneSetColors.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(OneSetColors.accentSubtle, in: Capsule())
            .scaleEffect(revealed || reduceMotion ? 1 : 0.9)
            .opacity(revealed || reduceMotion ? 1 : 0)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(summary.prAccessibilityLabel)
            .accessibilityIdentifier("completedSummary.prCount")
          }

          HStack(spacing: 10) {
            Text(summary.formattedDuration)
              .monospacedDigit()
            Text("·")
              .foregroundStyle(OneSetColors.textTertiary)
              .accessibilityHidden(true)
            Text("\(summary.formattedCompletedExercises) exercises")
              .monospacedDigit()
          }
          .font(OneSetTypography.label)
          .foregroundStyle(OneSetColors.textSecondary)
          .offset(y: revealed || reduceMotion ? 0 : 8)
          .opacity(revealed || reduceMotion ? 1 : 0)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("completedSummary.meta")
        }

        Spacer(minLength: 40)

        VStack(spacing: 8) {
          if let shareAsset {
            ShareLink(
              item: shareAsset.shareImage,
              preview: SharePreview(summary.shareTitle, image: shareAsset.preview)
            ) {
              shareButtonLabel
            }
            .accessibilityIdentifier("completedSummary.share")
          } else {
            shareButtonLabel
              .opacity(0.6)
              .accessibilityIdentifier("completedSummary.share")
          }

          Button("Done", action: onDone)
            .font(OneSetTypography.button)
            .foregroundStyle(OneSetColors.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityIdentifier("completedSummary.done")
        }
        .offset(y: revealed || reduceMotion ? 0 : 10)
        .opacity(revealed || reduceMotion ? 1 : 0)
      }
      .padding(.horizontal, 24)
      .padding(.vertical, 20)
      .frame(maxWidth: 520)
      .frame(maxWidth: .infinity)
      .containerRelativeFrame(.vertical, alignment: .center) { length, _ in
        length
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .background(OneSetColors.background.ignoresSafeArea())
    .preferredColorScheme(.dark)
    .accessibilityIdentifier("completedSummary.screen")
    .sensoryFeedback(.success, trigger: didRevealPR) { _, triggered in
      triggered && summary.personalRecordCount > 0 && !reduceMotion
    }
    .task(id: summary.id) {
      shareAsset = CompletedSessionShareImage.render(summary: summary)
      await startEntrance()
    }
  }

  private var shareButtonLabel: some View {
    Label("Share workout", systemImage: "square.and.arrow.up")
      .font(OneSetTypography.button)
      .foregroundStyle(Color.black)
      .frame(maxWidth: .infinity, minHeight: 52)
      .background(OneSetColors.accent, in: RoundedRectangle(cornerRadius: 12))
  }

  private var animatedVolumeText: String {
    if reduceMotion || displayedVolume == summary.totalVolume {
      return summary.formattedTotalVolume
    }
    return displayedVolume.rounded().formatted(.number.precision(.fractionLength(0)))
  }

  private var animatedPRText: String {
    let count = reduceMotion ? summary.personalRecordCount : max(1, displayedPRCount)
    return count == 1 ? "1 NEW PR" : "\(count) NEW PRs"
  }

  private func startEntrance() async {
    if reduceMotion {
      revealed = true
      displayedVolume = summary.totalVolume
      displayedPRCount = summary.personalRecordCount
      return
    }

    withAnimation(.easeOut(duration: 0.3)) {
      revealed = true
    }

    let steps = 20
    let totalDurationNanoseconds: UInt64 = 500_000_000
    let stepDelay = totalDurationNanoseconds / UInt64(steps)
    for step in 1...steps {
      if Task.isCancelled { return }
      let progress = Double(step) / Double(steps)
      let eased = 1 - pow(1 - progress, 3)
      displayedVolume = summary.totalVolume * eased
      if summary.personalRecordCount > 0 {
        displayedPRCount = max(1, Int((Double(summary.personalRecordCount) * eased).rounded()))
      }
      try? await Task.sleep(nanoseconds: stepDelay)
    }

    displayedVolume = summary.totalVolume
    displayedPRCount = summary.personalRecordCount
    if summary.personalRecordCount > 0 {
      didRevealPR = true
    }
  }
}
