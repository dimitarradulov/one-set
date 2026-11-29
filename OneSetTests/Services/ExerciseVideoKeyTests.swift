import Foundation
import Testing
@testable import OneSet

struct ExerciseVideoKeyTests {
  private static let hash = String(repeating: "0123456789abcdef", count: 4)

  @Test func parsesTheExerciseKeyAndContentHash() throws {
    let key = try #require(ExerciseVideoKey("exercise-videos/hack-squat-machine/\(Self.hash).mp4"))
    #expect(key.exerciseKey == "hack-squat-machine")
    #expect(key.contentHash == Self.hash)
    #expect(key.path == "exercise-videos/hack-squat-machine/\(Self.hash).mp4")
  }

  @Test func buildsThePathFromItsParts() {
    let key = ExerciseVideoKey(exerciseKey: "leg-press", contentHash: Self.hash)
    #expect(key?.path == "exercise-videos/leg-press/\(Self.hash).mp4")
  }

  @Test(arguments: [
    "exercise-videos/leg-press/\(String(repeating: "A", count: 64)).mp4",
    "exercise-videos/Leg Press/\(String(repeating: "0", count: 64)).mp4",
    "exercise-videos//\(String(repeating: "0", count: 64)).mp4",
    "exercise-videos/leg-press/\(String(repeating: "0", count: 63)).mp4",
    "exercise-videos/leg-press/extra/\(String(repeating: "0", count: 64)).mp4",
    "videos/leg-press/\(String(repeating: "0", count: 64)).mp4"
  ])
  func rejectsMalformedKeys(path: String) {
    #expect(ExerciseVideoKey(path) == nil)
  }

  @Test func rejectsMalformedParts() {
    #expect(ExerciseVideoKey(exerciseKey: "Leg Press", contentHash: Self.hash) == nil)
    #expect(ExerciseVideoKey(exerciseKey: "leg-press", contentHash: "abc") == nil)
  }

  @Test func contentHashIsTheLowercaseSHA256OfTheFile() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
    try Data("abc".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }

    #expect(try ExerciseVideoKey.contentHash(ofFileAt: file)
      == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }
}
