import Foundation
import FoundationModels

/// Fetching pages and boiling them down. Used by the web tools; holds no state.
enum Web {
  static func get(_ url: URL) async throws -> String {
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")  // no user data beyond the URL itself
    let (data, response) = try await URLSession.shared.data(for: req)
    return decode(data, charset: response.textEncodingName)
  }

  /// Page bytes as text in the page's own encoding: the HTTP header's, else its <meta charset>, else UTF-8.
  /// Some Korean sites still send EUC-KR, which read as UTF-8 is garbage.
  static func decode(_ data: Data, charset: String?) -> String {
    let head = String(decoding: data.prefix(2048), as: UTF8.self)
    if let name = charset ?? captures(#"(?i)<meta[^>]+charset=["']?([\w-]+)"#, in: head).first?.first {
      let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
      if cf != kCFStringEncodingInvalidId,
         let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
        return text
      }
    }
    return String(decoding: data, as: UTF8.self)
  }

  static func plainText(_ html: String) -> String {
    var t = html
    // ponytail: regex tag stripping, not an HTML parser; fine for articles, weak on script-heavy pages
    for (pattern, with) in [("(?is)<(script|style|head|nav|footer)[^>]*>.*?</\\1>", " "), ("(?s)<[^>]+>", " "),
                            ("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#x27;|&#39;", "'"),
                            ("&lt;", "<"), ("&gt;", ">"), ("\\s+", " ")] {
      t = t.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }
    return t.trimmingCharacters(in: .whitespaces)
  }

  /// Capture groups of every match of `pattern`.
  static func captures(_ pattern: String, in text: String) -> [[String]] {
    let re = try! NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    let ns = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
      (1..<m.numberOfRanges).map { ns.substring(with: m.range(at: $0)) }
    }
  }

  /// A page is far bigger than the chat can hold, so a separate short-lived model call reads it in pieces
  /// and keeps only what answers the question. The chat then sees a few lines instead of raw page text.
  static func extract(from text: String, answering question: String, maxChunks: Int = 4) async -> String {
    let chunk = 3000  // ponytail: reads only the first chunks; rank chunks by keyword if pages run longer
    var notes: [String] = []
    var rest = Substring(text)
    let total = min(maxChunks, (text.count + chunk - 1) / chunk)
    for n in 0..<maxChunks where !rest.isEmpty {
      Console.status("reading page, part \(n + 1) of \(total)…")
      let piece = rest.prefix(chunk)
      rest = rest.dropFirst(chunk)
      let reader = LanguageModelSession(model: model, instructions:
        "You read one piece of a web page. Copy out only the facts that answer the question, as short bullet points. "
        + "Write the bullet points in \(ReplyLanguage.current.map(ReplyLanguage.name) ?? "the language of the question"). "
        + "Keep numbers, names and dates exactly as written. Do not add anything that is not in the text. "
        + "If this piece has nothing relevant, reply with the single word NONE.")
      if let r = try? await reader.respond(to: "Question: \(question)\n\nPage text:\n\(piece)").content,
         !r.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("NONE") {
        notes.append(r)
      }
    }
    return notes.isEmpty ? "Nothing on this page answers the question." : ToolSupport.clip(notes.joined(separator: "\n"))
  }
}
