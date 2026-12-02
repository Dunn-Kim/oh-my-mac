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
  private static var asking: [String: Task<Bool, Never>] = [:]  // auto mode: the question waiting for each kind

  static func forgetApprovals() { allowed = [] }

  /// Decides whether an action may run. Returns nil to go ahead, or the reason to give the model.
  /// `what` is shown on the question; `key` is what a yes is remembered under, for auto mode.
  /// `everyTime`: ask even after an earlier yes, and never remember it. For anything that changes the user's data,
  /// and for sending to an address the model chose: a page it read could tell it to put the user's events there.
  static func refusal(_ what: String, key: String, everyTime: Bool = false) async -> String? {
    Console.step(what)
    let once = !everyTime && mode == .auto
    if once, allowed.contains(key) { return nil }
    let yes: Bool
    if once, let waiting = asking[key] {
      // Two lookups of one kind at once (Seoul and Busan weather) share the question: it was asked twice.
      yes = await waiting.value
    } else {
      let question = Task { await Console.confirm(what) }
      if once { asking[key] = question }
      yes = await question.value
      if once { asking[key] = nil }
    }
    guard yes else {
      Console.notice("denied")
      return "The user did not allow this, so you got no result. Say you could not check. Do not guess."
    }
    if !everyTime { allowed.insert(key) }
    return nil
  }
}
