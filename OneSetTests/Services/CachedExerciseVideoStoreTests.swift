import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import OneSet

struct CachedExerciseVideoStoreTests {
  /// SHA-256 of the ASCII bytes "abc" (FIPS 180-2 test vector).
  private static let abcHash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  private static let videoKey = "exercise-videos/bear-crawl/\(abcHash).mp4"
  /// SHA-256 of the ASCII bytes "abd", which a reply of "abc" never matches.
  private static let mismatchedHash = "a52d159f262b2c6ddb724a61840befc36eb30c88877a4030b65cbe86298449c9"
  private static let baseURL = URL(string: "https://media.example.com")!

  private let directory: URL

  init() throws {
    directory = FileManager.default.temporaryDirectory
      .appending(path: "CachedExerciseVideoStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  private func makeStore(
    _ network: StubVideoNetwork, byteLimit: Int = CachedExerciseVideoStore.defaultByteLimit
  ) -> CachedExerciseVideoStore {
    let clock = TestClock()
    return CachedExerciseVideoStore(
      baseURL: Self.baseURL, directory: directory, byteLimit: byteLimit, now: clock.tick, download: network.download
    )
  }

  /// Names of the cached video files.
  private func cachedFiles() -> Set<String> {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    return Set(names.filter { $0.hasSuffix(".mp4") })
  }

  private func cachedByteCount() -> Int {
    cachedFiles().reduce(0) { total, name in
      let size = try? FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)[.size]
      return total + ((size as? Int) ?? 0)
    }
  }

  private func bytes(of availability: ExerciseVideoAvailability) throws -> Data {
    guard case .ready(let url) = availability else {
      Issue.record("Expected a ready video, got \(availability)")
      return Data()
    }
    return try Data(contentsOf: url)
  }

