import Foundation
import Testing
@testable import OneSet

@MainActor
final class FakeLiveActivityCenter: LiveActivityCentering {
  enum Request: Equatable {
    case start(SessionActivityAttributes, SessionLiveActivityContent)
    case update(id: String, SessionLiveActivityContent)
    case end(id: String)
  }

  struct Refused: Error {}

  private(set) var requests: [Request] = []
  private(set) var running: [LiveActivitySnapshot] = []
  var refusesStart = false
  private var counter = 0

  func activities() -> [LiveActivitySnapshot] { running }

  func start(_ attributes: SessionActivityAttributes, content: SessionLiveActivityContent) throws -> String {
    requests.append(.start(attributes, content))
    if refusesStart { throw Refused() }
    counter += 1
    let id = "activity-\(counter)"
    running.append(LiveActivitySnapshot(id: id, sessionID: attributes.sessionID, content: content))
    return id
  }

  func update(id: String, content: SessionLiveActivityContent) async {
    requests.append(.update(id: id, content))
    if let index = running.firstIndex(where: { $0.id == id }) {
      running[index] = LiveActivitySnapshot(id: id, sessionID: running[index].sessionID, content: content)
    }
  }

  func end(id: String) async {
    requests.append(.end(id: id))
    running.removeAll { $0.id == id }
  }
}

/// Stands in for the clock and the wait until a rest ends, so tests decide when time passes.
@MainActor
final class FakeRestClock {
  var now: Date
  private(set) var waits: [Date] = []
  private var firedThrough: Date = .distantPast

  init(now: Date) { self.now = now }

  func wait(until date: Date) async throws {
    waits.append(date)
    while firedThrough < date {
      try Task.checkCancellation()
      await Task.yield()
    }
  }

  /// Moves time to `date` and lets every wait that ends by then finish.
  func advance(to date: Date) {
    now = date
    firedThrough = date
  }
}

@MainActor
struct SessionLiveActivityModelTests {
  private let startedAt = Date(timeIntervalSince1970: 1_800_000_000)

  private func makeModel(
    center: FakeLiveActivityCenter, clock: FakeRestClock? = nil
  ) -> SessionLiveActivityModel {
    guard let clock else { return SessionLiveActivityModel(center: center) }
    return SessionLiveActivityModel(
      center: center, now: { clock.now }, waitUntil: { try await clock.wait(until: $0) })
  }

  private func makeSession(
    id: UUID = UUID(), name: String = "Upper A", exercises: Int = 7, completed: Int = 0,
    supersets: [SupersetPair] = [], restAfter slotID: String? = nil, restEnds: Date? = nil
  ) -> WorkoutSession {
    let list = (0..<exercises).map { index in
      WorkoutSession.Exercise(
        slotID: "slot-\(index)", exerciseKey: "key-\(index)", name: "Exercise \(index)", order: index,
        repTarget: RepTarget(minimum: 6, maximum: 10), instructions: "", stoppingGuidance: "",
        warmupGuidance: "", restSeconds: 120, videoKey: nil
      )
    }
    var session = WorkoutSession(
      id: id, accountID: "user", cycleID: UUID(), programID: "program", resolvedProgramName: "Program",
      week: 1, workoutID: "workout", dayNumber: 1, workoutName: name, startedAt: startedAt,
      finishedAt: startedAt, note: nil, exercises: list, setEntries: [:], weightUnit: .kilograms,
      supersets: supersets
    )
    for index in 0..<completed {
      session.setEntries["slot-\(index)"] = .init(
        weightInput: "50", repsInput: "8", completedAt: startedAt.addingTimeInterval(60))
    }
    if let slotID, let restEnds { session.startRest(after: slotID, seconds: 0, at: restEnds) }
    return session
  }

  private func settle() async {
    for _ in 0..<20 { await Task.yield() }
  }

  private func content(_ completed: Int, of total: Int = 7) -> SessionLiveActivityContent {
    SessionLiveActivityContent(
      state: .init(completedExercises: completed, totalExercises: total, restDeadline: nil), staleDate: nil)
  }

