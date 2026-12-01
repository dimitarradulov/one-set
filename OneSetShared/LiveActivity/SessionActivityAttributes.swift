import ActivityKit
import Foundation

/// The Session Live Activity's data, shared by the app and the widget extension.
struct SessionActivityAttributes: ActivityAttributes, Hashable {
  /// What changes while the session runs.
  struct ContentState: Codable, Hashable, Sendable {
    var completedExercises: Int
    var totalExercises: Int
    /// The rest deadline while resting, absent otherwise.
    var restDeadline: Date?
  }

  /// Fixed for the activity's lifetime.
  let sessionID: UUID
  let workoutName: String
  let startedAt: Date
}
