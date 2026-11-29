import Foundation
import GRDB
import Synchronization
import Testing
@testable import OneSet

@MainActor
struct WorkoutVideoPrefetchTests {
  private nonisolated static let programID = "machine-full-body"
  private static let workoutID = "machine-full-body-workout-a"
  private static let hackSquatSlot = "machine-full-body-workout-a-hack-squat-machine"
  private static let chestPressSlot = "machine-full-body-workout-a-machine-chest-press"
  /// An exercise the catalog gives no exercise video.
  private static let exerciseWithoutVideo = "seated-leg-curl"

  private struct Harness {
    let model: OnboardingModel
    let videos: RecordingVideoStore
    let workout: WorkoutTemplate
    let directory: URL
  }

  private static func videoKey(for exerciseKey: String) -> String? {
    exerciseKey == exerciseWithoutVideo
      ? nil : "exercise-videos/\(exerciseKey)/\(String(repeating: "0", count: 64)).mp4"
  }

  /// The bundled catalog, with an exercise video for every exercise except `exerciseWithoutVideo`.
  private static func catalogWithVideos() -> ProgramCatalog {
    func withVideo(_ exercise: WorkoutExercise) -> WorkoutExercise {
      WorkoutExercise(id: exercise.id, exerciseKey: exercise.exerciseKey, name: exercise.name,
        repTarget: exercise.repTarget, instructions: exercise.instructions,
        stoppingGuidance: exercise.stoppingGuidance, warmupGuidance: exercise.warmupGuidance,
        restSeconds: exercise.restSeconds, defaultRepTarget: exercise.defaultRepTarget,
        videoKey: videoKey(for: exercise.exerciseKey))
    }
    let bundled = ProgramCatalog.bundled
    let programs = bundled.programs.map { program in
      TrainingProgram(id: program.id, name: program.name, format: program.format, emphasis: program.emphasis,
        workouts: program.workouts.map { workout in
          WorkoutTemplate(id: workout.id, name: workout.name, banner: workout.banner,
            weekParity: workout.weekParity, exercises: workout.exercises.map(withVideo),
            supersets: workout.supersets)
        },
        recommendedWeeks: program.recommendedWeeks, isOffered: program.isOffered)
    }
    return ProgramCatalog(programs: programs, bundledExercises: bundled.exerciseLibrary.values.map(withVideo))
  }

  private func harness(rememberedExercises: [String: String] = [:]) async throws -> Harness {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let databaseURL = directory.appending(path: "workouts.sqlite")
    let repository = try WorkoutRepository(databaseURL: databaseURL)
    if !rememberedExercises.isEmpty {
      try await DatabaseQueue(path: databaseURL.path).write { database in
        for (slotID, exerciseKey) in rememberedExercises {
          try database.execute(sql: """
            INSERT INTO remembered_workout_exercises (account_id, program_id, slot_id, exercise_key)
            VALUES (?, ?, ?, ?)
            """, arguments: ["preview-user", Self.programID, slotID, exerciseKey])
        }
      }
    }
    let catalog = Self.catalogWithVideos()
    let setup = AccountSetup(preferredUnit: .kilograms, trainingDays: 3, programID: Self.programID,
      cycleID: UUID())
    let model = OnboardingModel(catalog: catalog, setupService: PrefetchSetupStub(setup: setup),
      workoutRepository: repository)
    let videos = RecordingVideoStore()
    model.exerciseVideos = videos
    await model.resolveAccountSetup(
      using: AuthenticationModel(service: PreviewAuthenticationService(startsSignedIn: true)))
    let workout = try #require(catalog.program(id: Self.programID)?.workouts.first { $0.id == Self.workoutID })
    return Harness(model: model, videos: videos, workout: workout, directory: directory)
  }

  private func templateKeys(_ ctx: Harness, replacing replacements: [String: String] = [:]) -> [String?] {
    ctx.workout.exercises.map { Self.videoKey(for: replacements[$0.id] ?? $0.exerciseKey) }
  }

  private func start(_ ctx: Harness) async {
    await ctx.model.startWorkout(programID: Self.programID, workoutID: Self.workoutID, accountID: "preview-user")
  }

