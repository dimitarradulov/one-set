import SwiftUI

/// The session duration, counted up by iOS from the session start so no per-second updates are sent.
struct SessionTimerText: View {
  let startedAt: Date
  let font: Font

  var body: some View {
    Text(timerInterval: startedAt...Date.distantFuture, pauseTime: nil, countsDown: false, showsHours: false)
      .font(font)
      .foregroundStyle(OneSetColors.textPrimary)
      .multilineTextAlignment(.leading)
      .lineLimit(1)
  }
}

struct SessionDurationBlock: View {
  let startedAt: Date

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("Duration")
        .font(OneSetTypography.caption)
        .foregroundStyle(OneSetColors.textSecondary)
      SessionTimerText(startedAt: startedAt, font: OneSetTypography.metricLarge)
    }
    .accessibilityElement(children: .combine)
  }
}

struct SessionProgressBlock: View {
  let state: SessionActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .trailing, spacing: 2) {
      Text("Exercises")
        .font(OneSetTypography.caption)
        .foregroundStyle(OneSetColors.textSecondary)
      Text("\(state.completedExercises)/\(state.totalExercises)")
        .font(OneSetTypography.metricLarge)
        .foregroundStyle(OneSetColors.textPrimary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(state.completedExercises) of \(state.totalExercises) exercises completed")
  }
}

struct SessionWorkoutName: View {
  let name: String

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "dumbbell.fill")
        .foregroundStyle(OneSetColors.accent)
        .accessibilityHidden(true)
      Text(name)
        .font(OneSetTypography.label)
        .foregroundStyle(OneSetColors.textSecondary)
        .lineLimit(1)
    }
  }
}

struct SessionLockScreenView: View {
  let attributes: SessionActivityAttributes
  let state: SessionActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      SessionWorkoutName(name: attributes.workoutName)
      HStack(alignment: .bottom) {
        SessionDurationBlock(startedAt: attributes.startedAt)
        Spacer(minLength: 12)
        SessionProgressBlock(state: state)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
  }
}
