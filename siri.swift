// Native CLI for Apple's on-device model. No Claude Code, no bridge.
// Build: xcrun swiftc -O siri.swift -o siri
//   siri [question]        chat (interactive without a question; /clear resets, Ctrl-D quits)
//   siri code [task]       coding agent: may read, write, edit files and run shell commands.
//                          Every write, edit, shell command and read outside the directory asks y/n.
import Foundation
import FoundationModels

nonisolated(unsafe) var toolCalls = 0  // bumped by every tool, to tell acting from talking
let cap = 2000  // max chars of a tool result fed back to the model (context is ~8k tokens)

/// Asks on the terminal. No terminal (piped input) means no approval: the action is refused.
func approved(_ what: String) -> Bool {
  guard isatty(STDIN_FILENO) != 0 else { print("\n[denied, no terminal to confirm] \(what)"); return false }
  print("\n\(what)\nAllow? [y/N] ", terminator: "")
  fflush(stdout)
  return readLine()?.lowercased().hasPrefix("y") ?? false
}

func resolve(_ path: String) -> URL {
  URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
}

func insideProject(_ url: URL) -> Bool {
  let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).standardizedFileURL.path
  return url.path == root || url.path.hasPrefix(root + "/")
}

func clip(_ s: String) -> String {
  s.count <= cap ? s : String(s.prefix(cap)) + "\n[truncated: \(s.count) chars total. Use bash with grep or sed -n to see a part.]"
}

@Generable struct BashArgs { @Guide(description: "Shell command to run in the project directory") var command: String }
@Generable struct ReadArgs { @Guide(description: "File path relative to the project directory") var path: String }
@Generable struct WriteArgs {
  @Guide(description: "File path relative to the project directory") var path: String
  @Guide(description: "Full new content of the file") var content: String
}
@Generable struct EditArgs {
  @Guide(description: "File path relative to the project directory") var path: String
  @Guide(description: "Exact text currently in the file") var old: String
  @Guide(description: "Text to replace it with") var new: String
}

struct BashTool: Tool {
  let name = "bash"
  let description = "Run a shell command in the project directory and return its output."
  func call(arguments a: BashArgs) async throws -> String {
    toolCalls += 1
    guard approved("⏺ bash: \(a.command)") else { return "The user denied this command." }
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-c", a.command]
    p.standardOutput = pipe
    p.standardError = pipe
    p.standardInput = FileHandle.nullDevice
    try p.run()
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return clip("exit code \(p.terminationStatus)\n\(out)")
  }
}

struct ReadTool: Tool {
  let name = "read"
  let description = "Read one text file. To list a directory use bash with ls."
  func call(arguments a: ReadArgs) async throws -> String {
    toolCalls += 1
    let url = resolve(a.path)
    if insideProject(url) { print("\n⏺ read: \(a.path)") }
    else if !approved("⏺ read outside project: \(url.path)") { return "The user denied reading this file." }
    do { return clip(try String(contentsOf: url, encoding: .utf8)) } catch { return "Error: \(error.localizedDescription)" }
  }
}

struct WriteTool: Tool {
  let name = "write"
  let description = "Create or overwrite a file with the given content."
  func call(arguments a: WriteArgs) async throws -> String {
    toolCalls += 1
    let url = resolve(a.path)
    guard approved("⏺ write: \(url.path) (\(a.content.count) chars)\n\(a.content.prefix(600))") else { return "The user denied this write." }
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try a.content.write(to: url, atomically: true, encoding: .utf8)
      return "Wrote \(a.path)."
    } catch { return "Error: \(error.localizedDescription)" }
  }
}

struct EditTool: Tool {
  let name = "edit"
  let description = "Replace one exact piece of text in an existing file."
  func call(arguments a: EditArgs) async throws -> String {
    toolCalls += 1
    let url = resolve(a.path)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "Error: cannot read \(a.path)." }
    guard !a.old.isEmpty, text.components(separatedBy: a.old).count == 2 else {
      return "Error: old text must appear exactly once in \(a.path). Read the file and copy the text exactly."
    }
    guard approved("⏺ edit: \(url.path)\n- \(a.old)\n+ \(a.new)") else { return "The user denied this edit." }
    do {
      try text.replacingOccurrences(of: a.old, with: a.new).write(to: url, atomically: true, encoding: .utf8)
      return "Edited \(a.path)."
    } catch { return "Error: \(error.localizedDescription)" }
  }
}

var args = Array(CommandLine.arguments.dropFirst())
let code = args.first == "code"
if code { args.removeFirst() }

let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
guard model.isAvailable else {
  print("On-device model unavailable: \(model.availability)")
  exit(1)
}
let instructions = code
  ? "You are a coding agent working inside a project directory. Use the tools to inspect and change files, "
    + "one call at a time. Give file paths relative to the project directory. Read a file before editing it. "
    + "Make every change yourself with the tools: never ask the user to confirm and never just describe the fix. "
    + "When the task is done, reply with a short final answer."
  : "You are a helpful assistant on this Mac. Always reply in the language of the user's latest message: "
    + "Korean question, Korean answer. English question, English answer. "
    + "You know the current date and time: \(Date().formatted(date: .complete, time: .shortened)). "
    + "Answer general knowledge, math, conversions, writing and coding questions normally and fully. "
    + "You are not connected to the internet. If asked for weather, news, live prices or scores, "
    + "tell the user in their language that you cannot check live information. Do not make up such facts."
let tools: [any Tool] = code ? [BashTool(), ReadTool(), WriteTool(), EditTool()] : []
@MainActor func fresh() -> LanguageModelSession { LanguageModelSession(model: model, tools: tools, instructions: instructions) }
var session = fresh()

@MainActor func ask(_ prompt: String, nudged: Bool = false) async {
  let before = toolCalls
  var reply = ""
  do {
    var shown = 0
    for try await part in session.streamResponse(to: prompt) {
      let text = part.content  // cumulative snapshot; print only the new tail
      print(text.dropFirst(shown), terminator: "")
      fflush(stdout)
      shown = text.count
      reply = text
    }
    print()
    // The model often prints a code block and claims the change is made without calling a tool.
    // ponytail: one automatic retry keyed on a code fence; a planner/checklist loop is the real fix
    if code, !nudged, toolCalls == before, reply.contains("```") {
      print("[no tool was used, asking the model to apply it]")
      await ask("You only described it. Nothing was changed or run. Do it now by calling the tools.", nudged: true)
    }
  } catch {
    let e = "\(error)"
    if e.lowercased().contains("context") {
      // ponytail: full reset on overflow; summarize old turns instead if long sessions matter
      session = fresh()
      print("\n[context \(model.contextSize) tokens full: conversation reset, ask again]")
    } else {
      print("\n[error] \(e)")
    }
  }
}

if !args.isEmpty {
  await ask(args.joined(separator: " "))
} else {
  let tty = isatty(STDIN_FILENO) != 0
  if tty { print("\(model.variant.displayName), context \(model.contextSize), \(code ? "code" : "chat") mode. /clear resets, Ctrl-D quits.") }
  while true {
    if tty { print("> ", terminator: ""); fflush(stdout) }
    guard let line = readLine() else { break }
    let q = line.trimmingCharacters(in: .whitespaces)
    if q.isEmpty { continue }
    if q == "/clear" { session = fresh(); continue }
    await ask(q)
  }
}
