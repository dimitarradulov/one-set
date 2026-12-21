import SwiftUI

/// An exercise's technique instructions. The catalog stores the steps one per line, optionally
/// followed by a blank line and a note such as how to log the exercise. Several steps show as a
/// numbered list; a single line, as authored before steps existed, shows as a plain paragraph.
struct ExerciseInstructionsView: View {
  let instructions: String

  var body: some View {
    let content = ExerciseInstructions(instructions)
    VStack(alignment: .leading, spacing: 12) {
      if content.steps.count > 1 {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(Array(content.steps.enumerated()), id: \.offset) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Text("\(index + 1).")
                .font(OneSetTypography.bodyStrong)
                .foregroundStyle(OneSetColors.textSecondary)
                .monospacedDigit()
                .frame(minWidth: 22, alignment: .trailing)
              Text(step)
                .font(OneSetTypography.body)
                .foregroundStyle(OneSetColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        }
      } else {
        ForEach(content.steps, id: \.self) { paragraph in
          Text(paragraph)
            .font(OneSetTypography.body)
            .foregroundStyle(OneSetColors.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      ForEach(content.notes, id: \.self) { note in
        Text(note)
          .font(OneSetTypography.body)
          .foregroundStyle(OneSetColors.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isStaticText)
    .accessibilityLabel(content.spokenText)
  }
}

/// Instructions split into their steps and any trailing notes.
struct ExerciseInstructions: Equatable {
  let steps: [String]
  let notes: [String]

  init(_ text: String) {
    let blocks = text.components(separatedBy: "\n\n")
      .map { block in
        block.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      }
      .filter { !$0.isEmpty }
    steps = blocks.first ?? []
    notes = blocks.dropFirst().map { $0.joined(separator: " ") }
  }

  /// What VoiceOver reads: numbered steps, then the notes.
  var spokenText: String {
    let spokenSteps = steps.count > 1
      ? steps.enumerated().map { "Step \($0.offset + 1). \($0.element)" }
      : steps
    return (spokenSteps + notes).joined(separator: " ")
  }
}
