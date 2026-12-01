import SwiftUI

/// The chat window: the conversation, the progress line, a permission question when one is waiting, and the input.
struct ChatView: View {
  private let c = Conversation.shared
  @State private var draft = ""
  @State private var turn: Task<Void, Never>?
  @State private var mode = Permissions.mode

  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(c.items) { ItemRow(kind: $0.kind) }
          }
          .padding(16)
          Color.clear.frame(height: 1).id("end")
        }
        // shortcut: always follows the newest line, even if the user scrolled up to read; track the scroll
        // position if that gets in the way
        .onChange(of: c.revision) { proxy.scrollTo("end", anchor: .bottom) }
      }
      if let status = c.status, c.pending.isEmpty {  // while a question waits, the model is not thinking
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text(status).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 6)
      }
      if let question = c.pending.first {
        HStack {
          Image(systemName: "questionmark.circle").foregroundStyle(.orange)
          VStack(alignment: .leading, spacing: 2) {
            Text("Allow?")
            Text(question.text).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(2)
          }
          Spacer()
          Button("Deny") { c.answerPending(false) }.keyboardShortcut(.cancelAction)
          Button("Allow") { c.answerPending(true) }  // no Return shortcut: a stray Enter must not allow
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.orange.opacity(0.12))
      }
      Divider()
      HStack(alignment: .bottom, spacing: 8) {
        TextField("Ask anything", text: $draft, axis: .vertical)
          .textFieldStyle(.plain)
          .lineLimit(1...8)
          .onSubmit(send)  // not disabled while busy: a disabled field loses focus, and send() waits for the turn
        if c.busy {
          Button("Stop", action: stop)
        } else {
          Button("Send", action: send).disabled(typed.isEmpty)
        }
      }
      .padding(12)
    }
    .navigationSubtitle(c.modelLabel)
    .toolbar {
      Picker("Permissions", selection: $mode) {
        Text("Ask first").tag(Mode.manual)
        Text("Auto").tag(Mode.auto)
      }
      .pickerStyle(.segmented)
      .help("Ask first: every action waits for Allow. Auto: each kind of lookup asks once per conversation; "
        + "changes to your calendar or reminders, and opening a page, ask every time.")
      .onChange(of: mode) { Permissions.mode = mode }
      Button("New Chat", systemImage: "square.and.pencil", action: newConversation)
        .keyboardShortcut("n")
        .disabled(c.busy)
    }
  }

  private var typed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func send() {
    let q = typed
    guard !q.isEmpty, !c.busy else { return }
    draft = ""
    c.add(.user(q))
    c.busy = true
    turn = Task {
      await chat.ask(q)
      c.busy = false
    }
  }

  private func stop() {
    turn?.cancel()
    c.denyAll()
  }
}

/// One line of the conversation. Program lines are small and grey so they never read as the model's answer.
private struct ItemRow: View {
  let kind: Conversation.Kind

  var body: some View {
    switch kind {
    case .user(let text):
      Text(text)
        .textSelection(.enabled)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, alignment: .trailing)
    case .step(let text, let sub):
      Text((sub ? "" : "⎿ ") + text)
        .font(.callout.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .padding(.leading, sub ? 28 : 8)
    case .notice(let text, let error):
      Label(text, systemImage: error ? "xmark.octagon" : "exclamationmark.triangle")
        .font(.callout)
        .foregroundStyle(error ? .red : .orange)
        .textSelection(.enabled)
    case .info(let text):
      Text(text).font(.caption).foregroundStyle(.tertiary)
    case .answer(let text):
      Text(markdown(text))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  /// Links, bold and `code` render; block-level markdown stays as written, and line breaks are kept.
  private func markdown(_ s: String) -> AttributedString {
    (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(s)
  }
}
