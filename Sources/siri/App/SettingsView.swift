import SwiftUI

/// Settings (⌘,): reply language, and which model answers. Both are saved across launches.
struct SettingsView: View {
  private let c = Conversation.shared
  @State private var language = ReplyLanguage.configured
  /// Where the answers come from.
  enum Source { case apple, server, claude, codex }
  @State private var source: Source = CLIModel.saved.map { $0.program == .claude ? .claude : .codex }
    ?? (ServerModel.saved == nil ? .apple : .server)
  @State private var cliName = CLIModel.saved?.name ?? ""
  @State private var server = (ServerModel.saved?.url ?? ServerModel.ollama).absoluteString
  @State private var name = ServerModel.saved?.name ?? ""
  @State private var apiKey = ServerModel.saved?.apiKey ?? ""
  @State private var names: [String] = []
  @State private var problem: String?

  var body: some View {
    Form {
      Picker("Reply language", selection: $language) {
        ForEach(languages, id: \.self) { code in
          Text(code == "auto" ? "Same as the question" : "\(ReplyLanguage.name(code)) (\(code))").tag(code)
        }
      }
      .onChange(of: language) { ReplyLanguage.configured = language }

      Section {
        LabeledContent("In use", value: c.modelLabel)
        Picker("Model", selection: $source) {
          Text("Apple on-device model").tag(Source.apple)
          Text("A local server, or an AI service with an API key").tag(Source.server)
          Text("Claude Code, with your Claude subscription").tag(Source.claude)
          Text("Codex CLI, with your ChatGPT subscription").tag(Source.codex)
        }
        .pickerStyle(.radioGroup)
        if source == .claude || source == .codex {
          TextField("Model", text: $cliName, prompt: Text(source == .claude ? "default, or sonnet, opus…" : "default"))
          Text("Runs the \(source == .claude ? "claude" : "codex") program you have signed in to in Terminal, with its own "
            + "tools turned off. Each answer uses your subscription. Your conversation, including calendar events and web "
            + "results, goes to \(source == .claude ? "Anthropic" : "OpenAI").")
            .font(.caption).foregroundStyle(.secondary)
        }
        if source == .server {
          TextField("Server", text: $server)
            .onSubmit { Task { await load() } }
          SecureField("API key", text: $apiKey, prompt: Text("only for AI services"))
            .onSubmit { Task { await load() } }
          HStack {
            Picker("Name", selection: $name) {
              ForEach(names, id: \.self) { Text($0).tag($0) }
            }
            .disabled(names.isEmpty)
            Button("Refresh") { Task { await load() } }
          }
          Text("Any server with an OpenAI-compatible API: Ollama or LM Studio on this Mac, or an AI service with your API key "
            + "(for example https://api.openai.com/v1). The key is kept in your keychain. Your conversation, including "
            + "calendar events and web results, goes to this server.")
            .font(.caption).foregroundStyle(.secondary)
        }
        if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
        HStack {
          Text("Changing the model starts a new conversation.").font(.caption).foregroundStyle(.secondary)
          Spacer()
          Button("Use This Model") { Task { await apply() } }.disabled(c.busy)
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 500)
    .task(id: source) { if source == .server { await load() } }
  }

  private var languages: [String] {
    let common = ["auto", "ko", "en", "ja", "zh", "es", "fr", "de"]
    return common.contains(language) ? common : common + [language]
  }

  /// Asks the server in the Server field which models it has. Returns that server, or nil with `problem` set.
  @discardableResult private func load() async -> URL? {
    problem = nil
    guard let url = URL(string: server), url.scheme == "http" || url.scheme == "https" else {
      problem = "Not a server URL. Example: \(ServerModel.ollama.absoluteString)"
      return nil
    }
    do {
      names = try await ServerModel.downloaded(at: url, key: apiKey)
      if names.isEmpty { problem = "The server lists no models. For a local server, download one first, for example: ollama pull gemma3" }
      if !names.contains(name) { name = names.first ?? "" }
      return url
    } catch {
      names = []
      problem = (error as? ServerModelError)?.description ?? "No model server answers at \(server). Check the address, or start a local server (ollama serve)."
      return nil
    }
  }

  private func apply() async {
    switch source {
    case .apple:
      guard appleModel.isAvailable else {
        problem = "Apple's on-device model is unavailable: \(appleModel.availability)"
        return
      }
      use(nil)
    case .claude, .codex:
      let picked = CLIModel(source == .claude ? .claude : .codex, name: cliName.trimmingCharacters(in: .whitespaces))
      problem = "Checking that \(picked.program.rawValue) is installed and signed in…"
      if let error = await picked.check() {
        problem = error + (error.contains("not found") ? ". Install it and sign in from Terminal first." : "")
        return
      }
      guard !c.busy else {
        problem = "An answer is still coming. Try again when it is done."
        return
      }
      use(picked)
    case .server:
      // Checked again now: the Server field may have changed since the list was loaded.
      let picked = name
      guard let url = await load() else { return }
      guard !c.busy else {  // a question may have been sent while the server was being checked
        problem = "An answer is still coming. Try again when it is done."
        return
      }
      guard names.contains(picked) else {
        problem = "'\(picked)' is not on \(server). Pick one from the list."
        return
      }
      use(ServerModel(name: picked, url: url, apiKey: apiKey))
    }
    problem = nil
  }

}
