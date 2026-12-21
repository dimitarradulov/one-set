import Foundation

/// The content-addressed key of an exercise thumbnail,
/// `exercise-thumbnails/<exercise key>/<64 lowercase hex SHA-256>.jpg`, stored like videos (ADR 0003).
struct ExerciseThumbnailKey: Hashable, Sendable {
  let exerciseKey: String
  /// The lowercase hex SHA-256 of the JPEG file.
  let contentHash: String

  /// The key as stored in the catalog and used as the object path under the media host.
  var path: String { "exercise-thumbnails/\(exerciseKey)/\(contentHash).jpg" }

  /// Parses a catalog `thumbnail_key`, or returns nil when it is malformed.
  init?(_ path: String) {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "exercise-thumbnails", parts[2].hasSuffix(".jpg") else { return nil }
    let exerciseKey = String(parts[1])
    let contentHash = String(parts[2].dropLast(".jpg".count))
    guard CatalogValueValidation.isStableKey(exerciseKey),
          contentHash.utf8.count == 64,
          contentHash.utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }) else { return nil }
    self.exerciseKey = exerciseKey
    self.contentHash = contentHash
  }
}
