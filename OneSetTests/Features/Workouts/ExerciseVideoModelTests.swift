import Foundation
import Synchronization
import Testing
@testable import OneSet

@MainActor
struct ExerciseVideoModelTests {
  private static let videoKey = "exercise-videos/leg-press/\(String(repeating: "0", count: 64)).mp4"
  private static let otherKey = "exercise-videos/leg-curl/\(String(repeating: "1", count: 64)).mp4"
  private static let file = URL(fileURLWithPath: "/tmp/leg-press.mp4")

  @Test func startsLoadingAndBecomesReadyOnceTheStoreHasTheVideo() async {
    let store = LookupVideoStore(answers: [Self.videoKey: .ready(Self.file)])
    let model = ExerciseVideoModel(videoKey: Self.videoKey, store: store)
    #expect(model.availability == nil)

    await model.load(Self.videoKey)

    #expect(model.availability == .ready(Self.file))
    #expect(store.lookups == [Self.videoKey])
  }

  @Test func reportsAnUnavailableVideo() async {
    let model = ExerciseVideoModel(videoKey: Self.videoKey, store: LookupVideoStore(answers: [:]))

    await model.load(Self.videoKey)

    #expect(model.availability == .unavailable)
  }

  @Test func withoutAVideoKeyIsUnavailableAtOnceAndLooksNothingUp() async {
    let store = LookupVideoStore(answers: [:])
    let model = ExerciseVideoModel(videoKey: nil, store: store)
    #expect(model.availability == .unavailable)

    await model.load(nil)

    #expect(model.availability == .unavailable)
    #expect(store.lookups.isEmpty)
  }

  @Test func withoutAStoreIsUnavailableAtOnce() async {
    let model = ExerciseVideoModel(videoKey: Self.videoKey, store: nil)
    #expect(model.availability == .unavailable)

    await model.load(Self.videoKey)

    #expect(model.availability == .unavailable)
  }

  @Test func loadingAnotherKeyShowsThatExercisesVideo() async {
    let other = URL(fileURLWithPath: "/tmp/leg-curl.mp4")
    let store = LookupVideoStore(answers: [Self.videoKey: .ready(Self.file), Self.otherKey: .ready(other)])
    let model = ExerciseVideoModel(videoKey: Self.videoKey, store: store)

    await model.load(Self.videoKey)
    await model.load(Self.otherKey)

    #expect(model.availability == .ready(other))
    #expect(store.lookups == [Self.videoKey, Self.otherKey])
  }
}

/// Answers lookups from a fixed table and records each key looked up.
private final class LookupVideoStore: ExerciseVideoStore {
  private let answers: [String: ExerciseVideoAvailability]
  private let recorded = Mutex<[String]>([])

  init(answers: [String: ExerciseVideoAvailability]) {
    self.answers = answers
  }

  var lookups: [String] { recorded.withLock { $0 } }

  func localVideo(for videoKey: String) async -> ExerciseVideoAvailability {
    recorded.withLock { $0.append(videoKey) }
    return answers[videoKey] ?? .unavailable
  }

  func prefetch(_ videoKeys: [String?]) -> Task<Void, Never> { Task {} }
}
