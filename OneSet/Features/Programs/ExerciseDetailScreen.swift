import SwiftUI

struct ExerciseDetailScreen: View {
  let exercise: WorkoutExercise
  var initiallyExpanded = false
  var initiallyShowingHistory = false
  var performance: ExercisePerformanceModel?
  var videos: (any ExerciseVideoStore)?

  @State private var guidanceExpanded: Bool

  init(
    exercise: WorkoutExercise, initiallyExpanded: Bool = false, initiallyShowingHistory: Bool = false,
    performance: ExercisePerformanceModel? = nil, videos: (any ExerciseVideoStore)? = nil
  ) {
    self.exercise = exercise
    self.performance = performance
    self.videos = videos
    self.initiallyExpanded = initiallyExpanded
    self.initiallyShowingHistory = initiallyShowingHistory
    _guidanceExpanded = State(initialValue: initiallyExpanded)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        Text(exercise.name)
          .font(OneSetTypography.h1)
          .foregroundStyle(OneSetColors.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("exerciseDetail.title")

        ExerciseVideoArea(exerciseName: exercise.name, videoKey: exercise.videoKey, store: videos)

        VStack(alignment: .leading, spacing: 12) {
          DisclosureGroup(isExpanded: $guidanceExpanded) {
            VStack(alignment: .leading, spacing: 16) {
              Text(exercise.instructions)
                .font(OneSetTypography.body)
                .foregroundStyle(OneSetColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("exerciseDetail.techniqueGuidance")

              VStack(alignment: .leading, spacing: 4) {
                Text("When to stop")
                  .font(OneSetTypography.label)
                  .foregroundStyle(OneSetColors.textSecondary)
                Text(exercise.stoppingGuidance)
                  .font(OneSetTypography.body)
                  .foregroundStyle(OneSetColors.textPrimary)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            .padding(.top, 12)
          } label: {
            Text("Technique and when to stop")
              .font(OneSetTypography.bodyStrong)
              .foregroundStyle(OneSetColors.textPrimary)
              .frame(minHeight: 44, alignment: .leading)
              .accessibilityIdentifier("exerciseDetail.techniqueDisclosure")
          }
        }
        .tint(OneSetColors.accent)
        .padding(16)
        .background(OneSetColors.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
          RoundedRectangle(cornerRadius: 12)
            .strokeBorder(OneSetColors.border, lineWidth: 1)
        }

        ExercisePerformanceSection(initiallyShowingHistory: initiallyShowingHistory, model: performance)
      }
      .frame(maxWidth: 720, alignment: .leading)
      .padding(.horizontal, 20)
      .padding(.top, 24)
      .padding(.bottom, 32)
      .frame(maxWidth: .infinity, alignment: .top)
    }
    .scrollIndicators(.hidden)
    .background(OneSetColors.background)
  }
}
