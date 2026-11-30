import Foundation

/// Clerk user IDs that always have Pro, such as the developer's own accounts. Each Clerk
/// instance assigns its own IDs, so an account needs one entry per instance it signs in to.
enum ComplimentaryAccess {
  static let accountIDs: Set<String> = [
    // Developer account, Clerk development instance.
    "user_3MbgkevjgIUqgqKnTUCrB0DRZbc"
  ]
}
