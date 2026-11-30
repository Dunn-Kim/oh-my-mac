import Foundation
import FoundationModels

/// The on-device model every session and helper call uses.
let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

/// One conversation with the model: owns the session and runs a user turn from prompt to printed answer.
@MainActor final class Chat {
  private let code: Bool
  private var session: LanguageModelSession

  init(code: Bool) {
    self.code = code
    session = Chat.newSession(code: code)
  }

  /// Forgets the conversation.
  func reset() { session = Chat.newSession(code: code) }

  private static func newSession(code: Bool) -> LanguageModelSession {
    LanguageModelSession(model: model, tools: ToolSupport.tools(code: code), instructions: instructions(code: code))
  }

  private static func instructions(code: Bool) -> String {
    code
      ? "You are a coding agent working inside a project directory. Use the tools to inspect and change files, "
        + "one call at a time. Give file paths relative to the project directory. Read a file before editing it. "
        + "Make every change yourself with the tools: never ask the user to confirm and never just describe the fix. "
        + "When the task is done, reply with a short final answer."
      : "You are a helpful assistant on this Mac. Always reply in the language of the user's latest message: "
        + "Korean question, Korean answer. English question, English answer. "
        + "You know the current date and time: \(Date().formatted(date: .complete, time: .shortened)). "
        + "Answer general knowledge, math, conversions, writing and coding questions normally and fully. "
        + "For weather always use the weather tool. For news, live prices, menus, scores or anything recent, use "
        + "web_search. Answer in full sentences with the facts the tools return, numbers exactly as given, "
        + "never with only a link. If a tool is denied or fails, say you could not check. Never make up such facts. "
        + "When the answer lists several items, put each item on its own line starting with a dash. "
        + "Do not use the tools for greetings, general knowledge or math."
  }

  /// Runs one turn. `nudged` marks an automatic follow-up of ours, which may not trigger another one.
  func ask(_ prompt: String, nudged: Bool = false) async {
    let callsBefore = ToolSupport.calls
    let started = Date()
    if !nudged {  // a nudge is ours, in English: keep the step count and language of the user's turn
      Console.steps = 0
      ReplyLanguage.begin(question: prompt)
    }
    // No "reply in X" is added to the prompt: with it the model stopped calling tools and echoed the question.
    let sent = Permissions.mode == .plan
      ? "[Plan mode: do not change or run anything. Read the files you need, then reply with a short numbered plan "
        + "of the exact changes you would make.]\n" + prompt
      : prompt
    Console.status("thinking…")
    do {
      let reply = try await streamReply(to: sent, language: ReplyLanguage.current)
      if Console.tty, Console.steps > 0, !nudged || ToolSupport.calls > callsBefore {
        let seconds = Int(Date().timeIntervalSince(started).rounded())
        print(Console.dim("  (\(Console.steps) step\(Console.steps == 1 ? "" : "s"), \(seconds)s)"))
      }
      if !nudged, let nudge = followUp(for: reply, usedTool: ToolSupport.calls > callsBefore) {
        Console.notice(nudge.notice)
        await ask(nudge.prompt, nudged: true)
      }
    } catch {
      Console.clearStatus()
      let e = "\(error)"
      if e.lowercased().contains("context") {
        // ponytail: full reset on overflow; summarize old turns instead if long sessions matter
        reset()
        Console.notice("context \(model.contextSize) tokens full: conversation reset, ask again")
      } else {
        Console.notice("error: \(e)", color: "31")
      }
    }
  }

  /// Streams the answer to the screen and returns it. A reply in the wrong language is held back and translated.
  private func streamReply(to prompt: String, language target: String?) async throws -> String {
    var reply = ""
    var shown = 0
    var checked = target == nil  // whether the reply's language has been judged yet
    var wrong = false            // reply is in another language: hide it and translate at the end
    func show(_ raw: String) {
      let text = Console.tty ? Console.layout(raw) : raw
      guard text.count > shown else { return }
      Console.clearStatus()
      if shown == 0 { print(Console.tty ? "\n\(Console.style("36", "●")) " : "", terminator: "") }
      print(text.dropFirst(shown), terminator: "")
      fflush(stdout)
      shown = text.count
    }
    for try await part in session.streamResponse(to: prompt) {
      reply = part.content  // cumulative snapshot
      // Hold back the first 40 characters: enough to tell the language before anything is shown.
      if !checked, reply.count >= 40, let target {
        checked = true
        wrong = ReplyLanguage.differs(reply, from: target)
        if wrong { Console.status("translating to \(ReplyLanguage.name(target))…") }
      }
      if checked, !wrong { show(reply) }
    }
    if let target {
      if !checked { wrong = ReplyLanguage.differs(reply, from: target) }  // short reply, judged whole
      if wrong {
        Console.status("translating to \(ReplyLanguage.name(target))…")
        reply = await ReplyLanguage.translate(reply, to: target)
      }
    }
    show(reply)
    Console.clearStatus()
    print()
    return reply
  }

  /// Replies that are not real answers get one automatic follow-up.
  private func followUp(for reply: String, usedTool: Bool) -> (notice: String, prompt: String)? {
    // The model often prints a code block and claims the change is made without calling a tool.
    // ponytail: keyed on a code fence; a planner/checklist loop is the real fix
    if code, !usedTool, reply.contains("```") {
      return ("no tool was used, asking the model to apply it",
              "You only described it. Nothing was changed or run. Do it now by calling the tools.")
    }
    // A bare link is not an answer.
    let words = reply.replacingOccurrences(of: "\\[?\\(?https?://\\S+", with: "", options: .regularExpression)
    if reply.contains("http"), words.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 {
      return ("link only, asking the model for an actual answer",
              "Do not reply with only a link. Answer my last question in sentences, using the facts the tool returned.")
    }
    return nil
  }
}
