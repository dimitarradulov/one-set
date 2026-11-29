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

  private func makeStore(_ network: StubVideoNetwork) -> CachedExerciseVideoStore {
    CachedExerciseVideoStore(baseURL: Self.baseURL, directory: directory, download: network.download)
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

  @Test func appBundleConfiguresProductionMediaHost() {
    #expect(CachedExerciseVideoStore.mediaBaseURL()?.absoluteString == "https://media.oneset.dev")
  }
}

/// A stubbed media host that writes each reply to a temporary file, like `URLSession.download(for:)`.
private final class StubVideoNetwork: Sendable {
  enum Reply: Sendable {
    case body(Data, status: Int = 200)
    case offline
    case interrupted(partial: Data)
  }

  private let state: Mutex<(reply: Reply, requests: [URLRequest])>
  private let delay: Duration

  init(_ reply: Reply, delay: Duration = .zero) {
    state = Mutex((reply, []))
    self.delay = delay
  }

  var requests: [URLRequest] { state.withLock { $0.requests } }

  func download(_ request: URLRequest) async throws -> (URL, URLResponse) {
    let reply = state.withLock { state in
      state.requests.append(request)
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
    case .body(let data, let status):
      try data.write(to: file)
      guard let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
        throw URLError(.badURL)
      }
      return (file, response)
    }
  }
}
