// siri: native CLI for Apple's on-device model.
//   siri [question]     chat session, or one question
//   siri code [task]    coding session in the current directory, or one task
//   siri selftest       run the built-in checks
import Foundation

var args = Array(CommandLine.arguments.dropFirst())
if args == ["selftest"] {
  runSelfTest()
  exit(0)
}
let code = args.first == "code"
if code { args.removeFirst() }

guard model.isAvailable else {
  print("On-device model unavailable: \(model.availability)")
  exit(1)
}
let chat = Chat(code: code)

if !args.isEmpty {
  await chat.ask(args.joined(separator: " "))
} else {
  if Console.tty {
    print(Console.style("1", "siri \(code ? "code" : "chat")")
      + Console.dim(" · \(model.variant.displayName) · context \(model.contextSize)"))
    print(Console.dim("Shift+Tab: mode (\(Mode.allCases.map(\.rawValue).joined(separator: " → ")))   "
      + "/clear: reset   /config: settings   Ctrl-D: quit"))
  }
  while let line = Console.readPrompt() {
    let q = line.trimmingCharacters(in: .whitespaces)
    if q.isEmpty || runCommand(q, chat: chat) { continue }
    await chat.ask(q)
  }
}
