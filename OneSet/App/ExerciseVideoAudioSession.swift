import AVFoundation

/// Exercise videos are silent, so they must never pause or duck the lifter's own audio.
/// The app sets this category once at launch; it plays no other audio.
enum ExerciseVideoAudioSession {
  static func configure() {
    try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
  }
}
