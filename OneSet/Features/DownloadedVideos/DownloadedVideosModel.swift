import Foundation
import Observation

struct DownloadedVideoReference: Equatable, Sendable {
  let name: String
  let thumbnailKey: String?
  let videoKey: String?
}

struct DownloadedVideoItem: Identifiable, Equatable, Sendable {
  let contentHash: String
  let exerciseName: String
  let thumbnailKey: String?
  let byteCount: Int

  var id: String { contentHash }

  var formattedSize: String {
    DownloadedVideosModel.formatByteCount(byteCount)
  }
}

@MainActor
@Observable
final class DownloadedVideosModel {
  private(set) var items: [DownloadedVideoItem] = []
  private(set) var totalBytes: Int = 0
  private(set) var byteLimit: Int = CachedExerciseVideoStore.defaultByteLimit
  private(set) var isLoaded = false
  private(set) var isRemovingAll = false
  var removalErrorPresented = false
  private(set) var removalErrorMessage = ""

  @ObservationIgnored private let store: (any ExerciseVideoStore)?
  @ObservationIgnored private let referencesProvider: @MainActor () -> [DownloadedVideoReference]

  init(
    store: (any ExerciseVideoStore)?,
    referencesProvider: @escaping @MainActor () -> [DownloadedVideoReference]
  ) {
    self.store = store
    self.referencesProvider = referencesProvider
  }

  var formattedTotalSpace: String {
    totalBytes == 0 ? "0 MB" : Self.formatByteCount(totalBytes)
  }

  var formattedByteLimit: String {
    Self.formatByteCount(byteLimit)
  }

  var usageFraction: Double {
    guard byteLimit > 0 else { return 0 }
    return min(max(Double(totalBytes) / Double(byteLimit), 0), 1)
  }

  var videoCountLabel: String {
    "\(items.count) \(items.count == 1 ? "video" : "videos")"
  }

  func load() async {
    guard let store else {
      items = []
      totalBytes = 0
      isLoaded = true
      return
    }

    var referencesByHash: [String: DownloadedVideoReference] = [:]
    for reference in referencesProvider() {
      guard let videoKey = reference.videoKey, let parsed = ExerciseVideoKey(videoKey) else { continue }
      if referencesByHash[parsed.contentHash] == nil {
        referencesByHash[parsed.contentHash] = reference
      }
    }

    let snapshot = await store.cachedVideos(pruningHashesNotIn: Set(referencesByHash.keys))
    let mapped = snapshot.videos.compactMap { video -> DownloadedVideoItem? in
      guard let reference = referencesByHash[video.contentHash] else { return nil }
      return DownloadedVideoItem(
        contentHash: video.contentHash,
        exerciseName: reference.name,
        thumbnailKey: reference.thumbnailKey,
        byteCount: video.byteCount
      )
    }
    .sorted { lhs, rhs in
      if lhs.byteCount != rhs.byteCount { return lhs.byteCount > rhs.byteCount }
      let nameOrder = lhs.exerciseName.localizedCaseInsensitiveCompare(rhs.exerciseName)
      if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
      return lhs.contentHash < rhs.contentHash
    }

    items = mapped
    totalBytes = mapped.reduce(0) { $0 + $1.byteCount }
    byteLimit = snapshot.byteLimit
    isLoaded = true
  }

  func remove(_ item: DownloadedVideoItem) async {
    guard let store else { return }
    do {
      try await store.removeCachedVideo(contentHash: item.contentHash)
    } catch {
      removalErrorMessage = error.localizedDescription
      removalErrorPresented = true
    }
    await load()
  }

  func removeAll() async {
    guard let store, !isRemovingAll else { return }
    isRemovingAll = true
    defer { isRemovingAll = false }
    do {
      try await store.removeAllCachedVideos()
    } catch {
      removalErrorMessage = error.localizedDescription
      removalErrorPresented = true
    }
    await load()
  }

  /// Uses binary units so the 200 * 1024 * 1024 byte LRU limit formats cleanly as "200 MB".
  nonisolated static func formatByteCount(_ byteCount: Int) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .binary
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
    formatter.isAdaptive = true
    formatter.includesUnit = true
    return formatter.string(fromByteCount: Int64(max(byteCount, 0)))
  }
}