  @Test func openingAWorkoutPreviewPrefetchesItsExerciseVideosOnce() async throws {
    let ctx = try await harness()
    defer { try? FileManager.default.removeItem(at: ctx.directory) }
    #expect(ctx.videos.requests.isEmpty)

    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)
    let exerciseID = try #require(ctx.workout.exercises.first?.id)
    ctx.model.programPath.append(.exerciseDetail(programID: Self.programID, workoutID: Self.workoutID,
      exerciseID: exerciseID))
    ctx.model.programPath.removeLast()

    #expect(ctx.videos.requests == [templateKeys(ctx)])
    #expect(ctx.videos.requests.first?.contains(nil) == true)
  }

  @Test func reopeningAWorkoutPreviewPrefetchesAgain() async throws {
    let ctx = try await harness()
    defer { try? FileManager.default.removeItem(at: ctx.directory) }

    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)
    ctx.model.programPath.removeLast()
    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)

    #expect(ctx.videos.requests == [templateKeys(ctx), templateKeys(ctx)])
  }

  @Test func openingTheRecordingScreenPrefetchesRememberedReplacements() async throws {
    let ctx = try await harness(rememberedExercises: [Self.hackSquatSlot: "leg-press"])
    defer { try? FileManager.default.removeItem(at: ctx.directory) }
    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)

    await start(ctx)

    let session = try #require(ctx.model.activeWorkoutSession)
    #expect(ctx.model.programPath.last == .workoutRecording(session.id))
    #expect(ctx.videos.requests == [
      templateKeys(ctx),
      templateKeys(ctx, replacing: [Self.hackSquatSlot: "leg-press"])
    ])
    #expect(ctx.videos.requests.last?.first == "exercise-videos/leg-press/\(String(repeating: "0", count: 64)).mp4")
  }

  @Test func reopeningTheRecordingScreenPrefetchesSessionReplacements() async throws {
    let ctx = try await harness()
    defer { try? FileManager.default.removeItem(at: ctx.directory) }
    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)
    await start(ctx)
    let session = try #require(ctx.model.activeWorkoutSession)

    #expect(ctx.model.substituteWorkoutExercise(slotID: Self.chestPressSlot, exerciseKey: "leg-press"))
    ctx.model.programPath.append(.recordingExerciseDetail(sessionID: session.id, slotID: Self.chestPressSlot))
    ctx.model.programPath.removeLast()
    #expect(ctx.videos.requests.count == 3)

    ctx.model.programPath.removeLast()
    #expect(ctx.model.resumeWorkout(programID: Self.programID, workoutID: Self.workoutID,
      accountID: "preview-user", week: nil))

    #expect(ctx.videos.requests.count == 4)
    #expect(ctx.videos.requests.last == templateKeys(ctx, replacing: [Self.chestPressSlot: "leg-press"]))
  }

  @Test func replacingAnExerciseMidSessionPrefetchesTheReplacementsVideo() async throws {
    let ctx = try await harness()
    defer { try? FileManager.default.removeItem(at: ctx.directory) }
    ctx.model.previewWorkout(programID: Self.programID, workoutID: Self.workoutID)
    await start(ctx)

    #expect(ctx.model.substituteWorkoutExercise(slotID: Self.chestPressSlot, exerciseKey: "leg-press"))

    #expect(ctx.videos.requests.count == 3)
    #expect(ctx.videos.requests.last == ["exercise-videos/leg-press/\(String(repeating: "0", count: 64)).mp4"])
  }

  @Test func openingAnotherScreenPrefetchesNothing() async throws {
    let ctx = try await harness()
    defer { try? FileManager.default.removeItem(at: ctx.directory) }

    ctx.model.programPath.append(.programDetail(Self.programID))

    #expect(ctx.videos.requests.isEmpty)
  }
}

/// Records each prefetch request. Lookups are never needed by these tests.
private final class RecordingVideoStore: ExerciseVideoStore {
  private let recorded = Mutex<[[String?]]>([])

  var requests: [[String?]] { recorded.withLock { $0 } }

  func localVideo(for videoKey: String) async -> ExerciseVideoAvailability { .unavailable }

  func prefetch(_ videoKeys: [String?]) -> Task<Void, Never> {
    recorded.withLock { $0.append(videoKeys) }
    return Task {}
  }
}

@MainActor
private struct PrefetchSetupStub: AccountSetupService {
  let setup: AccountSetup
  func save(_ setup: AccountSetup, for user: AuthenticatedUser) async throws -> AccountSetup { self.setup }
  func lookup(for user: AuthenticatedUser) async throws -> AccountSetup? { setup }
}
