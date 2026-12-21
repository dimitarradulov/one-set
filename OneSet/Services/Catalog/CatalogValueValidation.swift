import Foundation

enum CatalogValueValidation {
  static func isStableKey(_ value: String) -> Bool {
    !value.isEmpty && value.range(of: #"^[a-z0-9][a-z0-9_-]*$"#, options: .regularExpression) != nil
  }

  /// ADR 0003: a well-formed exercise video key that names the same exercise.
  static func isExerciseVideoKey(_ value: String, forExercise exerciseKey: String) -> Bool {
    ExerciseVideoKey(value)?.exerciseKey == exerciseKey
  }

  /// A well-formed exercise thumbnail key that names the same exercise.
  static func isExerciseThumbnailKey(_ value: String, forExercise exerciseKey: String) -> Bool {
    ExerciseThumbnailKey(value)?.exerciseKey == exerciseKey
  }

  static func isValidRepRange(minimum: Int, maximum: Int) -> Bool {
    minimum > 0 && maximum >= minimum && maximum <= 100
  }
}