  @Test
  func startingASessionStartsOneActivityWithItsDetails() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let session = makeSession(completed: 3)
    model.sessionChanged(session)
    await settle()
    let attributes = SessionActivityAttributes(sessionID: session.id, workoutName: "Upper A", startedAt: startedAt)
    #expect(center.requests == [.start(attributes, content(3))])
  }

  @Test
  func loggingASetUpdatesTheCompletedCount() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let id = UUID()
    model.sessionChanged(makeSession(id: id))
    await settle()
    model.sessionChanged(makeSession(id: id, completed: 1))
    await settle()
    #expect(center.requests.suffix(1) == [.update(id: "activity-1", content(1))])
    #expect(center.requests.count == 2)
  }

  @Test
  func undoingASetLowersTheCompletedCount() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let id = UUID()
    model.sessionChanged(makeSession(id: id, completed: 2))
    await settle()
    model.sessionChanged(makeSession(id: id, completed: 1))
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", content(1)))
  }

  @Test
  func changesThatLeaveTheContentAloneSendNothing() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let session = makeSession(completed: 1)
    model.sessionChanged(session)
    await settle()
    model.sessionChanged(session)
    await settle()
    #expect(center.requests.count == 1)
  }

  @Test
  func finishingOrDiscardingEndsTheActivity() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    model.sessionChanged(makeSession())
    await settle()
    model.sessionChanged(nil)
    await settle()
    #expect(center.requests.last == .end(id: "activity-1"))
    #expect(center.running.isEmpty)
  }

  @Test
  func aDifferentSessionEndsTheOldActivityAndStartsANewOne() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    model.sessionChanged(makeSession(name: "Upper A"))
    await settle()
    model.sessionChanged(makeSession(name: "Lower B"))
    await settle()
    #expect(center.running.count == 1)
    #expect(center.running.first?.id == "activity-2")
    #expect(center.requests.contains(.end(id: "activity-1")))
  }

  @Test
  func aRefusedStartLeavesTrainingUnaffectedAndIsNotRetriedEveryChange() async {
    let center = FakeLiveActivityCenter()
    center.refusesStart = true
    let model = SessionLiveActivityModel(center: center)
    let id = UUID()
    model.sessionChanged(makeSession(id: id))
    await settle()
    model.sessionChanged(makeSession(id: id, completed: 1))
    await settle()
    model.sessionChanged(nil)
    await settle()
    #expect(center.requests.count == 1)
    #expect(center.running.isEmpty)
  }

  @Test
  func rapidChangesSettleOnTheLatestContentWithOneActivity() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let id = UUID()
    for completed in 0...4 { model.sessionChanged(makeSession(id: id, completed: completed)) }
    await settle()
    #expect(center.running.map(\.content) == [content(4)])
  }

  @Test
  func anActivityAlreadyShowingForTheSessionIsReusedInsteadOfDuplicated() async {
    let center = FakeLiveActivityCenter()
    let session = makeSession()
    let attributes = SessionActivityAttributes(sessionID: session.id, workoutName: "Upper A", startedAt: startedAt)
    _ = try? center.start(attributes, content: content(0))
    let model = SessionLiveActivityModel(center: center)
    model.sessionChanged(makeSession(id: session.id, completed: 2))
    await settle()
    #expect(center.running.count == 1)
    #expect(center.requests.last == .update(id: "activity-1", content(2)))
  }

  // MARK: Rest

  private let restStart = Date(timeIntervalSince1970: 1_800_000_600)

  private func resting(_ seconds: Int, id: UUID, completed: Int = 1) -> WorkoutSession {
    makeSession(id: id, completed: completed, restAfter: "slot-0", restEnds: restStart.addingTimeInterval(TimeInterval(seconds)))
  }

  private func restContent(_ deadline: Date, completed: Int = 1) -> SessionLiveActivityContent {
    SessionLiveActivityContent(
      state: .init(completedExercises: completed, totalExercises: 7, restDeadline: deadline), staleDate: deadline)
  }

  @Test
  func startingARestUpdatesTheActivityWithTheDeadlineAndAMatchingStaleDate() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let id = UUID()
    model.sessionChanged(makeSession(id: id))
    await settle()
    model.sessionChanged(resting(90, id: id))
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", restContent(restStart.addingTimeInterval(90))))
  }

  @Test
  func aSessionRestoredMidRestStartsWithTheCountdown() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let session = resting(60, id: UUID())
    model.sessionChanged(session)
    await settle()
    guard case .start(_, let content)? = center.requests.first else {
      Issue.record("no start")
      return
    }
    #expect(content == restContent(restStart.addingTimeInterval(60)))
  }

  @Test
  func adjustingTheRestUpdatesTheDeadlineAndStaleDateImmediately() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let id = UUID()
    model.sessionChanged(resting(90, id: id))
    await settle()
    model.sessionChanged(resting(120, id: id))
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", restContent(restStart.addingTimeInterval(120))))
    #expect(center.requests.count == 2)
  }

  @Test
  func skippingTheRestReturnsToDuration() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let id = UUID()
    model.sessionChanged(resting(90, id: id))
    await settle()
    var skipped = resting(90, id: id)
    skipped.clearRest()
    model.sessionChanged(skipped)
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", content(1)))
  }

  @Test
  func anUndoThatDismissesTheRestReturnsToDuration() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let id = UUID()
    model.sessionChanged(resting(90, id: id))
    await settle()
    // Undoing the only logged set leaves a deadline behind with no rest anchor.
    var undone = resting(90, id: id)
    undone.setEntries["slot-0"] = nil
    undone.updateRest(afterUndoing: "slot-0")
    #expect(undone.restDeadline != nil)
    model.sessionChanged(undone)
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", content(0)))
  }

  @Test
  func aSupersetRestShowsACountdownLikeAStandaloneRest() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let pair = SupersetPair(firstSlotID: "slot-0", secondSlotID: "slot-1")
    var session = makeSession(completed: 2, supersets: [pair])
    session.updateRest(afterCompleting: "slot-1", standaloneSeconds: nil, at: restStart)
    #expect(session.restSlotID == "slot-1")
    model.sessionChanged(session)
    await settle()
    guard case .start(_, let content)? = center.requests.first else {
      Issue.record("no start")
      return
    }
    #expect(content == restContent(restStart.addingTimeInterval(180), completed: 2))
  }

  @Test
  func aRestEndingWhileOneSetIsOpenReturnsToDuration() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let deadline = restStart.addingTimeInterval(90)
    model.sessionChanged(resting(90, id: UUID()))
    await settle()
    #expect(clock.waits == [deadline])
    clock.advance(to: deadline)
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", content(1)))
  }

  @Test
  func aRestEndingInTheBackgroundKeepsTheDeadlineSoIOSShowsRestComplete() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let deadline = restStart.addingTimeInterval(90)
    model.sessionChanged(resting(90, id: UUID()))
    await settle()
    model.appDidEnterBackground()
    clock.advance(to: deadline)
    await settle()
    #expect(center.requests.count == 1)
    #expect(center.running.first?.content == restContent(deadline))
  }

  @Test
  func returningToTheForegroundAfterARestEndedReturnsToDuration() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let deadline = restStart.addingTimeInterval(90)
    let session = resting(90, id: UUID())
    model.sessionChanged(session)
    await settle()
    model.appDidEnterBackground()
    clock.advance(to: deadline.addingTimeInterval(30))
    model.reconcile(session)
    await settle()
    #expect(center.requests.last == .update(id: "activity-1", content(1)))
  }

  @Test
  func returningToTheForegroundDuringARestKeepsTheCountdown() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let session = resting(90, id: UUID())
    model.sessionChanged(session)
    await settle()
    model.appDidEnterBackground()
    clock.now = restStart.addingTimeInterval(30)
    model.reconcile(session)
    await settle()
    #expect(center.requests.count == 1)
  }

  @Test
  func changingTheRestReplacesTheWaitForTheOldDeadline() async {
    let center = FakeLiveActivityCenter()
    let clock = FakeRestClock(now: restStart)
    let model = makeModel(center: center, clock: clock)
    let id = UUID()
    model.sessionChanged(resting(90, id: id))
    await settle()
    model.sessionChanged(resting(150, id: id))
    await settle()
    clock.advance(to: restStart.addingTimeInterval(90))
    await settle()
    // The old 90 second wait was cancelled, so the 150 second rest still counts down.
    #expect(center.running.first?.content == restContent(restStart.addingTimeInterval(150)))
  }

  // MARK: Reconcile on launch and return to foreground

  private func seed(_ center: FakeLiveActivityCenter, for session: WorkoutSession, completed: Int = 0) {
    let attributes = SessionActivityAttributes(
      sessionID: session.id, workoutName: session.workoutName, startedAt: session.startedAt)
    _ = try? center.start(attributes, content: content(completed))
  }

  @Test
  func reconcileReconnectsToTheMatchingActivityAndRefreshesItsContent() async {
    let center = FakeLiveActivityCenter()
    let id = UUID()
    seed(center, for: makeSession(id: id), completed: 0)
    let model = SessionLiveActivityModel(center: center)
    model.reconcile(makeSession(id: id, completed: 2))
    await settle()
    #expect(center.running.count == 1)
    #expect(center.requests.filter { if case .start = $0 { true } else { false } }.count == 1)
    #expect(center.requests.last == .update(id: "activity-1", content(2)))
  }

  @Test
  func reconcileStartsAnActivityWhenNoneIsLeft() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let session = makeSession(completed: 1)
    model.reconcile(session)
    await settle()
    let attributes = SessionActivityAttributes(sessionID: session.id, workoutName: "Upper A", startedAt: startedAt)
    #expect(center.requests == [.start(attributes, content(1))])
  }

  @Test
  func reconcileRecreatesAnActivityTheLifterSwipedAway() async {
    let center = FakeLiveActivityCenter()
    let model = SessionLiveActivityModel(center: center)
    let session = makeSession()
    model.sessionChanged(session)
    await settle()
    await center.end(id: "activity-1")
    model.reconcile(session)
    await settle()
    #expect(center.running.map(\.id) == ["activity-2"])
  }

  @Test
  func reconcileEndsEveryActivityWhenNoSessionIsActive() async {
    let center = FakeLiveActivityCenter()
    seed(center, for: makeSession())
    seed(center, for: makeSession())
    let model = SessionLiveActivityModel(center: center)
    model.reconcile(nil)
    await settle()
    #expect(center.running.isEmpty)
    #expect(center.requests.filter { if case .end = $0 { true } else { false } }.count == 2)
  }

  @Test
  func reconcileEndsOrphansAndDuplicatesButKeepsTheMatchingActivity() async {
    let center = FakeLiveActivityCenter()
    let id = UUID()
    seed(center, for: makeSession())
    seed(center, for: makeSession(id: id))
    seed(center, for: makeSession(id: id))
    let model = SessionLiveActivityModel(center: center)
    model.reconcile(makeSession(id: id))
    await settle()
    #expect(center.running.count == 1)
    #expect(center.running.first?.sessionID == id)
  }

  @Test
  func reconcileClearsARefusedStartSoItTriesAgain() async {
    let center = FakeLiveActivityCenter()
    center.refusesStart = true
    let model = SessionLiveActivityModel(center: center)
    let session = makeSession()
    model.sessionChanged(session)
    await settle()
    center.refusesStart = false
    model.sessionChanged(session)
    await settle()
    #expect(center.running.isEmpty)
    model.reconcile(session)
    await settle()
    #expect(center.running.count == 1)
  }
}