  @Test func missDownloadsVerifiedFileFromMediaBaseURL() async throws {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))

    let result = await makeStore(network).localVideo(for: Self.videoKey)

    #expect(try bytes(of: result) == Data("abc".utf8))
    #expect(network.requests.count == 1)
    #expect(network.requests.first?.url?.absoluteString
      == "https://media.example.com/exercise-videos/bear-crawl/\(Self.abcHash).mp4")
    #expect(network.requests.first?.cachePolicy == .reloadIgnoringLocalCacheData)
  }

  @Test func cacheHitMakesNoRequest() async throws {
    _ = await makeStore(StubVideoNetwork(.body(Data("abc".utf8)))).localVideo(for: Self.videoKey)
    let offline = StubVideoNetwork(.offline)

    let result = await makeStore(offline).localVideo(for: Self.videoKey)

    #expect(try bytes(of: result) == Data("abc".utf8))
    #expect(offline.requests.isEmpty)
  }

  @Test func hashMismatchIsUnavailableAndLeavesNothingCached() async {
    let tampered = StubVideoNetwork(.body(Data("abd".utf8)))
    #expect(await makeStore(tampered).localVideo(for: Self.videoKey) == .unavailable)

    let offline = StubVideoNetwork(.offline)
    #expect(await makeStore(offline).localVideo(for: Self.videoKey) == .unavailable)
    #expect(offline.requests.count == 1)
  }

  @Test func networkFailureIsUnavailable() async {
    let network = StubVideoNetwork(.offline)
    #expect(await makeStore(network).localVideo(for: Self.videoKey) == .unavailable)
  }

  @Test func unsuccessfulStatusIsUnavailableAndLeavesNothingCached() async {
    #expect(await makeStore(StubVideoNetwork(.body(Data("abc".utf8), status: 404))).localVideo(for: Self.videoKey)
      == .unavailable)

    let offline = StubVideoNetwork(.offline)
    #expect(await makeStore(offline).localVideo(for: Self.videoKey) == .unavailable)
    #expect(offline.requests.count == 1)
  }

  @Test func interruptedDownloadIsNeverLaterReturnedAsReady() async {
    let interrupted = StubVideoNetwork(.interrupted(partial: Data("ab".utf8)))
    #expect(await makeStore(interrupted).localVideo(for: Self.videoKey) == .unavailable)

    let offline = StubVideoNetwork(.offline)
    #expect(await makeStore(offline).localVideo(for: Self.videoKey) == .unavailable)
    #expect(offline.requests.count == 1)
  }

  @Test func concurrentRequestsForOneKeyShareOneDownload() async throws {
    let network = StubVideoNetwork(.body(Data("abc".utf8)), delay: .milliseconds(100))
    let store = makeStore(network)

    async let first = store.localVideo(for: Self.videoKey)
    async let second = store.localVideo(for: Self.videoKey)
    async let third = store.localVideo(for: Self.videoKey)
    let results = await [first, second, third]

    for result in results {
      #expect(try bytes(of: result) == Data("abc".utf8))
    }
    #expect(network.requests.count == 1)
  }

  @Test func prefetchFillsTheCacheSoALaterLookupMakesNoRequest() async throws {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))
    let store = makeStore(network)

    await store.prefetch([nil, Self.videoKey, nil, Self.videoKey]).value

    #expect(network.requests.count == 1)
    let result = await store.localVideo(for: Self.videoKey)
    #expect(try bytes(of: result) == Data("abc".utf8))
    #expect(network.requests.count == 1)
  }

  @Test func prefetchToleratesFailuresAndKeepsTheVideosThatVerify() async throws {
    // Every request answers "abc", so the second key fails its SHA-256 check.
    let mismatchedKey = "exercise-videos/box-jump/\(Self.mismatchedHash).mp4"
    let store = makeStore(StubVideoNetwork(.body(Data("abc".utf8))))

    await store.prefetch([mismatchedKey, "not-a-video-key", Self.videoKey]).value

    let offline = StubVideoNetwork(.offline)
    let reopened = makeStore(offline)
    #expect(try bytes(of: await reopened.localVideo(for: Self.videoKey)) == Data("abc".utf8))
    #expect(await reopened.localVideo(for: mismatchedKey) == .unavailable)
    #expect(offline.requests.count == 1)
  }

  @Test func prefetchWhileOfflineCachesNothing() async {
    let store = makeStore(StubVideoNetwork(.offline))

    await store.prefetch([Self.videoKey]).value

    let offline = StubVideoNetwork(.offline)
    #expect(await makeStore(offline).localVideo(for: Self.videoKey) == .unavailable)
    #expect(offline.requests.count == 1)
  }

  @Test func detailLookupDuringPrefetchSharesItsDownload() async throws {
    let network = StubVideoNetwork(.body(Data("abc".utf8)), delay: .milliseconds(100))
    let store = makeStore(network)

    let prefetch = store.prefetch([Self.videoKey])
    while network.requests.isEmpty { await Task.yield() }
    let result = await store.localVideo(for: Self.videoKey)
    await prefetch.value

    #expect(try bytes(of: result) == Data("abc".utf8))
    #expect(network.requests.count == 1)
  }

  @Test func prefetchDownloadsAtLowURLSessionPriority() async {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))

    await makeStore(network).prefetch([Self.videoKey]).value

    #expect(network.priorities == [URLSessionTask.lowPriority])
  }

  @Test func detailLookupDownloadsAtDefaultURLSessionPriority() async {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))

    _ = await makeStore(network).localVideo(for: Self.videoKey)

    #expect(network.priorities == [URLSessionTask.defaultPriority])
  }

  @Test func detailLookupDuringPrefetchRaisesItsDownloadPriority() async {
    let network = StubVideoNetwork(.body(Data("abc".utf8)), delay: .milliseconds(100))
    let store = makeStore(network)

    let prefetch = store.prefetch([Self.videoKey])
    while network.requests.isEmpty { await Task.yield() }
    #expect(network.priorities == [URLSessionTask.lowPriority])
    _ = await store.localVideo(for: Self.videoKey)
    await prefetch.value

    #expect(network.priorities == [URLSessionTask.defaultPriority])
  }

  @Test func downloadPriorityAppliesToTheSessionTaskAndFollowsARaise() throws {
    let url = try #require(URL(string: "https://media.example.com/video.mp4"))
    let task = URLSession(configuration: .ephemeral).downloadTask(with: url)
    defer { task.cancel() }
    let priority = ExerciseVideoDownloadPriority(URLSessionTask.lowPriority)

    priority.urlSession(URLSession.shared, didCreateTask: task)
    #expect(task.priority == URLSessionTask.lowPriority)

    priority.raise(to: URLSessionTask.defaultPriority)
    #expect(task.priority == URLSessionTask.defaultPriority)
    priority.raise(to: URLSessionTask.lowPriority)
    #expect(task.priority == URLSessionTask.defaultPriority)
  }

  @Test(arguments: [
    "exercise-videos/bear-crawl/not-a-hash.mp4",
    "exercise-videos/bear-crawl/\(String(repeating: "A", count: 64)).mp4",
    "https://media.example.com/exercise-videos/bear-crawl/\(abcHash).mp4",
    "exercise-videos/bear-crawl/\(abcHash).mov",
    ""
  ])
  func malformedKeyIsUnavailableWithoutRequest(videoKey: String) async {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))
    #expect(await makeStore(network).localVideo(for: videoKey) == .unavailable)
    #expect(network.requests.isEmpty)
  }

  @Test func missingMediaBaseURLIsUnavailableWithoutRequest() async {
    let network = StubVideoNetwork(.body(Data("abc".utf8)))
    let store = CachedExerciseVideoStore(baseURL: nil, directory: directory, download: network.download)
    #expect(await store.localVideo(for: Self.videoKey) == .unavailable)
    #expect(network.requests.isEmpty)
  }

  @Test func liveSessionDisablesURLCache() {
    let configuration = CachedExerciseVideoStore.liveSession.configuration
    #expect(configuration.urlCache == nil)
    #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
  }

  @Test(arguments: [
    ("https://media.oneset.dev", "https://media.oneset.dev"),
    ("http://media.oneset.dev", nil),
    ("", nil),
    ("$(ONESET_MEDIA_BASE_URL)", nil)
  ] as [(String, String?)])
  func mediaBaseURLRequiresHTTPS(configured: String, expected: String?) {
    #expect(CachedExerciseVideoStore.mediaBaseURL(configured: configured)?.absoluteString == expected)
  }

  // MARK: - Least-recently-used eviction

  @Test func productionByteLimitIs200MB() {
    #expect(CachedExerciseVideoStore.defaultByteLimit == 200 * 1024 * 1024)
  }

  @Test func insertPastLimitEvictsLeastRecentlyUsedFirst() async throws {
    let videos = (1...3).map { TestVideo(index: $0, size: 10) }
    let store = makeStore(StubVideoNetwork(serving: videos), byteLimit: 25)

    for video in videos {
      #expect(try bytes(of: await store.localVideo(for: video.key)) == video.data)
    }

    #expect(cachedFiles() == Set([videos[1].fileName, videos[2].fileName]))
    #expect(cachedByteCount() <= 25)
  }

  @Test func readingVideoMakesItMostRecentlyUsed() async throws {
    let videos = (1...3).map { TestVideo(index: $0, size: 10) }
    let store = makeStore(StubVideoNetwork(serving: videos), byteLimit: 25)

    _ = await store.localVideo(for: videos[0].key)
    _ = await store.localVideo(for: videos[1].key)
    #expect(try bytes(of: await store.localVideo(for: videos[0].key)) == videos[0].data)
    _ = await store.localVideo(for: videos[2].key)

    #expect(cachedFiles() == Set([videos[0].fileName, videos[2].fileName]))
    #expect(cachedByteCount() <= 25)
  }

  @Test func insertedVideoLargerThanLimitIsStillReturned() async throws {
    let small = TestVideo(index: 1, size: 5)
    let large = TestVideo(index: 2, size: 30)
    let store = makeStore(StubVideoNetwork(serving: [small, large]), byteLimit: 25)

    _ = await store.localVideo(for: small.key)
    let result = await store.localVideo(for: large.key)

    #expect(try bytes(of: result) == large.data)
    #expect(cachedFiles() == [large.fileName])
  }

  @Test func evictionFailureDoesNotFailLookup() async throws {
    let videos = (1...2).map { TestVideo(index: $0, size: 10) }
    // Each video alone exceeds the limit, so the insert below always tries to evict the stuck entry.
    let store = makeStore(StubVideoNetwork(serving: videos), byteLimit: 5)
    _ = await store.localVideo(for: videos[0].key)
    // Make the cached video undeletable: replace it with a directory whose child cannot be removed.
    let stuck = directory.appending(path: videos[0].fileName, directoryHint: .isDirectory)
    try FileManager.default.removeItem(at: stuck)
    try FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: false)
    try Data(count: 10).write(to: stuck.appending(path: "locked"))
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stuck.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stuck.path) }

    let result = await store.localVideo(for: videos[1].key)

    #expect(try bytes(of: result) == videos[1].data)
    #expect(cachedFiles() == Set([videos[0].fileName, videos[1].fileName]))
  }

  @Test func appBundleConfiguresProductionMediaHost() {
    #expect(CachedExerciseVideoStore.mediaBaseURL()?.absoluteString == "https://media.oneset.dev")
  }

  @Test func cachedVideosPrunesSupersededHashesAndReportsSizes() async {
    let kept = TestVideo(index: 1, size: 128)
    let superseded = TestVideo(index: 2, size: 64)
    let store = makeStore(StubVideoNetwork(serving: [kept, superseded]))

    _ = await store.localVideo(for: kept.key)
    _ = await store.localVideo(for: superseded.key)
    #expect(cachedFiles() == [kept.fileName, superseded.fileName])

    let snapshot = await store.cachedVideos(pruningHashesNotIn: [kept.hash])

    #expect(snapshot.byteLimit == CachedExerciseVideoStore.defaultByteLimit)
    #expect(snapshot.videos.count == 1)
    #expect(snapshot.videos.first?.contentHash == kept.hash)
    #expect(snapshot.videos.first?.byteCount == 128)
    #expect(cachedFiles() == [kept.fileName])
  }

  @Test func cachedVideosReturnsEmptyWhenDirectoryDoesNotExist() async {
    let missingDir = directory.appending(path: "does-not-exist", directoryHint: .isDirectory)
    let store = CachedExerciseVideoStore(baseURL: Self.baseURL, directory: missingDir, download: StubVideoNetwork(.offline).download)

    let snapshot = await store.cachedVideos(pruningHashesNotIn: [])

    #expect(snapshot.byteLimit == CachedExerciseVideoStore.defaultByteLimit)
    #expect(snapshot.videos.isEmpty)
  }

  @Test func removeCachedVideoDeletesFileAndIsIdempotent() async throws {
    let first = TestVideo(index: 1, size: 100)
    let second = TestVideo(index: 2, size: 200)
    let store = makeStore(StubVideoNetwork(serving: [first, second]))

    _ = await store.localVideo(for: first.key)
    _ = await store.localVideo(for: second.key)

    try await store.removeCachedVideo(contentHash: first.hash)
    #expect(cachedFiles() == [second.fileName])

    // Removing again succeeds without throwing.
    try await store.removeCachedVideo(contentHash: first.hash)
    #expect(cachedFiles() == [second.fileName])
  }

  @Test func removeCachedVideoCancelsInFlightDownloadWithoutCachingIt() async throws {
    let video = TestVideo(index: 1, size: 100)
    let store = makeStore(StubVideoNetwork(serving: [video], delay: .milliseconds(150)))

    let lookup = Task { await store.localVideo(for: video.key) }
    try await Task.sleep(for: .milliseconds(30))
    try await store.removeCachedVideo(contentHash: video.hash)

    #expect(await lookup.value == .unavailable)
    #expect(cachedFiles().isEmpty)
  }

  @Test func removeAllCachedVideosDeletesFilesAndCancelsInFlightDownloads() async throws {
    let first = TestVideo(index: 1, size: 100)
    let second = TestVideo(index: 2, size: 200)
    let store = makeStore(StubVideoNetwork(serving: [first, second]))

    _ = await store.localVideo(for: first.key)
    _ = await store.localVideo(for: second.key)
    #expect(cachedFiles().count == 2)

    try await store.removeAllCachedVideos()

    #expect(cachedFiles().isEmpty)
    #expect(cachedByteCount() == 0)
  }
}

