import Foundation

/// Slash commands typed at the prompt. Returns false when the line is not a command and should go to the model.
@MainActor func runCommand(_ line: String, chat: Chat) -> Bool {
  let words = line.split(separator: " ").map(String.init)
  switch words.first {
  case "/clear" where words.count == 1:  // "/clear the cache?" is a question for the model
    chat.reset()
    Permissions.forgetApprovals()
  case "/config":
    config(Array(words.dropFirst()))
  default:
    return false
  }
  return true
}

/// /config                     show settings
/// /config language <value>    auto, a code (ko, en, ja …) or a name (Korean, 한국어). Saved across runs.
private func config(_ words: [String]) {
  let usage = "/config language <auto | ko | en | Korean | 한국어 …>"
  if words.count == 2, words[0] == "language" {
    guard let code = ReplyLanguage.parse(words[1]) else {
      Console.notice("unknown language '\(words[1])'. Use auto, a code like ko or en, or a name like Korean.")
      return
    }
    ReplyLanguage.configured = code
  } else if !words.isEmpty {
    Console.notice("usage: \(usage)")
    return
  }
  let l = ReplyLanguage.configured
  print(Console.dim("  ⎿ language: ") + (l == "auto" ? "auto (same as the question)" : "\(ReplyLanguage.name(l)) (\(l))"))
  print(Console.dim("      change with: \(usage)"))
}
