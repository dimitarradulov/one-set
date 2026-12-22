import Foundation
import Testing
@testable import OneSet

@MainActor
struct DownloadedVideosModelTests {
  private static func hash(_ digit: String) -> String {
    String(repeating: digit, count: 64)
  }

  private static func reference(name: String, key: String, hash: String, thumbnailKey: String? = nil) -> DownloadedVideoReference {
    DownloadedVideoReference(
      name: name,
      thumbnailKey: thumbnailKey,
      videoKey: "exercise-videos/\(key)/\(hash).mp4"
    )
  }

  @Test func emptyStateFormatsZeroUsageAndLimit() async {
    let store = StubDownloadedVideosStore(byteLimit: 200 * 1024 * 1024, videos: [])
    let model = DownloadedVideosModel(store: store, referencesProvider: { [] })

    await model.load()

    #expect(model.isLoaded)
    #expect(model.items.isEmpty)
    #expect(model.totalBytes == 0)
    #expect(model.formattedTotalSpace == "0 MB")
    #expect(model.formattedByteLimit == "200 MB")
    #expect(model.usageFraction == 0)
    #expect(model.videoCountLabel == "0 videos")
  }

  @Test func ordersLargestFirstWithAlphabeticalTieBreakerAndPreservesSupersededSessionExercise() async {
    let hashA = Self.hash("a")
    let hashB = Self.hash("b")
    let hashC = Self.hash("c")
    let hashSuperseded = Self.hash("d")
    let hashUnmatched = Self.hash("e")

    let legPress = Self.reference(name: "Leg press", key: "leg-press", hash: hashA)
    let row = Self.reference(name: "Seated row", key: "seated-row", hash: hashB)
    let curl = Self.reference(name: "Bicep curl", key: "bicep-curl", hash: hashC)
    let activeOnly = Self.reference(name: "Active squat", key: "active-squat", hash: hashSuperseded)

    let store = StubDownloadedVideosStore(
      byteLimit: 200 * 1024 * 1024,
      videos: [
        CachedExerciseVideo(contentHash: hashB, byteCount: 10 * 1024 * 1024, lastUsed: .now),
        CachedExerciseVideo(contentHash: hashA, byteCount: 25 * 1024 * 1024, lastUsed: .now),
        CachedExerciseVideo(contentHash: hashC, byteCount: 10 * 1024 * 1024, lastUsed: .now),
        CachedExerciseVideo(contentHash: hashSuperseded, byteCount: 5 * 1024 * 1024, lastUsed: .now),
        CachedExerciseVideo(contentHash: hashUnmatched, byteCount: 12 * 1024 * 1024, lastUsed: .now)
      ]
    )
    let model = DownloadedVideosModel(store: store, referencesProvider: { [legPress, row, curl, activeOnly] })

    await model.load()

    #expect(store.lastKeptHashes == [hashA, hashB, hashC, hashSuperseded])
    #expect(model.items.map(\.exerciseName) == ["Leg press", "Bicep curl", "Seated row", "Active squat"])
    #expect(model.totalBytes == 50 * 1024 * 1024)
    #expect(model.usageFraction == 0.25)
    #expect(model.videoCountLabel == "4 videos")
  }

  @Test func removeSingleItemAndRemoveAllUpdateState() async throws {
    let hashA = Self.hash("a")
    let hashB = Self.hash("b")
    let store = StubDownloadedVideosStore(
      byteLimit: 200 * 1024 * 1024,
      videos: [
        CachedExerciseVideo(contentHash: hashA, byteCount: 12 * 1024 * 1024, lastUsed: .now),
        CachedExerciseVideo(contentHash: hashB, byteCount: 8 * 1024 * 1024, lastUsed: .now)
      ]
    )
    let model = DownloadedVideosModel(
      store: store,
      referencesProvider: {
        [
          Self.reference(name: "Hack squat", key: "hack-squat", hash: hashA),
          Self.reference(name: "Leg curl", key: "leg-curl", hash: hashB)
        ]
      }
    )

    await model.load()
    let first = try #require(model.items.first)
    await model.remove(first)

    #expect(model.items.map(\.contentHash) == [hashB])
    #expect(model.totalBytes == 8 * 1024 * 1024)
    #expect(model.videoCountLabel == "1 video")

    await model.removeAll()

    #expect(model.items.isEmpty)
    #expect(model.totalBytes == 0)
    #expect(model.videoCountLabel == "0 videos")
  }

  @Test func removalFailurePresentsErrorAndReloadsTrueState() async {
    let hashA = Self.hash("a")
    let store = StubDownloadedVideosStore(
      byteLimit: 200 * 1024 * 1024,
      videos: [CachedExerciseVideo(contentHash: hashA, byteCount: 5 * 1024 * 1024, lastUsed: .now)]
    )
    store.removalError = CocoaError(.fileWriteNoPermission)
    let model = DownloadedVideosModel(
      store: store,
      referencesProvider: { [Self.reference(name: "Hack squat", key: "hack-squat", hash: hashA)] }
    )

    await model.load()
    await model.remove(model.items[0])

    #expect(model.removalErrorPresented)
    #expect(!model.removalErrorMessage.isEmpty)
    #expect(model.items.count == 1)
  }
}

private final class StubDownloadedVideosStore: ExerciseVideoStore, @unchecked Sendable {
  let byteLimit: Int
  var videos: [CachedExerciseVideo]
  var lastKeptHashes: Set<String> = []
  var removalError: (any Error)?

  init(byteLimit: Int, videos: [CachedExerciseVideo]) {
    self.byteLimit = byteLimit
    self.videos = videos
  }

  func localVideo(for videoKey: String) async -> ExerciseVideoAvailability { .unavailable }

  @discardableResult
  func prefetch(_ videoKeys: [String?]) -> Task<Void, Never> { Task {} }

  func cachedVideos(pruningHashesNotIn keptHashes: Set<String>) async -> ExerciseVideoStorageSnapshot {
    lastKeptHashes = keptHashes
    videos.removeAll { !keptHashes.contains($0.contentHash) }
    return ExerciseVideoStorageSnapshot(byteLimit: byteLimit, videos: videos)
  }

  func removeCachedVideo(contentHash: String) async throws {
    if let removalError { throw removalError }
    videos.removeAll { $0.contentHash == contentHash }
  }

  func removeAllCachedVideos() async throws {
    if let removalError { throw removalError }
    videos.removeAll()
  }
}
