import SwiftUI

struct ExerciseReplacementSheet: View {
  let exercise: WorkoutSession.Exercise
  let library: [WorkoutExercise]
  var thumbnails: (any ExerciseThumbnailStore)?
  let onSelect: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var search = ""

  private var results: [WorkoutExercise] {
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return library.filter {
      $0.exerciseKey != exercise.exerciseKey
        && (query.isEmpty || $0.name.localizedStandardContains(query))
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(results, id: \.exerciseKey) { candidate in
            Button {
              onSelect(candidate.exerciseKey)
            } label: {
              ReplacementCandidateCard(candidate: candidate, thumbnails: thumbnails)
            }
            .buttonStyle(ReplacementCardButtonStyle())
            .accessibilityIdentifier("replacement.exercise.\(candidate.exerciseKey)")
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
      }
      .background(OneSetColors.background)
      .overlay {
        if results.isEmpty { ContentUnavailableView.search }
      }
      .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
      .navigationTitle("Replace exercise")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}

/// One replacement choice: the exercise poster beside its name.
private struct ReplacementCandidateCard: View {
  let candidate: WorkoutExercise
  let thumbnails: (any ExerciseThumbnailStore)?

  @ScaledMetric(relativeTo: .body) private var thumbnailSide: CGFloat = 104

  var body: some View {
    HStack(spacing: 0) {
      ExerciseThumbnailImage(thumbnailKey: candidate.thumbnailKey, store: thumbnails)
        .frame(width: thumbnailSide, height: thumbnailSide)
      Text(candidate.name)
        .font(OneSetTypography.bodyStrong)
        .foregroundStyle(OneSetColors.textPrimary)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(OneSetColors.textTertiary)
        .padding(.trailing, 16)
        .accessibilityHidden(true)
    }
    .frame(minHeight: thumbnailSide)
    .contentShape(Rectangle())
  }
}

/// The card surface, raised while pressed so the touch registers before the sheet closes.
private struct ReplacementCardButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    configuration.label
      .background(configuration.isPressed ? OneSetColors.surfaceRaised : OneSetColors.surface)
      .clipShape(shape)
      .overlay(shape.strokeBorder(OneSetColors.border, lineWidth: 1))
      .contentShape(shape)
  }
}
