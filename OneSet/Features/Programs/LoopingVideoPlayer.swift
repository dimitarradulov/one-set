import AVFoundation
import SwiftUI
import UIKit

/// A muted, looping player for a local video file, without playback controls.
struct LoopingVideoPlayer: UIViewRepresentable {
  let url: URL
  let isPlaying: Bool

  func makeUIView(context: Context) -> LoopingPlayerView {
    ExerciseVideoAudioSession.configure()
    let view = LoopingPlayerView()
    view.load(url)
    view.setPlaying(isPlaying)
    return view
  }

  func updateUIView(_ view: LoopingPlayerView, context: Context) {
    view.load(url)
    view.setPlaying(isPlaying)
  }

  static func dismantleUIView(_ view: LoopingPlayerView, coordinator: ()) {
    view.stop()
  }
}

final class LoopingPlayerView: UIView {
  override static var layerClass: AnyClass { AVPlayerLayer.self }

  private let player = AVQueuePlayer()
  private var looper: AVPlayerLooper?
  private var url: URL?

  override init(frame: CGRect) {
    super.init(frame: frame)
    player.isMuted = true
    player.allowsExternalPlayback = false
    player.preventsDisplaySleepDuringVideoPlayback = false
    guard let playerLayer = layer as? AVPlayerLayer else { return }
    playerLayer.player = player
    playerLayer.videoGravity = .resizeAspect
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func load(_ url: URL) {
    guard url != self.url else { return }
    self.url = url
    looper?.disableLooping()
    player.removeAllItems()
    looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
  }

  func setPlaying(_ playing: Bool) {
    if playing {
      if player.timeControlStatus == .paused { player.play() }
    } else {
      player.pause()
    }
  }

  func stop() {
    player.pause()
    looper?.disableLooping()
    looper = nil
    player.removeAllItems()
  }
}

/// Exercise videos are silent, so they must never pause or duck the lifter's own audio.
enum ExerciseVideoAudioSession {
  @MainActor private static var isConfigured = false

  @MainActor static func configure() {
    guard !isConfigured else { return }
    isConfigured = true
    try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
  }
}
