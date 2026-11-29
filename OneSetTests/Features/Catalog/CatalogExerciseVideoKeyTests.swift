import Foundation
import Testing
@testable import OneSet

private let hash = String(repeating: "a", count: 32) + String(repeating: "0123456789abcdef", count: 2)

struct CatalogExerciseVideoKeyTests {
  @Test
  func exerciseWithoutVideoKeyDecodesWithoutAnExerciseVideo() throws {
    let exercise = try decodeExercise(key: "cable-row", videoKey: nil).model()
    #expect(exercise.videoKey == nil)
  }

  @Test
  func wellFormedVideoKeyForTheSameExerciseIsKept() throws {
    let videoKey = "exercise-videos/cable-row/\(hash).mp4"
    let exercise = try decodeExercise(key: "cable-row", videoKey: videoKey).model(slotID: "slot-row")
    #expect(exercise.videoKey == videoKey)
  }

  @Test(arguments: [
    "",
    "videos/cable-row/\(hash).mp4",
    "/exercise-videos/cable-row/\(hash).mp4",
    "https://media.oneset.dev/exercise-videos/cable-row/\(hash).mp4",
    "exercise-videos/pec-deck/\(hash).mp4",
    "exercise-videos/cable-row/\(hash.uppercased()).mp4",
    "exercise-videos/cable-row/\(String(repeating: "g", count: 64)).mp4",
    "exercise-videos/cable-row/\(hash.dropFirst()).mp4",
    "exercise-videos/cable-row/\(hash)0.mp4",
    "exercise-videos/cable-row/\(hash).mov",
    "exercise-videos/cable-row/\(hash).mp4 ",
    "exercise-videos/cable-row/extra/\(hash).mp4"
  ])
  func malformedOrCrossedVideoKeyIsRejectedAsAnInvalidCatalog(videoKey: String) throws {
    let document = try decodeExercise(key: "cable-row", videoKey: videoKey)
    #expect(throws: ProgramCatalogServiceError.invalidResponse) {
      try document.model()
    }
  }

  private func decodeExercise(key: String, videoKey: String?) throws -> CatalogExerciseDocument {
    var fields: [String: Any] = [
      "key": key, "name": "Cable Row", "instructions": "Pull with control.",
      "stopping_guidance": "Stop when form changes.", "warmup_guidance": "Warm up.",
      "rest_seconds": 150, "default_reps": ["minimum": 8, "maximum": 12]
    ]
    if let videoKey { fields["video_key"] = videoKey }
    let data = try JSONSerialization.data(withJSONObject: fields)
    return try JSONDecoder.catalogDecoder.decode(CatalogExerciseDocument.self, from: data)
  }
}
