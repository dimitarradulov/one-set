import Foundation

enum CatalogValueValidation {
  static func isStableKey(_ value: String) -> Bool {
    !value.isEmpty && value.range(of: #"^[a-z0-9][a-z0-9_-]*$"#, options: .regularExpression) != nil
  }

  /// ADR 0003: `exercise-videos/<the same exercise's key>/<64 lowercase hex>.mp4`.
  static func isExerciseVideoKey(_ value: String, forExercise exerciseKey: String) -> Bool {
    guard isStableKey(exerciseKey) else { return false }
    let prefix = "exercise-videos/\(exerciseKey)/"
    let suffix = ".mp4"
    guard value.hasPrefix(prefix), value.hasSuffix(suffix) else { return false }
    let hash = value.utf8.dropFirst(prefix.utf8.count).dropLast(suffix.utf8.count)
    return hash.count == 64 && hash.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
  }

  static func isValidRepRange(minimum: Int, maximum: Int) -> Bool {
    minimum > 0 && maximum >= minimum && maximum <= 100
  }
}
