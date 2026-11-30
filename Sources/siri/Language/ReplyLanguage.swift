import Foundation
import FoundationModels
import NaturalLanguage

/// Keeps the reply in the right language.
/// The model drifts into English, especially after reading English web pages. Instructions alone do
/// not hold, so the language is decided in code: detect the question's language, check the reply,
/// and translate the reply when it came out in another language.
enum ReplyLanguage {
  private static let settings = UserDefaults(suiteName: "oh-my-mac.siri")!  // ~/Library/Preferences/oh-my-mac.siri.plist
  nonisolated(unsafe) static var current: String? = nil  // ISO code used for the current turn

  /// "auto" (follow the question) or an ISO language code such as "ko". Saved across runs.
  static var configured: String {
    get { settings.string(forKey: "language") ?? "auto" }
    set { settings.set(newValue, forKey: "language") }
  }

  /// Sets `current` for a new user turn: the configured language, else the question's, else the previous turn's.
  static func begin(question: String) {
    current = configured == "auto" ? (detect(question) ?? current) : configured
  }

  static func name(_ code: String) -> String {
    Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
  }

  /// Language of a text as an ISO code, or nil when it cannot be told with confidence
  /// (the recognizer calls "hi" Catalan at 0.80, so only 0.9 and up counts). Code blocks are ignored.
  static func detect(_ text: String) -> String? {
    let prose = text.replacingOccurrences(of: "(?s)```.*?```", with: " ", options: .regularExpression)
    let r = NLLanguageRecognizer()
    r.processString(prose)
    guard let (l, p) = r.languageHypotheses(withMaximum: 1).first, p >= 0.9 else { return nil }
    return String(l.rawValue.prefix(2))
  }

  /// True when the text is confidently in some language other than `code`.
  static func differs(_ text: String, from code: String) -> Bool {
    detect(text).map { $0 != code } ?? false
  }

  /// Accepts "auto", a code ("ko"), or a name in English or in the language itself ("Korean", "한국어").
  static func parse(_ input: String) -> String? {
    let want = input.lowercased()
    if want == "auto" { return "auto" }
    for code in Locale.LanguageCode.isoLanguageCodes.map(\.identifier) where code.count == 2 {
      let names = [code, name(code), Locale(identifier: code).localizedString(forLanguageCode: code) ?? ""]
      if names.contains(where: { $0.lowercased() == want }) { return code }
    }
    return nil
  }

  static func translate(_ text: String, to code: String) async -> String {
    let t = LanguageModelSession(model: model, instructions:
      "Translate the user's text into \(name(code)). Output only the translation. Keep numbers, names, URLs, "
      + "file names, commands and code blocks exactly as they are.")
    return (try? await t.respond(to: text).content) ?? text
  }
}
