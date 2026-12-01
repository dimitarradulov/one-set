import Foundation
import OSLog

/// Owns the Session Live Activity lifecycle: maps the active session to what the Lock Screen and
/// Dynamic Island show, and keeps one system activity in step with it. It never asks for permission;
/// when iOS refuses to start an activity, training carries on without one.
@MainActor
final class SessionLiveActivityModel {
  /// What the lifter's session should look like outside OneSet.
  private struct Target: Equatable {
    let attributes: SessionActivityAttributes
    var content: SessionLiveActivityContent
  }

  /// What the center has been told for the running activity.
  private struct Shown {
    let id: String
    let sessionID: UUID
    var content: SessionLiveActivityContent
  }

  private let center: any LiveActivityCentering
  private let logger = Logger(subsystem: "OneSet", category: "LiveActivity")
  private let now: @MainActor () -> Date
  private let waitUntil: @MainActor (Date) async throws -> Void
  private var session: WorkoutSession?
  private var isInBackground = false
  private var restEndTimer: (deadline: Date, task: Task<Void, Never>)?
  private var target: Target?
  private var shown: Shown?
  /// The session iOS refused an activity for, so later changes do not ask again.
  private var refusedSessionID: UUID?
  private var worker: Task<Void, Never>?

  init(
    center: any LiveActivityCentering,
    now: @escaping @MainActor () -> Date = { .now },
    waitUntil: @escaping @MainActor (Date) async throws -> Void = {
      try await Task.sleep(for: .seconds(max(0, $0.timeIntervalSinceNow)))
    }
  ) {
    self.center = center
    self.now = now
    self.waitUntil = waitUntil
  }

  /// Called when the active session changes in any way, including becoming nil. Never throws and
  /// returns at once; the center is brought in step in the background.
  func sessionChanged(_ session: WorkoutSession?) {
    self.session = session
    update()
  }

  // MARK: Scene phase

  /// OneSet left the foreground. A rest that ends from now on stays on its deadline so iOS marks
  /// the activity out of date and shows "Rest complete". Returning to the foreground goes through
  /// `reconcile`, which puts a rest that ended meanwhile back to duration.
  func appDidEnterBackground() {
    isInBackground = true
    restEndTimer?.task.cancel()
    restEndTimer = nil
  }

  // MARK: Updating

  private func update() {
    let now = now()
    target = session.map { Self.target(for: $0, now: now, isInBackground: isInBackground) }
    scheduleRestEnd()
    if target?.attributes.sessionID != refusedSessionID { refusedSessionID = nil }
    guard worker == nil else { return }
    worker = Task {
      await drain()
      worker = nil
    }
  }

  /// Called at launch and whenever OneSet returns to the foreground (which also clears the
  /// background state, so a rest that ended meanwhile goes back to duration). Brings the system activities in
  /// step with the active session: reconnects to the one for this session or starts it if missing,
  /// ends every other activity (including when no session is active), refreshes the content, and
  /// lets a start iOS refused earlier be tried again. It only talks to the Live Activity center, so
  /// it never schedules a rest alert, retroactive or otherwise.
  func reconcile(_ session: WorkoutSession?) {
    refusedSessionID = nil
    isInBackground = false
    // Forget what was last sent: the system activity may have changed or gone since, so it is read
    // from the center again and adopted, updated or recreated.
    shown = nil
    sessionChanged(session)
  }

  /// What a session shows. A rest counts down to its deadline. One that has ended while OneSet is
  /// open shows duration again; one that ended in the background keeps its deadline so iOS marks the
  /// activity out of date.
  private static func target(for session: WorkoutSession, now: Date, isInBackground: Bool) -> Target {
    var deadline = session.activeRestDeadline
    if let ended = deadline, ended <= now, !isInBackground { deadline = nil }
    return Target(
      attributes: SessionActivityAttributes(
        sessionID: session.id, workoutName: session.workoutName, startedAt: session.startedAt),
      content: SessionLiveActivityContent(
        state: .init(
          completedExercises: session.completedExerciseCount,
          totalExercises: session.exercises.count,
          restDeadline: deadline
        ),
        staleDate: deadline
      )
    )
  }

  /// Returns the activity to duration the moment a rest ends while OneSet is open.
  private func scheduleRestEnd() {
    guard let deadline = target?.content.state.restDeadline, deadline > now(), !isInBackground else {
      restEndTimer?.task.cancel()
      restEndTimer = nil
      return
    }
    if restEndTimer?.deadline == deadline { return }
    restEndTimer?.task.cancel()
    let task = Task {
      guard (try? await waitUntil(deadline)) != nil else { return }
      restEndTimer = nil
      update()
    }
    restEndTimer = (deadline, task)
  }

  private enum Step {
    case end(id: String)
    case start(Target)
    case update(id: String, SessionLiveActivityContent)
  }

  /// Applies the latest target one request at a time. The target is read again after every
  /// suspension, so changes that arrive meanwhile are never lost or applied out of order.
  private func drain() async {
    while let step = nextStep() ?? nextOrphanStep() {
      switch step {
      case .end(let id):
        shown = nil
        await center.end(id: id)
      case .start(let target):
        start(target)
      case .update(let id, let content):
        shown?.content = content
        await center.update(id: id, content: content)
      }
    }
  }

  private func nextStep() -> Step? {
    guard let target else {
      return shown.map { .end(id: $0.id) }
    }
    if let shown {
      if shown.sessionID != target.attributes.sessionID { return .end(id: shown.id) }
      return shown.content == target.content ? nil : .update(id: shown.id, target.content)
    }
    return refusedSessionID == target.attributes.sessionID ? nil : .start(target)
  }

  /// Any activity that is not the one this model shows: left over from an earlier launch, or for a
  /// session that is no longer active.
  private func nextOrphanStep() -> Step? {
    center.activities().first { $0.id != shown?.id }.map { .end(id: $0.id) }
  }

  private func start(_ target: Target) {
    let sessionID = target.attributes.sessionID
    // Reuse an activity iOS already shows for this session instead of adding a second one.
    if let existing = center.activities().first(where: { $0.sessionID == sessionID }) {
      shown = Shown(id: existing.id, sessionID: sessionID, content: existing.content)
      return
    }
    do {
      let id = try center.start(target.attributes, content: target.content)
      shown = Shown(id: id, sessionID: sessionID, content: target.content)
    } catch {
      refusedSessionID = sessionID
      logger.info("Session Live Activity not started: \(error.localizedDescription)")
    }
  }
}
