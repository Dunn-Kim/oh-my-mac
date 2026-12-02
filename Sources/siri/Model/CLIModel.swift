import Foundation
import FoundationModels

/// A model the user pays for with a subscription, reached through that company's own command-line program the user
/// has already signed in to: Claude Code (`claude -p`) or Codex (`codex exec`). The app never handles the sign-in.
/// The program's own tools (files, shell, MCP servers) are off and it runs in an empty folder. The app's tools are
/// described in text, and a reply of <tool_call>{"name": …, "arguments": {…}}</tool_call> becomes a real tool call,
/// so permissions and the tools work as with any other model.
struct CLIModel: LanguageModel {
  typealias Executor = CLIExecutor
  enum Program: String, Hashable, Sendable { case claude, codex }
  let executorConfiguration: CLIExecutor.Configuration
  var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.toolCalling]) }
  var program: Program { executorConfiguration.program }
  var name: String { executorConfiguration.name }  // the program's --model value; empty for its default

  init(_ program: Program, name: String = "") { executorConfiguration = .init(program: program, name: name) }

  var label: String { (program == .claude ? "Claude Code" : "Codex") + (name.isEmpty ? "" : " · \(name)") + " · subscription" }

  /// The program chosen in Settings, or nil. Saved across launches.
  static var saved: CLIModel? {
    get { settings.string(forKey: "cli").flatMap(Program.init(rawValue:)).map { CLIModel($0, name: settings.string(forKey: "cliModel") ?? "") } }
    set {
      settings.set(newValue?.program.rawValue, forKey: "cli")
      settings.set(newValue?.name, forKey: "cliModel")
    }
  }

  /// One short request, to see that the program is installed and signed in. The error to show, or nil.
  func check() async -> String? {
    do {
      _ = try await CLIExecutor.run(executorConfiguration, system: "Reply with the single word OK.", prompt: "User: ping")
      return nil
    } catch { return "\(error)" }
  }
}

struct CLIExecutor: LanguageModelExecutor {
  typealias Model = CLIModel
  struct Configuration: Hashable, Sendable { let program: CLIModel.Program; let name: String }

  let configuration: Configuration
  init(configuration: Configuration) { self.configuration = configuration }

  // shortcut: the whole answer arrives at once (the reply must be complete to tell text from a tool call);
  // read the program's streaming output format if waiting gets in the way.
  nonisolated(nonsending) func respond(to request: LanguageModelExecutorGenerationRequest, model: CLIModel,
                                       streamingInto channel: LanguageModelExecutorGenerationChannel) async throws {
    let (system, prompt) = Self.prompt(request.transcript, tools: request.enabledToolDefinitions)
    let reply = Console.debug(try await Self.run(configuration, system: system, prompt: prompt))  // SIRI_DEBUG=1: the raw reply
    let calls = Self.toolCalls(in: reply)
    if calls.isEmpty { await channel.send(.response(action: .appendText(reply, tokenCount: ServerExecutor.tokens(reply)))) }
    for (name, args) in calls {
      await channel.send(.toolCalls(action: .toolCall(id: UUID().uuidString, name: name,
                                                      action: .appendArguments(args, tokenCount: ServerExecutor.tokens(args)))))
    }
  }

  /// The conversation as one system text and one prompt: each run of the program starts fresh.
  static func prompt(_ transcript: Transcript, tools: [Transcript.ToolDefinition]) -> (system: String, prompt: String) {
    var system = ""
    var lines: [String] = []
    for entry in transcript {
      switch entry {
      case .instructions(let i): system = ServerExecutor.text(i.segments)
      case .prompt(let p): lines.append("User: " + ServerExecutor.text(p.segments))
      case .response(let r): lines.append("Assistant: " + ServerExecutor.text(r.segments))
      case .toolCalls(let c): lines += c.map { "Assistant called the tool \($0.toolName) with \($0.arguments.jsonString)" }
      case .toolOutput(let o): lines.append("Result of the tool \(o.toolName): " + ServerExecutor.text(o.segments))
      default: break
      }
    }
    if !tools.isEmpty {
      let list = tools.map { "- \($0.name): \($0.description) Arguments, as JSON schema: "
        + String(decoding: (try? JSONEncoder().encode($0.parameters)) ?? Data(), as: UTF8.self) }
      // "Never say a tool is unavailable": without it Codex answered half the time that the tool could not be used.
      system += "\n\nTools you can use:\n" + list.joined(separator: "\n")
        + "\nThese tools are available: this app runs them for you and sends back the result. To use one, reply with "
        + #"nothing but one line per call: <tool_call>{"name": "the tool's name", "arguments": {…}}</tool_call>"#
        + ". The result comes back in the next message. Never say a tool is unavailable: call it. "
        + "You have no other tools: do not read files or run commands."
    }
    return (system, lines.joined(separator: "\n\n") + "\n\nAssistant:")
  }

