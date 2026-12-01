import ActivityKit
import SwiftUI
import WidgetKit

/// The Session Live Activity on the Lock Screen and in the Dynamic Island. Display only.
struct SessionLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SessionActivityAttributes.self) { context in
      SessionLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
        .activityBackgroundTint(OneSetColors.background)
        .activitySystemActionForegroundColor(OneSetColors.accent)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          SessionPrimaryBlock(figure: figure(context))
            .padding(.top, 10)
            .padding(.leading, 6)
        }
        DynamicIslandExpandedRegion(.trailing) {
          SessionProgressBlock(state: context.state)
            .padding(.top, 10)
            .padding(.trailing, 6)
        }
        DynamicIslandExpandedRegion(.bottom) {
          SessionWorkoutName(name: context.attributes.workoutName)
        }
      } compactLeading: {
        Image(systemName: "dumbbell.fill")
          .foregroundStyle(OneSetColors.accent)
          .accessibilityHidden(true)
      } compactTrailing: {
        SessionFigureText(figure: figure(context), font: OneSetTypography.label)
          .frame(maxWidth: 56)
      } minimal: {
        SessionFigureText(figure: figure(context), font: OneSetTypography.caption)
          .minimumScaleFactor(0.6)
      }
      .keylineTint(OneSetColors.accent)
    }
  }

  private func figure(_ context: ActivityViewContext<SessionActivityAttributes>) -> SessionPrimaryFigure {
    SessionPrimaryFigure(attributes: context.attributes, state: context.state, isStale: context.isStale)
  }
}
