import Foundation

/// Everything that is printed. Screen layout, so the three voices are never confused:
///   ❯ question      bold, after a rule            (the user)
///     ⎿ action      dim, indented                 (what the program and tools are doing)
///   ● answer        plain text after a blank line (the model)
enum Console {
  static let tty = isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0
  nonisolated(unsafe) static var steps = 0  // actions shown during the current turn
  nonisolated(unsafe) private static var statusShown = false

  /// Wraps text in an ANSI style on a terminal; plain text when piped.
  static func style(_ code: String, _ text: String) -> String { tty ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text }
  static func dim(_ text: String) -> String { style("2", text) }

  /// Transient one-line progress note ("thinking…"); erased by the next real output. Terminal only.
  static func status(_ text: String) {
    guard tty else { return }
    clearStatus()
    print(dim("  ⎿ \(text)"), terminator: "")
    fflush(stdout)
    statusShown = true
  }

  static func clearStatus() {
    guard statusShown else { return }
    print("\r\u{1B}[2K", terminator: "")
    statusShown = false
  }

  /// Permanent system line for an action the model takes. Extra lines (diffs, previews) are indented under it.
  static func step(_ what: String, sub: Bool = false) {
    clearStatus()
    steps += 1
    let lines = what.split(separator: "\n", omittingEmptySubsequences: false)
    print(dim((sub ? "      " : "  ⎿ ") + lines[0]))
    for l in lines.dropFirst() { print(dim("      " + l)) }
  }

  /// System message that is not an action: blocks, denials, resets, errors.
  static func notice(_ text: String, color: String = "33") {
    clearStatus()
    print(style(color, "    ! \(text)"))
  }

  /// Asks a yes/no question on the terminal. Anything but y is a no.
  static func confirm(_ question: String) -> Bool {
    print(style("33", "    ? \(question) [y/N] "), terminator: "")
    fflush(stdout)
    return readLine()?.lowercased().hasPrefix("y") ?? false
  }

  /// SIRI_DEBUG=1 shows what a tool handed back to the model.
  static func debug(_ result: String) -> String {
    if ProcessInfo.processInfo.environment["SIRI_DEBUG"] != nil { print(dim("      [tool result] " + result)) }
    return result
  }
}
