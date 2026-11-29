import Foundation
import Synchronization

/// The `URLSessionTask` priority of one exercise video download, given to `URLSession` as the task delegate.
///
/// A prefetch starts its download at low priority. When a lookup joins that download, `raise(to:)`
/// lifts it, including on a session task that is already running, so the lookup is never slowed.
final class ExerciseVideoDownloadPriority: NSObject, URLSessionTaskDelegate, Sendable {
  private struct State {
    var value: Float
    var task: URLSessionTask?
  }

  private let state: Mutex<State>

  init(_ value: Float) {
    state = Mutex(State(value: value))
  }

  /// The priority the download has, or will have once its session task exists.
  var value: Float { state.withLock { $0.value } }

  /// Raises the priority to `value`. A lower value leaves it unchanged.
  func raise(to value: Float) {
    state.withLock { state in
      guard value > state.value else { return }
      state.value = value
      state.task?.priority = value
    }
  }

  func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
    state.withLock { state in
      state.task = task
      task.priority = state.value
    }
  }
}
