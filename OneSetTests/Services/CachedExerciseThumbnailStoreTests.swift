import CryptoKit
import Foundation
import Synchronization
import Testing
import UIKit
@testable import OneSet

struct CachedExerciseThumbnailStoreTests {
  private static let baseURL = URL(string: "https://media.example.com")!
  private let directory = FileManager.default.temporaryDirectory
    .appending(path: "CachedExerciseThumbnailStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  private static let jpeg: Data = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).jpegData(withCompressionQuality: 0.8) {
    UIColor.gray.setFill()
    $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
  }

  private static func key(for data: Data, exercise: String = "bear-crawl") -> String {
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return "exercise-thumbnails/\(exercise)/\(hash).jpg"
  }

  @Test
  func downloadsAVerifiedThumbnailFromTheMediaHostOnceThenServesItFromCache() async throws {
    let requests = Mutex<[URL]>([])
    let key = Self.key(for: Self.jpeg)
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory) { request in
      requests.withLock { $0.append(request.url!) }
      return (Self.jpeg, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    #expect(await store.thumbnail(for: key) != nil)
    #expect(await store.thumbnail(for: key) != nil)
    #expect(requests.withLock { $0 } == [Self.baseURL.appending(path: key)])

    let fresh = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory) { _ in
      throw URLError(.notConnectedToInternet)
    }
    #expect(await fresh.thumbnail(for: key) != nil, "a later launch reads the saved file offline")
  }

  @Test
  func cachedLookupNeverReachesTheNetwork() async {
    let requests = Mutex(0)
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory) { request in
      requests.withLock { $0 += 1 }
      return (Self.jpeg, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    let key = Self.key(for: Self.jpeg)

    #expect(await store.cachedThumbnail(for: key) == nil)
    #expect(requests.withLock { $0 } == 0)
    #expect(await store.thumbnail(for: key) != nil)
    #expect(await store.cachedThumbnail(for: key) != nil)
    #expect(requests.withLock { $0 } == 1)
  }

  @Test
  func aCallerThatLeavesCancelsItsDownloadAndSavesNothing() async {
    let gate = DownloadGate()
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory, fetch: gate.fetch)
    let key = Self.key(for: Self.jpeg)

    let row = Task { await store.thumbnail(for: key) }
    await gate.waitUntilStarted(1)
    row.cancel()

    #expect(await row.value == nil)
    #expect(await gate.wasCancelled())
    #expect(await store.cachedThumbnail(for: key) == nil)
  }

  @Test
  func aSharedDownloadContinuesWhileAnotherCallerStillWaits() async {
    let gate = DownloadGate()
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory, fetch: gate.fetch)
    let key = Self.key(for: Self.jpeg)

    let leaving = Task { await store.thumbnail(for: key) }
    await gate.waitUntilStarted(1)
    let staying = Task { await store.thumbnail(for: key) }
    await Self.waitUntil { await store.downloadWaiterCount(for: key) == 2 }
    leaving.cancel()
    await Self.waitUntil { await store.downloadWaiterCount(for: key) == 1 }
    await gate.finish(with: Self.jpeg)

    #expect(await staying.value != nil)
    #expect(await gate.startedCount() == 1)
  }

  @Test
  func rejectsADownloadWhoseHashDoesNotMatchTheKey() async {
    let key = Self.key(for: Data("something else".utf8))
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory) { request in
      (Self.jpeg, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    #expect(await store.thumbnail(for: key) == nil)
    #expect(!FileManager.default.fileExists(atPath: directory.path)
      || (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.isEmpty == true)
  }

  @Test
  func malformedKeysAndFailedRequestsGiveNoThumbnail() async {
    let store = CachedExerciseThumbnailStore(baseURL: Self.baseURL, directory: directory) { request in
      (Data(), HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
    }
    #expect(await store.thumbnail(for: "not-a-key") == nil)
    #expect(await store.thumbnail(for: Self.key(for: Self.jpeg)) == nil)
  }

  /// Yields until the condition holds, so tests wait on state rather than on elapsed time.
  private static func waitUntil(_ condition: () async -> Bool) async {
    while await !condition() { await Task.yield() }
  }
}

/// A fetch that waits until the test finishes it, and records whether it was cancelled first.
private actor DownloadGate {
  private var started = 0
  private var cancelled = false
  private var reply: Data?
  private var waiters: [CheckedContinuation<Void, Never>] = []

  nonisolated var fetch: CachedExerciseThumbnailStore.Fetch {
    { request in try await self.serve(request) }
  }

  private func serve(_ request: URLRequest) async throws -> (Data, URLResponse) {
    started += 1
    waiters.forEach { $0.resume() }
    waiters = []
    while reply == nil {
      if Task.isCancelled {
        cancelled = true
        throw CancellationError()
      }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return (reply!, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }

  func waitUntilStarted(_ count: Int) async {
    while started < count { await withCheckedContinuation { waiters.append($0) } }
  }

  func finish(with data: Data) { reply = data }
  func wasCancelled() -> Bool { cancelled }
  func startedCount() -> Int { started }
}
