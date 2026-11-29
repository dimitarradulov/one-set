import Foundation
import Testing
@testable import OneSet

@MainActor
struct ExerciseVideoIsolationTests {
  private static let videoKey = "exercise-videos/hack-squat-machine/\(String(repeating: "a", count: 64)).mp4"

  @Test(arguments: [
    (["--ui-exercise-detail"], [String: String]()),
    (["--ui-exercise-history"], [:]),
    ([], ["ONESET_UI_TEST_ID": UUID().uuidString])
  ])
  func uiTestAndRouteLaunchesUseOfflineVideos(arguments: [String], environment: [String: String]) {
    #expect(AppDependencies.usesOfflineExerciseVideos(arguments: arguments, environment: environment))
  }

  @Test
  func ordinaryLaunchUsesLiveVideos() {
    #expect(!AppDependencies.usesOfflineExerciseVideos(arguments: ["-AppleLanguages", "(en)"], environment: [:]))
  }

  @Test(arguments: [false, true])
  func uiTestDependenciesReportUnseededVideosUnavailable(development: Bool) async {
    let id = UUID().uuidString
    let environment = ["ONESET_UI_TEST_ID": id]
    let storage = AppStorage(environment: environment)
    defer {
      try? FileManager.default.removeItem(at: storage.directory)
      try? FileManager.default.removeItem(at: storage.exerciseVideoDirectory)
      storage.authenticationDefaults.removePersistentDomain(forName: "oneset.ui-tests.\(id)")
    }
    let dependencies: AppDependencies = development
      ? .development(environment: environment)
      : .live(arguments: ["--ui-exercise-detail"], environment: environment)

    #expect(await dependencies.exerciseVideos.localVideo(for: Self.videoKey) == .unavailable)
  }
}
