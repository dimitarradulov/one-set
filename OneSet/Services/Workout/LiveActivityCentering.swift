import ActivityKit
import Foundation
import OSLog

/// What a Session Live Activity shows right now, plus when iOS should mark it out of date.
struct SessionLiveActivityContent: Equatable, Sendable {
  var state: SessionActivityAttributes.ContentState
  var staleDate: Date?
}

/// An activity iOS is already showing for OneSet.
struct LiveActivitySnapshot: Equatable, Sendable {
  let id: String
  let sessionID: UUID
  let content: SessionLiveActivityContent
}

/// The Live Activity operations the Session Live Activity model uses.
@MainActor
protocol LiveActivityCentering: AnyObject {
  /// Activities for OneSet that are still showing.
  func activities() -> [LiveActivitySnapshot]
  /// Starts an activity and returns its identifier. Throws when iOS refuses, for example when Live
  /// Activities are off for OneSet.
  func start(_ attributes: SessionActivityAttributes, content: SessionLiveActivityContent) throws -> String
  func update(id: String, content: SessionLiveActivityContent) async
  func end(id: String) async
}

/// The system Live Activity framework.
@MainActor
final class SystemLiveActivityCenter: LiveActivityCentering {
  private let logger = Logger(subsystem: "OneSet", category: "LiveActivity")

  func activities() -> [LiveActivitySnapshot] {
    Activity<SessionActivityAttributes>.activities
      .filter { $0.activityState == .active || $0.activityState == .stale }
      .map { activity in
        LiveActivitySnapshot(
          id: activity.id, sessionID: activity.attributes.sessionID,
          content: SessionLiveActivityContent(
            state: activity.content.state, staleDate: activity.content.staleDate)
        )
      }
  }

  func start(_ attributes: SessionActivityAttributes, content: SessionLiveActivityContent) throws -> String {
    let activity = try Activity.request(
      attributes: attributes,
      content: ActivityContent(state: content.state, staleDate: content.staleDate),
      pushType: nil
    )
    return activity.id
  }

  func update(id: String, content: SessionLiveActivityContent) async {
    await Self.updateActivity(id: id, content: content)
  }

  func end(id: String) async {
    await Self.endActivity(id: id)
  }

  // Looked up off the main actor because Activity's async methods are not isolated to it.
  private nonisolated static func updateActivity(id: String, content: SessionLiveActivityContent) async {
    guard let activity = activity(id: id) else { return }
    await activity.update(ActivityContent(state: content.state, staleDate: content.staleDate))
  }

  private nonisolated static func endActivity(id: String) async {
    guard let activity = activity(id: id) else { return }
    await activity.end(nil, dismissalPolicy: .immediate)
  }

  private nonisolated static func activity(id: String) -> Activity<SessionActivityAttributes>? {
    Activity<SessionActivityAttributes>.activities.first { $0.id == id }
  }
}

/// Stands in for the system in UI tests, which must never start real activities.
@MainActor
final class InertLiveActivityCenter: LiveActivityCentering {
  func activities() -> [LiveActivitySnapshot] { [] }
  func start(_ attributes: SessionActivityAttributes, content: SessionLiveActivityContent) throws -> String {
    UUID().uuidString
  }
  func update(id: String, content: SessionLiveActivityContent) async {}
  func end(id: String) async {}
}
