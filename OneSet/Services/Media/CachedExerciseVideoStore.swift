import Foundation
import os

/// Keeps exercise videos in a Caches directory, named by the SHA-256 in their content-addressed key.
///
/// A miss downloads to a partial file, verifies its SHA-256 against the key, and renames it into
/// the cache only on a match, so a file under its final name is always complete and verified.
/// Concurrent requests for the same key share one download.
///
/// Storage stays bounded: each successful read refreshes the file's last-used time, and each insert
/// evicts the least recently used files until the total fits `byteLimit`. The file being returned is
/// never evicted, and eviction problems never change the result of a lookup.
actor CachedExerciseVideoStore: ExerciseVideoStore {
  /// Downloads a request to a temporary file, like `URLSession.download(for:delegate:)`, at the given
  /// priority. The priority can rise while the download runs.
  typealias Download = @Sendable (URLRequest, ExerciseVideoDownloadPriority) async throws -> (URL, URLResponse)

  /// The production storage bound for cached exercise videos: 200 MB.
  static let defaultByteLimit = 200 * 1024 * 1024

  private let baseURL: URL?
  private let directory: URL
  private let byteLimit: Int
  private let now: @Sendable () -> Date
  private let download: Download
  private struct InFlightDownload {
    let id: UUID
    let task: Task<ExerciseVideoAvailability, Never>
    let priority: ExerciseVideoDownloadPriority
  }
  private var downloads: [String: InFlightDownload] = [:]

  init(
    baseURL: URL?,
    directory: URL,
    byteLimit: Int = CachedExerciseVideoStore.defaultByteLimit,
    now: @escaping @Sendable () -> Date = Date.init,
    download: @escaping Download = CachedExerciseVideoStore.liveDownload
  ) {
    self.baseURL = baseURL
    self.directory = directory
    self.byteLimit = byteLimit
    self.now = now
    self.download = download
    // A partial file left by an earlier run can never become ready, so discard it.
    try? FileManager.default.removeItem(at: Self.partialDirectory(in: directory))
  }

  func localVideo(for videoKey: String) async -> ExerciseVideoAvailability {
    await localVideo(for: videoKey, priority: URLSessionTask.defaultPriority)
  }

  /// Looks up a video, downloading a miss at `priority`. Joining a download in flight raises it to
  /// `priority` when that is higher, so a prefetch never slows a lookup that shares its download.
  private func localVideo(for videoKey: String, priority: Float) async -> ExerciseVideoAvailability {
    guard let key = ExerciseVideoKey(videoKey), let baseURL else { return .unavailable }
    let hash = key.contentHash
    let destination = Self.cachedFile(hash: hash, in: directory)
    if FileManager.default.fileExists(atPath: destination.path) {
      markUsed(destination)
      return .ready(destination)
    }
    if let inFlight = downloads[hash] {
      inFlight.priority.raise(to: priority)
      return await inFlight.task.value
    }

    var request = URLRequest(url: baseURL.appending(path: key.path))
    request.cachePolicy = .reloadIgnoringLocalCacheData
    let downloadID = UUID()
    let downloadPriority = ExerciseVideoDownloadPriority(priority)
    let task = Task { [download] in
      await Self.fetch(request, priority: downloadPriority, hash: hash, into: destination, using: download)
    }
    downloads[hash] = InFlightDownload(id: downloadID, task: task, priority: downloadPriority)
    let result = await task.value
    guard downloads[hash]?.id == downloadID else {
      return .unavailable
    }
    downloads[hash] = nil
    if case .ready(let inserted) = result {
      markUsed(inserted)
      evictLeastRecentlyUsed(keeping: inserted)
    }
    return result
  }

  // MARK: - Least-recently-used eviction

  /// Records a read by setting the file's modification date, which eviction treats as its last-used time.
  private func markUsed(_ file: URL) {
    do {
      try FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
    } catch {
      Self.logger.error("Could not refresh exercise video last-used time: \(error.localizedDescription)")
    }
  }

  /// Deletes the least recently used cached videos, other than `kept`, until the total fits the limit.
  private func evictLeastRecentlyUsed(keeping kept: URL) {
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
    let contents: [URL]
    do {
      contents = try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
      )
    } catch {
      Self.logger.error("Could not list cached exercise videos: \(error.localizedDescription)")
      return
    }
    let videos = contents.filter { $0.pathExtension == "mp4" }.map { file in
      let values = try? file.resourceValues(forKeys: keys)
      return (file: file, size: values?.fileSize ?? 0, lastUsed: values?.contentModificationDate ?? .distantPast)
    }
    var total = videos.reduce(0) { $0 + $1.size }
    let keptName = kept.lastPathComponent
    let candidates = videos
      .filter { $0.file.lastPathComponent != keptName }
      .sorted { $0.lastUsed < $1.lastUsed }
    for candidate in candidates where total > byteLimit {
      do {
        try FileManager.default.removeItem(at: candidate.file)
        total -= candidate.size
      } catch {
        Self.logger.error("Could not evict an exercise video: \(error.localizedDescription)")
      }
    }
  }

  // MARK: - Download and verification (runs off the actor)

  private static func fetch(
    _ request: URLRequest, priority: ExerciseVideoDownloadPriority, hash: String, into destination: URL,
    using download: Download
  ) async -> ExerciseVideoAvailability {
    let fileManager = FileManager.default
    let partial = partialDirectory(in: destination.deletingLastPathComponent()).appending(path: "\(UUID().uuidString).mp4")
    defer { try? fileManager.removeItem(at: partial) }
    do {
      let (temporary, response) = try await download(request, priority)
      defer { try? fileManager.removeItem(at: temporary) }
      guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
        logger.error("Exercise video download failed with an unexpected response")
        return .unavailable
      }
      try fileManager.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
      try fileManager.moveItem(at: temporary, to: partial)
      guard try ExerciseVideoKey.contentHash(ofFileAt: partial) == hash else {
        logger.error("Exercise video \(hash, privacy: .public) failed its SHA-256 check")
        return .unavailable
      }
      guard !Task.isCancelled else { return .unavailable }
      if !fileManager.fileExists(atPath: destination.path) {
        // Same-volume rename: the cached name only ever refers to a complete, verified file.
        try fileManager.moveItem(at: partial, to: destination)
      }
      return .ready(destination)
    } catch {
      logger.error("Exercise video \(hash, privacy: .public) is unavailable: \(error.localizedDescription)")
      return .unavailable
    }
  }

  // MARK: - Layout

  private static func cachedFile(hash: String, in directory: URL) -> URL {
    directory.appending(path: "\(hash).mp4")
  }

  private static func partialDirectory(in directory: URL) -> URL {
    directory.appending(path: "Partial", directoryHint: .isDirectory)
  }

  private static let logger = Logger(subsystem: "com.oneset.OneSet", category: "ExerciseVideos")
}

