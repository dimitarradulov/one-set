import CryptoKit
import Foundation

/// ADR 0003: the content-addressed key of an exercise video,
/// `exercise-videos/<exercise key>/<64 lowercase hex SHA-256>.mp4`.
struct ExerciseVideoKey: Hashable, Sendable {
  let exerciseKey: String
  /// The lowercase hex SHA-256 of the video file.
  let contentHash: String

  /// The key as stored in the catalog and used as the object path under the media host.
  var path: String { "exercise-videos/\(exerciseKey)/\(contentHash).mp4" }

  init?(exerciseKey: String, contentHash: String) {
    guard CatalogValueValidation.isStableKey(exerciseKey), Self.isContentHash(contentHash) else { return nil }
    self.exerciseKey = exerciseKey
    self.contentHash = contentHash
  }

  /// Parses a catalog `video_key`, or returns nil when it is malformed.
  init?(_ path: String) {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "exercise-videos", parts[2].hasSuffix(".mp4") else { return nil }
    self.init(exerciseKey: String(parts[1]), contentHash: String(parts[2].dropLast(".mp4".count)))
  }

  /// The lowercase hex SHA-256 of a file, read in chunks so a large video is never fully in memory.
  static func contentHash(ofFileAt file: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private static func isContentHash(_ value: String) -> Bool {
    value.utf8.count == 64 && value.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
  }
}
