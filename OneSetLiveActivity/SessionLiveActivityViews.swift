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

/// What the activity is showing as its main figure.
enum SessionPrimaryFigure: Equatable {
  case duration(since: Date)
  case rest(until: Date)
  case restComplete

  /// A rest deadline that iOS has marked out of date means the rest ended while OneSet was away.
  init(attributes: SessionActivityAttributes, state: SessionActivityAttributes.ContentState, isStale: Bool) {
    if let deadline = state.restDeadline {
      self = isStale ? .restComplete : .rest(until: deadline)
    } else {
      self = .duration(since: attributes.startedAt)
    }
  }
}

/// The rest countdown, counted down by iOS to the deadline so no per-second updates are sent.
struct RestTimerText: View {
  let deadline: Date
  let font: Font

  var body: some View {
    Text(timerInterval: Date.now...max(.now, deadline), pauseTime: nil, countsDown: true, showsHours: false)
      .font(font)
      .foregroundStyle(OneSetColors.accent)
      .multilineTextAlignment(.leading)
      .lineLimit(1)
  }
}

/// The countdown, duration or "Rest complete" in the compact and minimal Dynamic Island and the
/// large expanded slots.
struct SessionFigureText: View {
  let figure: SessionPrimaryFigure
  let font: Font

  var body: some View {
    switch figure {
    case .duration(let startedAt):
      SessionTimerText(startedAt: startedAt, font: font)
    case .rest(let deadline):
      RestTimerText(deadline: deadline, font: font)
    case .restComplete:
      Image(systemName: "checkmark.circle.fill")
        .font(font)
        .foregroundStyle(OneSetColors.accent)
        .accessibilityLabel("Rest complete")
    }
  }
}

/// The dominant figure with its caption: Rest countdown, Rest complete, or Duration.
struct SessionPrimaryBlock: View {
  let figure: SessionPrimaryFigure

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(caption)
        .font(OneSetTypography.caption)
        .foregroundStyle(OneSetColors.textSecondary)
      switch figure {
      case .restComplete:
        Text("Rest complete")
          .font(OneSetTypography.h1)
          .foregroundStyle(OneSetColors.accent)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      default:
        SessionFigureText(figure: figure, font: OneSetTypography.metricLarge)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private var caption: LocalizedStringKey {
    switch figure {
    case .duration: "Duration"
    case .rest: "Rest"
    case .restComplete: "Ready when you are"
    }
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
  let isStale: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      SessionWorkoutName(name: attributes.workoutName)
      HStack(alignment: .bottom) {
        SessionPrimaryBlock(figure: SessionPrimaryFigure(attributes: attributes, state: state, isStale: isStale))
        Spacer(minLength: 12)
        SessionProgressBlock(state: state)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
  }
}