/// A video with distinct bytes and its content-addressed key.
private struct TestVideo {
  let data: Data
  let hash: String

  init(index: Int, size: Int) {
    data = Data(repeating: UInt8(index), count: size)
    hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  var key: String { "exercise-videos/bear-crawl/\(hash).mp4" }
  var fileName: String { "\(hash).mp4" }
}

/// A clock that advances one second per reading, so last-used order never depends on timestamp resolution.
private final class TestClock: Sendable {
  private let readings = Mutex(0)

  func tick() -> Date {
    let reading = readings.withLock { value in
      value += 1
      return value
    }
    return Date(timeIntervalSinceReferenceDate: TimeInterval(reading))
  }
}

/// A stubbed media host that writes each reply to a temporary file, like `URLSession.download(for:)`.
private final class StubVideoNetwork: Sendable {
  enum Reply: Sendable {
    case body(Data, status: Int = 200)
    case offline
    case interrupted(partial: Data)
    /// Serves each video at its key, and 404 for any other path.
    case library([String: Data])
  }

  private struct State {
    var reply: Reply
    var requests: [URLRequest] = []
    var priorities: [ExerciseVideoDownloadPriority] = []
  }

  private let state: Mutex<State>
  private let delay: Duration

  init(_ reply: Reply, delay: Duration = .zero) {
    state = Mutex(State(reply: reply))
    self.delay = delay
  }

