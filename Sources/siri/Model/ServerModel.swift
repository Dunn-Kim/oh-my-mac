import Foundation
import FoundationModels
import Security

/// A model the user brings: one served on this Mac (Ollama, LM Studio, mlx_lm.server, llama.cpp's llama-server) or
/// an AI service reached with the user's API key (OpenAI, Gemini, OpenRouter…). Any server with the OpenAI-compatible
/// `/chat/completions` endpoint works. Chosen in Settings.
/// The framework still runs the session and the tools; this only turns a turn into an HTTP request and back.
struct ServerModel: LanguageModel {
  typealias Executor = ServerExecutor
  let executorConfiguration: ServerExecutor.Configuration
  // Only tools: the app asks for no structured output, so guided generation is not wired to the server.
  var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.toolCalling]) }
  var name: String { executorConfiguration.name }
  var url: URL { executorConfiguration.url }
  var apiKey: String? { executorConfiguration.apiKey }

  init(name: String, url: URL, apiKey: String? = nil) {
    executorConfiguration = .init(name: name, url: url, apiKey: apiKey?.isEmpty == true ? nil : apiKey)
  }

  static let ollama = URL(string: "http://localhost:11434/v1")!

  /// The model chosen in Settings, or nil for Apple's on-device model. Saved across launches; the API key goes to
  /// the login keychain, not the settings file.
  static var saved: ServerModel? {
    get {
      guard let name = settings.string(forKey: "model"), let url = settings.url(forKey: "modelURL") else { return nil }
      return ServerModel(name: name, url: url, apiKey: storedKey(for: url))
    }
    set {
      settings.set(newValue?.name, forKey: "model")
      settings.set(newValue?.url, forKey: "modelURL")
      if let m = newValue { store(key: m.apiKey, for: m.url) }
    }
  }

  /// Names of the models the server offers. Throws when no server answers at `url`, or it refuses the key.
  static func downloaded(at url: URL, key: String?) async throws -> [String] {
    let (data, response) = try await URLSession.shared.data(for: request(url.appendingPathComponent("models"), key: key, timeout: 5))
    if let code = (response as? HTTPURLResponse)?.statusCode, code == 401 || code == 403 {
      throw ServerModelError(description: "\(url.host ?? "the server") refused the API key (HTTP \(code))")
    }
    let list = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]]
    return list?.compactMap { $0["id"] as? String } ?? []
  }

  /// A request to the server, carrying the API key when there is one.
  static func request(_ url: URL, key: String?, timeout: TimeInterval) -> URLRequest {
    var req = URLRequest(url: url, timeoutInterval: timeout)
    if let key, !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
    return req
  }

  // One keychain item per server address. Stored keys are never shown again, only replaced or removed.
  private static func keychainItem(_ url: URL) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "oh-my-mac.siri",
     kSecAttrAccount as String: url.absoluteString]
  }

  static func storedKey(for url: URL) -> String? {
    var query = keychainItem(url)
    query[kSecReturnData as String] = true
    var found: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
    return String(decoding: data, as: UTF8.self)
  }

  /// Saves the key for a server, or removes it when there is none.
  static func store(key: String?, for url: URL) {
    SecItemDelete(keychainItem(url) as CFDictionary)
    guard let key, !key.isEmpty else { return }
    var item = keychainItem(url)
    item[kSecValueData as String] = Data(key.utf8)
    SecItemAdd(item as CFDictionary, nil)
  }
}

struct ServerModelError: Error, CustomStringConvertible { let description: String }

struct ServerExecutor: LanguageModelExecutor {
  typealias Model = ServerModel
  struct Configuration: Hashable, Sendable { let name: String; let url: URL; let apiKey: String? }
  /// One tool call as it streams in: the first piece has the id and name, later pieces add argument text.
  struct ToolCallParts { var id = UUID().uuidString, name = "", arguments = "" }

  let configuration: Configuration
  init(configuration: Configuration) { self.configuration = configuration }

