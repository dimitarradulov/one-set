import CryptoKit
import Foundation
import UIKit

/// Supplies exercise thumbnails. A missing or failed thumbnail is nil, and the caller shows a placeholder.
protocol ExerciseThumbnailStore: Sendable {
  /// The thumbnail when it is already on this device. Never reaches the network.
  func cachedThumbnail(for thumbnailKey: String) async -> UIImage?

  /// The cached thumbnail, or one downloaded now. Cancelling the caller abandons the download as soon
  /// as nobody else is waiting for it, so a row that scrolls away stops loading its image.
  func thumbnail(for thumbnailKey: String) async -> UIImage?
}

/// Keeps exercise thumbnails in a Caches directory, named by the SHA-256 in their content-addressed key.
///
/// A miss downloads the JPEG from the media host and saves it only when its SHA-256 matches the key,
/// so a cached file is always the published image. Keys are immutable, so a cached file never goes
/// stale. Concurrent requests for the same key share one download, which is cancelled when its last
/// caller is. Images are decoded off the main thread, and only recently shown ones stay in memory.
/// The whole library is a few megabytes on disk, so the directory is not bounded beyond what iOS
/// reclaims from Caches.
actor CachedExerciseThumbnailStore: ExerciseThumbnailStore {
  typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

  /// Decoded images kept in memory: a few screens' worth, about 400 KB each.
  static let memoryByteLimit = 24 * 1024 * 1024

  private let baseURL: URL?
  private let directory: URL
  private let fetch: Fetch
  private let images = NSCache<NSString, UIImage>()
  private var downloads: [String: (task: Task<UIImage?, Never>, waiters: Set<UUID>)] = [:]

  init(
    baseURL: URL?,
    directory: URL,
    memoryByteLimit: Int = CachedExerciseThumbnailStore.memoryByteLimit,
    fetch: @escaping Fetch = { try await URLSession.shared.data(for: $0) }
  ) {
    self.baseURL = baseURL
    self.directory = directory
    self.fetch = fetch
    images.totalCostLimit = memoryByteLimit
  }

  func cachedThumbnail(for thumbnailKey: String) async -> UIImage? {
    guard let key = ExerciseThumbnailKey(thumbnailKey) else { return nil }
    return await cached(key)
  }

  func thumbnail(for thumbnailKey: String) async -> UIImage? {
    guard let key = ExerciseThumbnailKey(thumbnailKey) else { return nil }
    if let image = await cached(key) { return image }
    guard let baseURL, !Task.isCancelled else { return nil }

    let hash = key.contentHash
    if downloads[hash] == nil {
      downloads[hash] = (download(from: baseURL.appending(path: key.path), hash: hash), [])
    }
    let waiter = UUID()
    downloads[hash]?.waiters.insert(waiter)
    guard let task = downloads[hash]?.task else { return nil }
    let image = await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      Task { await self.leave(hash, waiter: waiter) }
    }
    leave(hash, waiter: waiter)
    if let image { remember(image, hash: hash) }
    return image
  }

  /// How many callers are waiting on the download for a key. Lets tests wait for a caller to join or leave.
  func downloadWaiterCount(for thumbnailKey: String) -> Int {
    guard let key = ExerciseThumbnailKey(thumbnailKey) else { return 0 }
    return downloads[key.contentHash]?.waiters.count ?? 0
  }

  /// Stops waiting for a download, and cancels it once nobody is waiting.
  private func leave(_ hash: String, waiter: UUID) {
    guard var entry = downloads[hash], entry.waiters.remove(waiter) != nil else { return }
    if entry.waiters.isEmpty {
      entry.task.cancel()
      downloads[hash] = nil
    } else {
      downloads[hash] = entry
    }
  }

  private func download(from url: URL, hash: String) -> Task<UIImage?, Never> {
    let fetch = self.fetch
    let file = self.file(for: hash)
    let directory = self.directory
    return Task {
      guard let (data, response) = try? await fetch(URLRequest(url: url)), !Task.isCancelled,
            (response as? HTTPURLResponse)?.statusCode == 200,
            Self.sha256(of: data) == hash,
            let image = await Self.decoded(data), !Task.isCancelled else { return nil }
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try? data.write(to: file, options: .atomic)
      return image
    }
  }

  private func cached(_ key: ExerciseThumbnailKey) async -> UIImage? {
    if let image = images.object(forKey: key.contentHash as NSString) { return image }
    guard let data = try? Data(contentsOf: file(for: key.contentHash)),
          let image = await Self.decoded(data) else { return nil }
    remember(image, hash: key.contentHash)
    return image
  }

  private func remember(_ image: UIImage, hash: String) {
    let pixels = image.size.width * image.scale * image.size.height * image.scale
    images.setObject(image, forKey: hash as NSString, cost: Int(pixels) * 4)
  }

  private func file(for hash: String) -> URL {
    directory.appending(path: "\(hash).jpg")
  }

  /// Decodes the JPEG now, off the main thread, so drawing it while scrolling does no decoding work.
  private static func decoded(_ data: Data) async -> UIImage? {
    guard let image = UIImage(data: data) else { return nil }
    return await image.byPreparingForDisplay() ?? image
  }

  private static func sha256(of data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
