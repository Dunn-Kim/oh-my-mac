import Foundation

/// Permission modes, chosen in the window's toolbar.
enum Mode {
  case manual  // ask before every action
  case auto    // each kind of lookup asks once per conversation; changes and sends still ask every time
}

/// The single gate every tool passes before acting. Main actor: tools run at the same time, and the approvals
/// they share must not be changed from two threads at once.
@MainActor enum Permissions {
  static var mode = Mode.manual
  private static var allowed = Set<String>()  // kinds of lookup allowed earlier in this conversation (auto mode)

  static func forgetApprovals() { allowed = [] }

  /// Decides whether an action may run. Returns nil to go ahead, or the reason to give the model.
  /// `what` is shown on the question; `key` is what a yes is remembered under, for auto mode.
  /// `everyTime`: ask even after an earlier yes, and never remember it. For anything that changes the user's data,
  /// and for sending to an address the model chose: a page it read could tell it to put the user's events there.
  static func refusal(_ what: String, key: String, everyTime: Bool = false) async -> String? {
    Console.step(what)
    if !everyTime, mode == .auto, allowed.contains(key) { return nil }
    guard await Console.confirm(what) else {
      Console.notice("denied")
      return "The user did not allow this, so you got no result. Say you could not check. Do not guess."
    }
    if !everyTime { allowed.insert(key) }
    return nil
  }
}
