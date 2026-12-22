import SwiftUI

struct RestCountdownView: View {
  let deadline: Date
  let onAdjust: (Int) -> Bool
  let onSkip: () -> Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var controlsTransition: AnyTransition {
    reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .trailing))
  }

  private var stateAnimation: Animation {
    reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.2)
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let remaining = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
      let isActive = remaining > 0
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          countdown(remaining: remaining, isActive: isActive)
          Spacer(minLength: 8)
          if isActive {
            controls
              .transition(controlsTransition)
          }
        }
        VStack(alignment: .leading, spacing: 12) {
          countdown(remaining: remaining, isActive: isActive)
          if isActive {
            controls
              .transition(controlsTransition)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(OneSetTypography.label)
      .buttonStyle(.bordered)
      .tint(OneSetColors.accent)
      .padding(12)
      .background(OneSetColors.surface, in: RoundedRectangle(cornerRadius: 12))
      .animation(stateAnimation, value: isActive)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("recording.rest.countdown")
    }
  }

  private func countdown(remaining: Int, isActive: Bool) -> some View {
    HStack(spacing: 12) {
      Image(systemName: isActive ? "timer" : "checkmark.circle")
        .font(OneSetTypography.metric)
        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(isActive ? "Rest" : "Rest complete")
          .font(OneSetTypography.caption)
          .foregroundStyle(OneSetColors.textSecondary)
        Text(isActive ? String(format: "%d:%02d", remaining / 60, remaining % 60) : "Ready when you are")
          .font(OneSetTypography.metric)
          .monospacedDigit()
          .foregroundStyle(OneSetColors.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var controls: some View {
    HStack(spacing: 12) {
      Button("−15s") { _ = onAdjust(-15) }
        .accessibilityLabel("Reduce rest by 15 seconds")
        .accessibilityIdentifier("recording.rest.reduce")
      Button("+15s") { _ = onAdjust(15) }
        .accessibilityLabel("Add 15 seconds of rest")
        .accessibilityIdentifier("recording.rest.add")
      Button("Skip") { _ = onSkip() }
        .accessibilityIdentifier("recording.rest.skip")
    }
    .frame(minHeight: 44)
  }
}
