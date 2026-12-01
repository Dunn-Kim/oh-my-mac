import Foundation
import Observation

/// Everything shown in the chat window goes through here, so the three voices are never confused:
///   the user's question, the program's own lines (actions, notices, progress), and the model's answer.
/// Tools call these from any thread. Each call is queued onto the main thread in order, so lines appear in the
/// order they happened.
enum Console {
  nonisolated(unsafe) static var steps = 0  // actions shown during the current turn

  /// Transient progress note ("thinking…"); replaced by the next one, removed by `clearStatus`.
  static func status(_ text: String) { onMain { $0.status = text } }
  static func clearStatus() { onMain { $0.status = nil } }

  /// Permanent line for an action the model takes. Extra lines (diffs, previews) stay under it.
  static func step(_ what: String, sub: Bool = false) {
    steps += 1
    onMain { $0.add(.step(what, sub: sub)) }
  }

  /// System message that is not an action: blocks, denials, resets, errors.
  static func notice(_ text: String, error: Bool = false) { onMain { $0.add(.notice(text, error: error)) } }

  /// Quiet line, for the step count and time after an answer.
  static func info(_ text: String) { onMain { $0.add(.info(text)) } }

  /// Shows the answer so far. Every call with the same `id` replaces the text of that one answer.
  static func answer(_ text: String, id: UUID) { onMain { $0.setAnswer(text, id: id) } }

  /// Asks a yes/no question with buttons in the window and waits for the click. Questions asked at the same time
  /// (the model can call two tools at once) wait in line.
  static func confirm(_ question: String) async -> Bool {
    await withCheckedContinuation { reply in onMain { $0.ask(question, reply: reply) } }
  }

  /// SIRI_DEBUG=1 shows what a tool handed back to the model. Not an action, so not counted in `steps`.
  static func debug(_ result: String) -> String {
    if ProcessInfo.processInfo.environment["SIRI_DEBUG"] != nil { onMain { $0.add(.step("[tool result] " + result, sub: true)) } }
    return result
  }

  private static func onMain(_ change: @escaping @MainActor (Conversation) -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated { change(Conversation.shared) } }
  }
}

/// What the chat window shows. Changed only through `Console`, and by the window for the user's own lines.
@MainActor @Observable final class Conversation {
  static let shared = Conversation()

  enum Kind {
    case user(String)
    case step(String, sub: Bool)
    case notice(String, error: Bool)
    case info(String)
    case answer(String)
  }
  struct Item: Identifiable { let id: UUID; var kind: Kind }
  struct Question { let text: String; let reply: CheckedContinuation<Bool, Never> }

  var items: [Item] = []
  var revision = 0        // bumped on every change to `items`, so the window can follow the newest line
  var status: String?
  var pending: [Question] = []  // permission questions waiting for a click, shown one at a time
  var busy = false        // a turn is running
  var modelLabel = ""
  var headless = false    // no window to click in (--ask): every permission question is a no

  func add(_ kind: Kind) {
    items.append(Item(id: UUID(), kind: kind))
    revision += 1
  }

  func setAnswer(_ text: String, id: UUID) {
    if let i = items.lastIndex(where: { $0.id == id }) { items[i].kind = .answer(text) }
    else { items.append(Item(id: id, kind: .answer(text))) }
    revision += 1
  }

  func ask(_ question: String, reply: CheckedContinuation<Bool, Never>) {
    if headless { return reply.resume(returning: false) }
    pending.append(Question(text: question, reply: reply))
  }

  /// The user's click on the first waiting question.
  func answerPending(_ yes: Bool) {
    guard !pending.isEmpty else { return }
    pending.removeFirst().reply.resume(returning: yes)
  }

  /// Stop: every waiting question is a no, or the turn would wait forever.
  func denyAll() { while !pending.isEmpty { answerPending(false) } }
}
