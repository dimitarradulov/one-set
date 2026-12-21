import Foundation
import Testing
@testable import OneSet

private let hash = String(repeating: "b", count: 32) + String(repeating: "0123456789abcdef", count: 2)

struct CatalogExerciseThumbnailKeyTests {
  @Test
  func exerciseWithoutThumbnailKeyDecodesWithoutAThumbnail() throws {
    let exercise = try decodeExercise(thumbnailKey: nil).model()
    #expect(exercise.thumbnailKey == nil)
  }

  @Test
  func wellFormedThumbnailKeyForTheSameExerciseIsKeptThroughReplacementOptions() throws {
    let thumbnailKey = "exercise-thumbnails/cable-row/\(hash).jpg"
    let exercise = try decodeExercise(thumbnailKey: thumbnailKey).model(slotID: "slot-row")
    #expect(exercise.thumbnailKey == thumbnailKey)
    #expect(exercise.replacementOption(authoredScope: nil).thumbnailKey == thumbnailKey)
    #expect(exercise.replacingVideoKey(nil).thumbnailKey == thumbnailKey)
  }

  @Test(arguments: [
    "",
    "exercise-videos/cable-row/\(hash).jpg",
    "exercise-thumbnails/pec-deck/\(hash).jpg",
    "exercise-thumbnails/cable-row/\(hash.uppercased()).jpg",
    "exercise-thumbnails/cable-row/\(hash.dropFirst()).jpg",
    "exercise-thumbnails/cable-row/\(hash).png",
    "https://media.oneset.dev/exercise-thumbnails/cable-row/\(hash).jpg",
    "exercise-thumbnails/cable-row/extra/\(hash).jpg"
  ])
  func malformedOrCrossedThumbnailKeyIsRejectedAsAnInvalidCatalog(thumbnailKey: String) throws {
    let document = try decodeExercise(thumbnailKey: thumbnailKey)
    #expect(throws: ProgramCatalogServiceError.invalidResponse) {
      try document.model()
    }
  }

  private func decodeExercise(thumbnailKey: String?) throws -> CatalogExerciseDocument {
    var fields: [String: Any] = [
      "key": "cable-row", "name": "Cable Row", "instructions": "Pull with control.",
      "stopping_guidance": "Stop when form changes.", "warmup_guidance": "Warm up.",
      "rest_seconds": 150, "default_reps": ["minimum": 8, "maximum": 12]
    ]
    if let thumbnailKey { fields["thumbnail_key"] = thumbnailKey }
    let data = try JSONSerialization.data(withJSONObject: fields)
    return try JSONDecoder.catalogDecoder.decode(CatalogExerciseDocument.self, from: data)
  }
}
