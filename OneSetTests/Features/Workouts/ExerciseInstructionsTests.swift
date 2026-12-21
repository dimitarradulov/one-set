import Testing
@testable import OneSet

struct ExerciseInstructionsTests {
  @Test
  func stepsOnSeparateLinesAreNumberedForVoiceOverAndANoteFollows() {
    let instructions = ExerciseInstructions("Grip the bar.\nPull up.\n\nLog zero added weight.")
    #expect(instructions.steps == ["Grip the bar.", "Pull up."])
    #expect(instructions.notes == ["Log zero added weight."])
    #expect(instructions.spokenText == "Step 1. Grip the bar. Step 2. Pull up. Log zero added weight.")
  }

  @Test
  func aSingleParagraphFromBeforeStepsStaysUnnumbered() {
    let instructions = ExerciseInstructions("Lower the weight under control and lift without bouncing.")
    #expect(instructions.steps == ["Lower the weight under control and lift without bouncing."])
    #expect(instructions.notes.isEmpty)
    #expect(instructions.spokenText == "Lower the weight under control and lift without bouncing.")
  }

  @Test
  func blankAndPaddedLinesAreIgnored() {
    let instructions = ExerciseInstructions("  Brace.  \n\n\n  Hold for 20 seconds.\n")
    #expect(instructions.steps == ["Brace."])
    #expect(instructions.notes == ["Hold for 20 seconds."])
  }
}