  /// <tool_call>{"name": …, "arguments": {…}}</tool_call> blocks in a reply, as (name, arguments as JSON text).
  static func toolCalls(in reply: String) -> [(name: String, arguments: String)] {
    Web.captures(#"<tool_call>\s*(\{.*?\})\s*</tool_call>"#, in: reply).compactMap { found in
      guard let call = try? JSONSerialization.jsonObject(with: Data(found[0].utf8)) as? [String: Any],
            let name = call["name"] as? String else { return nil }
      let args = (call["arguments"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
      return (name, args.map { String(decoding: $0, as: UTF8.self) } ?? "{}")
    }
  }

  /// Runs the program once through a login shell, so it finds the PATH and the sign-in the user's Terminal has.
  /// Its own tools are off and it works in an empty folder that is removed afterwards. Stop ends it.
  /// API keys in the environment are removed after the profile runs: both programs prefer a key to the subscription.
  static func run(_ c: Configuration, system: String, prompt: String) async throws -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("oh-my-mac-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let replyFile = dir.appendingPathComponent("reply.txt")
    var args: [String]
    var input = prompt
    switch c.program {
    case .claude:
      // --setting-sources "": no user settings, so no hooks or plugins of the user's own Claude Code sessions.
      args = ["claude", "-p", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence",
              "--output-format", "text", "--system-prompt", system]
    case .codex:
      // web_search off: with it, asked for the weather, Codex ran its own search (empty) instead of the app's tool.
      // shell_tool off: the read-only sandbox still lets it run commands and read any file (checked with `ls ~`), so a
      // page it read could have it send the user's files to OpenAI. -c, not --disable: an unknown name there is fatal.
      args = ["codex", "exec", "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config",
              "--ignore-rules", "-c", #"web_search="disabled""#, "-c", "features.shell_tool=false",
              "--color", "never", "-C", dir.path, "-o", replyFile.path]
      input = system + "\n\n" + prompt  // codex exec has no separate system prompt
    }
    if !c.name.isEmpty { args += [c.program == .claude ? "--model" : "-m", c.name] }

    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    // Arguments stay separate words: nothing is parsed by the shell.
    p.arguments = ["-lc", #"unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN OPENAI_API_KEY CODEX_API_KEY; exec "$@""#, "zsh"] + args
    p.currentDirectoryURL = dir
    let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
    (p.standardInput, p.standardOutput, p.standardError) = (stdin, stdout, stderr)
    try p.run()
    stdin.fileHandleForWriting.write(Data(input.utf8))
    try? stdin.fileHandleForWriting.close()
    // Both pipes are drained at once: a full stderr pipe would otherwise stall the program.
    let readOut = Task.detached { stdout.fileHandleForReading.readDataToEndOfFile() }
    let readErr = Task.detached { stderr.fileHandleForReading.readDataToEndOfFile() }
    let out = await withTaskCancellationHandler { await readOut.value } onCancel: { p.terminate() }
    let err = await readErr.value
    p.waitUntilExit()
    try Task.checkCancellation()
    guard p.terminationStatus == 0 else {
      let why = String(decoding: err, as: UTF8.self).split(separator: "\n").suffix(3).joined(separator: " ")
      throw ServerModelError(description: "\(c.program.rawValue) stopped with code \(p.terminationStatus): \(why.prefix(400))")
    }
    let reply = c.program == .codex ? (try? String(contentsOf: replyFile, encoding: .utf8)) ?? "" : String(decoding: out, as: UTF8.self)
    return reply.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
