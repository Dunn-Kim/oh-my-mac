import Foundation

/// Permission modes, cycled with Shift+Tab at the prompt.
enum Mode: String, CaseIterable {
  case manual          // ask before every kind of action; a yes is remembered for the session
  case acceptEdits = "accept edits"  // file writes and edits run without asking; the rest as manual
  case plan            // nothing is changed or run: file changes and shell commands are refused
  case auto            // nothing asks, but shell commands that delete files are refused
}

/// What a tool is about to do, as far as permissions care.
enum ActionKind { case edit, shell, net, read }

/// The single gate every tool passes before acting.
enum Permissions {
  nonisolated(unsafe) static var mode = Mode.manual
  nonisolated(unsafe) private static var allowed = Set<String>()  // approvals given earlier in this run

  static func cycleMode() {
    let all = Mode.allCases
    mode = all[(all.firstIndex(of: mode)! + 1) % all.count]
  }

  static func forgetApprovals() { allowed = [] }

  /// Decides whether an action may run. Returns nil to go ahead, or the reason to give the model.
  /// `key` is what a yes is remembered under. No terminal (piped input) means nobody can say yes.
  static func refusal(_ what: String, key: String, kind: ActionKind) -> String? {
    Console.step(what)
    if mode == .plan, kind == .edit || kind == .shell {
      Console.notice("blocked: plan mode changes nothing")
      return "Plan mode is on: nothing may be changed or run. Describe this step in your plan instead."
    }
    if mode == .auto || (mode == .acceptEdits && kind == .edit) || allowed.contains(key) { return nil }
    guard Console.tty else { Console.notice("denied: no terminal to confirm"); return "The user denied this." }
    guard Console.confirm("Allow for this session?") else { return "The user denied this." }
    allowed.insert(key)
    return nil
  }

  /// Shell commands that delete files. Auto mode refuses these outright.
  /// ponytail: pattern match on the command text, not a sandbox. It stops `rm`, `rmdir`, `unlink`, `shred`,
  /// `trash`, `find -delete`, `git clean` and `git rm`, but not deletion hidden inside a script or another
  /// language (`python3 -c "os.remove(...)"`). Use manual mode for anything untrusted.
  static func deletes(_ command: String) -> Bool {
    command.range(of: #"(^|[\s;&|(`$])(sudo\s+)?(rm|rmdir|unlink|shred|srm|trash)(\s|$)|-delete\b|\bgit\s+(clean|rm)\b"#,
                  options: .regularExpression) != nil
  }
}
