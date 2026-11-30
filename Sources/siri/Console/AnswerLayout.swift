import Foundation

extension Console {
  /// Lays an answer out for reading: one sentence per line, every line indented under the ● marker.
  /// The model tends to pour a whole answer into one long line, and asking it to format does not hold.
  ///
  /// Must stay prefix-stable: the answer is streamed, so layout of text already shown may depend only on
  /// the characters before it, never on what comes later.
  /// Code is left exactly as written, with no added indent, so it can be copied from the terminal.
  static func layout(_ answer: String) -> String {
    // Text after an odd number of backticks is code: covers `inline` and ``` fenced blocks alike.
    answer.components(separatedBy: "`").enumerated().map { i, part in
      guard i % 2 == 0 else { return part }
      // A sentence ends at . ! or ? followed by a space. Two non-digit characters must come before it,
      // which keeps list markers (1. 가. A.), decimals and initials (e.g. U.S.) on their line.
      return part.replacingOccurrences(of: "\n", with: "\n  ")
        .replacingOccurrences(of: "(?<=[^\\d.\\s]{2}[.!?]) +", with: "\n  ", options: .regularExpression)
    }.joined(separator: "`")
  }
}