  nonisolated(nonsending) func respond(to request: LanguageModelExecutorGenerationRequest, model: ServerModel,
                                       streamingInto channel: LanguageModelExecutorGenerationChannel) async throws {
    var body: [String: Any] = ["model": configuration.name, "stream": true, "messages": Self.messages(request.transcript)]
    if !request.enabledToolDefinitions.isEmpty {
      body["tools"] = request.enabledToolDefinitions.map { d -> [String: Any] in
        let schema = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(d.parameters))) ?? [:]
        return ["type": "function", "function": ["name": d.name, "description": d.description, "parameters": schema]]
      }
    }
    var req = ServerModel.request(configuration.url.appendingPathComponent("chat/completions"), key: configuration.apiKey, timeout: 300)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (bytes, response) = try await URLSession.shared.bytes(for: req)
    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
      var text = ""
      for try await line in bytes.lines { text += line }
      throw ServerModelError(description: "\(configuration.name) at \(configuration.url.absoluteString): HTTP \(http.statusCode) \(text.prefix(300))")
    }
    var calls: [Int: ToolCallParts] = [:]
    for try await line in bytes.lines where line.hasPrefix("data:") {
      let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
      if payload == "[DONE]" { break }
      guard let chunk = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
      if let error = chunk["error"] { throw ServerModelError(description: "\(configuration.name): \(error)") }
      // Reasoning that a server streams separately (reasoning_content) is dropped: the window shows only the answer.
      guard let delta = (chunk["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any] else { continue }
      if let text = delta["content"] as? String, !text.isEmpty {
        await channel.send(.response(action: .appendText(text, tokenCount: Self.tokens(text))))
      }
      if let parts = delta["tool_calls"] as? [[String: Any]] { Self.merge(parts, into: &calls) }
    }
    for (_, c) in calls.sorted(by: { $0.key < $1.key }) {
      let args = c.arguments.isEmpty ? "{}" : c.arguments
      await channel.send(.toolCalls(action: .toolCall(id: c.id, name: c.name, action: .appendArguments(args, tokenCount: Self.tokens(args)))))
    }
  }

  /// The conversation as OpenAI-style chat messages. A tool's output answers the call with the same id.
  static func messages(_ transcript: Transcript) -> [[String: Any]] {
    transcript.compactMap { entry -> [String: Any]? in
      switch entry {
      case .instructions(let i): ["role": "system", "content": text(i.segments)]
      case .prompt(let p): ["role": "user", "content": text(p.segments)]
      case .response(let r): ["role": "assistant", "content": text(r.segments)]
      case .toolCalls(let c):
        ["role": "assistant", "content": "", "tool_calls": c.map { call -> [String: Any] in
          ["id": call.id, "type": "function", "function": ["name": call.toolName, "arguments": call.arguments.jsonString]]
        }]
      case .toolOutput(let o): ["role": "tool", "tool_call_id": o.id, "content": text(o.segments)]
      default: nil  // reasoning: the server does not need its own thoughts back
      }
    }
  }

  /// The text of a transcript entry. Shared with `CLIExecutor`.
  static func text(_ segments: [Transcript.Segment]) -> String {
    segments.map { s -> String in
      switch s {
      case .text(let t): t.content
      case .structure(let t): t.content.jsonString
      default: ""  // images: not sent
      }
    }.joined()
  }

  /// Adds streamed tool-call pieces, keyed by their index, to the calls gathered so far.
  static func merge(_ parts: [[String: Any]], into calls: inout [Int: ToolCallParts]) {
    for p in parts {
      let i = p["index"] as? Int ?? calls.count  // servers that send whole calls may omit the index
      var c = calls[i] ?? ToolCallParts()
      if let id = p["id"] as? String, !id.isEmpty { c.id = id }
      let f = p["function"] as? [String: Any]
      if let name = f?["name"] as? String, c.name.isEmpty { c.name = name }
      if let args = f?["arguments"] as? String { c.arguments += args }
      calls[i] = c
    }
  }

  // shortcut: a rough count, since servers do not report tokens per streamed piece. Only used for bookkeeping.
  static func tokens(_ s: String) -> Int { max(1, s.count / 3) }
}
