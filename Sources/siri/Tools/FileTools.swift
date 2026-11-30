import Foundation
import FoundationModels

// Tools of a `siri code` session: bash, read, write, edit. All paths are relative to the current directory.

private func resolve(_ path: String) -> URL {
  URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
}

private func insideProject(_ url: URL) -> Bool {
  let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).standardizedFileURL.path
  return url.path == root || url.path.hasPrefix(root + "/")
}

/// Prefixes every line, for showing a diff.
private func marked(_ sign: String, _ text: String) -> String {
  text.split(separator: "\n", omittingEmptySubsequences: false).map { "\(sign) \($0)" }.joined(separator: "\n")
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
    try await ToolSupport.run {
      if Permissions.mode == .auto, Permissions.deletes(a.command) {
        Console.step("bash: \(a.command)")
        Console.notice("blocked: auto mode does not run commands that delete files", color: "31")
        return "Blocked: commands that delete files are not allowed in auto mode. Do not retry with another delete command."
      }
      if let no = Permissions.refusal("bash: \(a.command)", key: "bash " + a.command, kind: .shell) { return no }
      Console.status("running command…")
      let p = Process(), pipe = Pipe()
      p.executableURL = URL(fileURLWithPath: "/bin/zsh")
      p.arguments = ["-c", a.command]
      p.standardOutput = pipe
      p.standardError = pipe
      p.standardInput = FileHandle.nullDevice
      try p.run()
      let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      p.waitUntilExit()
      return ToolSupport.clip("exit code \(p.terminationStatus)\n\(out)")
    }
  }
}

struct ReadTool: Tool {
  let name = "read"
  let description = "Read one text file. To list a directory use bash with ls."
  func call(arguments a: ReadArgs) async throws -> String {
    await ToolSupport.run {
      let url = resolve(a.path)
      if insideProject(url) { Console.step("read: \(a.path)") }
      else if let no = Permissions.refusal("read outside project: \(url.path)", key: "read " + url.path, kind: .read) { return no }
      do { return ToolSupport.clip(try String(contentsOf: url, encoding: .utf8)) } catch { return "Error: \(error.localizedDescription)" }
    }
  }
}

struct WriteTool: Tool {
  let name = "write"
  let description = "Create or overwrite a file with the given content."
  func call(arguments a: WriteArgs) async throws -> String {
    await ToolSupport.run {
      let url = resolve(a.path)
      let preview = "write: \(url.path) (\(a.content.count) chars)\n\(a.content.prefix(600))"
      if let no = Permissions.refusal(preview, key: "change " + url.path, kind: .edit) { return no }
      do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try a.content.write(to: url, atomically: true, encoding: .utf8)
        return "Wrote \(a.path)."
      } catch { return "Error: \(error.localizedDescription)" }
    }
  }
}

struct EditTool: Tool {
  let name = "edit"
  let description = "Replace one exact piece of text in an existing file."
  func call(arguments a: EditArgs) async throws -> String {
    await ToolSupport.run {
      let url = resolve(a.path)
      // Checking the old text means reading the file, so a file outside the project needs the same yes as `read`.
      if !insideProject(url),
         let no = Permissions.refusal("read outside project: \(url.path)", key: "read " + url.path, kind: .read) { return no }
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "Error: cannot read \(a.path)." }
      guard !a.old.isEmpty, text.components(separatedBy: a.old).count == 2 else {
        return "Error: old text must appear exactly once in \(a.path). Read the file and copy the text exactly."
      }
      let diff = "edit: \(url.path)\n\(marked("-", a.old))\n\(marked("+", a.new))"
      if let no = Permissions.refusal(diff, key: "change " + url.path, kind: .edit) { return no }
      do {
        try text.replacingOccurrences(of: a.old, with: a.new).write(to: url, atomically: true, encoding: .utf8)
        return "Edited \(a.path)."
      } catch { return "Error: \(error.localizedDescription)" }
    }
  }
}