  convenience init(serving videos: [TestVideo], delay: Duration = .zero) {
    self.init(.library(Dictionary(uniqueKeysWithValues: videos.map { ($0.fileName, $0.data) })), delay: delay)
  }

  var requests: [URLRequest] { state.withLock { $0.requests } }
  /// The current URLSession priority of each download, in request order.
  var priorities: [Float] { state.withLock { $0.priorities.map(\.value) } }

  func download(_ request: URLRequest, priority: ExerciseVideoDownloadPriority) async throws -> (URL, URLResponse) {
    let reply = state.withLock { state in
      state.requests.append(request)
      state.priorities.append(priority)
      return state.reply
    }
    if delay > .zero { try await Task.sleep(for: delay) }
    let file = FileManager.default.temporaryDirectory.appending(path: "download-\(UUID().uuidString)")
    switch reply {
    case .offline:
      throw URLError(.notConnectedToInternet)
    case .interrupted(let partial):
      try partial.write(to: file)
      throw URLError(.networkConnectionLost)
    case .library(let videos):
      let data = request.url.flatMap { videos[$0.lastPathComponent] }
      try (data ?? Data()).write(to: file)
      return try Self.response(to: request, file: file, status: data == nil ? 404 : 200)
    case .body(let data, let status):
      try data.write(to: file)
      return try Self.response(to: request, file: file, status: status)
    }
  }

  private static func response(to request: URLRequest, file: URL, status: Int) throws -> (URL, URLResponse) {
    guard let url = request.url,
          let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
      throw URLError(.badURL)
    }
    return (file, response)
  }
}