// MARK: - Storage inspection and removal

extension CachedExerciseVideoStore {
  func cachedVideos(pruningHashesNotIn keptHashes: Set<String>) async -> ExerciseVideoStorageSnapshot {
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
    let contents: [URL]
    do {
      contents = try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
      )
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return ExerciseVideoStorageSnapshot(byteLimit: byteLimit, videos: [])
    } catch {
      Self.logger.error("Could not list cached exercise videos: \(error.localizedDescription)")
      return ExerciseVideoStorageSnapshot(byteLimit: byteLimit, videos: [])
    }

    var remaining: [CachedExerciseVideo] = []
    for file in contents where file.pathExtension == "mp4" {
      let hash = file.deletingPathExtension().lastPathComponent
      if !keptHashes.contains(hash), downloads[hash] == nil {
        do {
          try FileManager.default.removeItem(at: file)
        } catch {
          Self.logger.error("Could not prune superseded exercise video \(hash, privacy: .public): \(error.localizedDescription)")
          let values = try? file.resourceValues(forKeys: keys)
          remaining.append(CachedExerciseVideo(
            contentHash: hash,
            byteCount: values?.fileSize ?? 0,
            lastUsed: values?.contentModificationDate ?? .distantPast
          ))
        }
        continue
      }
      let values = try? file.resourceValues(forKeys: keys)
      remaining.append(CachedExerciseVideo(
        contentHash: hash,
        byteCount: values?.fileSize ?? 0,
        lastUsed: values?.contentModificationDate ?? .distantPast
      ))
    }
    return ExerciseVideoStorageSnapshot(byteLimit: byteLimit, videos: remaining)
  }

  func removeCachedVideo(contentHash: String) async throws {
    downloads.removeValue(forKey: contentHash)?.task.cancel()
    try Self.removeFileIfPresent(Self.cachedFile(hash: contentHash, in: directory))
  }

  func removeAllCachedVideos() async throws {
    let inFlight = downloads.values.map(\.task)
    downloads.removeAll()
    for task in inFlight {
      task.cancel()
    }
    try? FileManager.default.removeItem(at: Self.partialDirectory(in: directory))

    let contents: [URL]
    do {
      contents = try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
      )
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return
    }

    var firstError: (any Error)?
    for file in contents where file.pathExtension == "mp4" {
      do {
        try Self.removeFileIfPresent(file)
      } catch {
        if firstError == nil { firstError = error }
      }
    }
    if let firstError {
      throw firstError
    }
  }

  private static func removeFileIfPresent(_ url: URL) throws {
    do {
      try FileManager.default.removeItem(at: url)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      return
    }
  }
}

// MARK: - Prefetch

extension CachedExerciseVideoStore {
  /// Fetches one video at a time at low task and `URLSession` priority, so a workout's prefetch stays
  /// gentle on cellular data. Failures are already logged by the download path and leave the key
  /// unavailable until a later lookup.
  @discardableResult
  nonisolated func prefetch(_ videoKeys: [String?]) -> Task<Void, Never> {
    var seen = Set<String>()
    let keys = videoKeys.compactMap { $0 }.filter { seen.insert($0).inserted }
    return Task(priority: .low) {
      for key in keys {
        _ = await localVideo(for: key, priority: URLSessionTask.lowPriority)
      }
    }
  }
}

// MARK: - Live configuration

extension CachedExerciseVideoStore {
  /// Video downloads never use `URLCache`: the store's verified files are the only cache.
  static let liveSession: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.waitsForConnectivity = false
    return URLSession(configuration: configuration)
  }()

  static let liveDownload: Download = { request, priority in
    try await liveSession.download(for: request, delegate: priority)
  }

  /// The HTTPS media host from the `OneSetMediaBaseURL` Info.plist value, or nil when it is not configured.
  static func mediaBaseURL(
    configured: String? = Bundle.main.object(forInfoDictionaryKey: "OneSetMediaBaseURL") as? String
  ) -> URL? {
    guard let configured, let url = URL(string: configured), url.scheme == "https", url.host() != nil else {
      return nil
    }
    return url
  }

  /// The live store under the app's Caches directory.
  static func live(directory: URL) -> CachedExerciseVideoStore {
    CachedExerciseVideoStore(baseURL: mediaBaseURL(), directory: directory)
  }
}
