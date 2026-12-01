import Foundation
import FoundationModels

/// Apple's on-device model: the default, and the fallback when the user's own model server is not running.
let appleModel = SystemLanguageModel(guardrails: .permissiveContentTransformations)
/// The model every session and helper call uses: Apple's, or one the user downloaded (chosen in Settings).
nonisolated(unsafe) var model: any LanguageModel = appleModel

/// The current model, as the window subtitle and Settings show it.
func modelLabel() -> String {
  if let m = model as? ServerModel { return "\(m.name) · \(m.url.absoluteString)" }
  if let m = model as? CLIModel { return m.label }
  return "\(appleModel.variant.displayName) · context \(appleModel.contextSize)"
}

/// One conversation with the model: owns the session and runs a user turn from prompt to printed answer.
@MainActor final class Chat {
  private var session = Chat.newSession()

  /// Forgets the conversation.
  func reset() { session = Chat.newSession() }

  private static func newSession() -> LanguageModelSession {
    LanguageModelSession(model: model, dynamicInstructions: Setup())
  }

  /// Instructions and tools, built again for every request (checked: the framework re-reads `body` each time).
  /// A conversation can stay open for days, so the date and time in the instructions must be the current ones.
  /// Not in the prompt: with a date line there, the model repeated it at the top of its answers.
  private struct Setup: DynamicInstructions {
    var body: some DynamicInstructions {
      Instructions(Chat.instructions())
      ToolSupport.tools()
    }
  }

  nonisolated private static func instructions() -> String {
    "You are a helpful assistant on this Mac. Always reply in the language of the user's latest message: "
      + "Korean question, Korean answer. English question, English answer. "
      + "You know the current date and time: \(Date().formatted(date: .complete, time: .shortened)). "
      + "Answer general knowledge, math, conversions, writing and coding questions normally and fully. "
      + "For weather always use the weather tool. For the user's schedule or events use the calendar tool, "
      + "for to-dos, reminders (미리 알림) and alarms the reminders tool. Both tools also add, change and delete. "
      + "Never say something was added, changed or deleted unless the tool said so. "
      + "For news, live prices, menus, scores or anything recent, use "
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
    Console.status("thinking…")
    do {
      let reply = try await streamReply(to: prompt, language: ReplyLanguage.current)
      if Task.isCancelled {  // a stopped stream can end without throwing
        Console.notice("stopped")
        return
      }
      // A thinking model (qwen3) sometimes spends its whole reply on reasoning, which is not shown.
      if reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Console.notice("the model gave no answer; ask again") }
      if Console.steps > 0, !nudged || ToolSupport.calls > callsBefore {
        let seconds = Int(Date().timeIntervalSince(started).rounded())
        Console.info("\(Console.steps) step\(Console.steps == 1 ? "" : "s"), \(seconds)s")
      }
      if !nudged, let nudge = followUp(for: reply, usedTool: ToolSupport.calls > callsBefore) {
        Console.notice(nudge.notice)
        await ask(nudge.prompt, nudged: true)
      }
    } catch {
      Console.clearStatus()
      let e = "\(error)"
      if error is CancellationError || Task.isCancelled {
        Console.notice("stopped")
      } else if e.lowercased().contains("context") {
        // ponytail: full reset on overflow; summarize old turns instead if long sessions matter
        reset()
        Console.notice("context full: conversation reset, ask again")
      } else {
        Console.notice("error: \(e)", error: true)
      }
    }
  }

  /// Streams the answer to the window and returns it. A reply in the wrong language is held back and translated.
  private func streamReply(to prompt: String, language target: String?) async throws -> String {
    var reply = ""
    var shown = 0
    var checked = target == nil  // whether the reply's language has been judged yet
    var wrong = false            // reply is in another language: hide it and translate at the end
    let id = UUID()
    func show(_ text: String) {
      guard text.count > shown else { return }
      Console.clearStatus()
      Console.answer(text, id: id)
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
    return reply
  }

  /// "확인해 볼게요" with no tool call: the on-device model often says it will look and stops there
  /// ("내일 일정 있어?" got this 3 times out of 3).
  static func onlyPromises(_ reply: String) -> Bool {
    reply.range(of: #"(확인|찾아|알아|가져)\S*\s?(볼게|드릴게|보겠|오겠|드리겠)|I('ll| will) (check|look)"#, options: .regularExpression) != nil
  }

  /// "취소했습니다" with no tool call: asked to cancel an event, the on-device model said it had, without a tool.
  static func claimsDone(_ reply: String) -> Bool {
    reply.range(of: #"(추가|등록|삭제|취소|변경|수정|설정|저장|처리)\S*\s?(했|됐|되었|드렸|완료)|맞췄|옮겼|지웠|넣었|만들었|I('ve| have) (added|deleted|removed|changed|set|cancell?ed|moved|created)"#,
                options: .regularExpression) != nil
  }

  /// Replies that are not answers get one automatic follow-up: a change claimed but not made, a promise to check,
  /// or only a link.
  private func followUp(for reply: String, usedTool: Bool) -> (notice: String, prompt: String)? {
    if !usedTool, Chat.claimsDone(reply) {
      return ("the model said it was done without using a tool, asking it to do it",
              "You did not call any tool, so nothing was changed. Call the tool now, or say you could not do it.")
    }
    if !usedTool, Chat.onlyPromises(reply) {
      return ("the model only said it would check, asking it to do it",
              "You only said you would check. Call the tool now and answer with what it returns.")
    }
    let words = reply.replacingOccurrences(of: "\\[?\\(?https?://\\S+", with: "", options: .regularExpression)
    if reply.contains("http"), words.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 {
      return ("link only, asking the model for an actual answer",
              "Do not reply with only a link. Answer my last question in sentences, using the facts the tool returned.")
    }
    return nil
  }
}
