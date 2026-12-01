import FoundationModels
import SwiftUI

/// Entry point. Instead of opening the app:
///   --selftest        runs the built-in checks and quits
///   --ask "question"  runs one turn without a window and prints every line it would show. Permission questions are
///                     answered no, so nothing is read or sent; the lines still show which tool the model chose.
///                     For rerunning real sessions after changing the instructions.
@main enum Main {
  static func main() {
    let args = CommandLine.arguments
    if args.contains("--selftest") {
      Task { @MainActor in
        await runSelfTest()
        exit(0)
      }
      dispatchMain()
    }
    if let i = args.firstIndex(of: "--ask"), i + 1 < args.count {
      Task { @MainActor in
        Conversation.shared.headless = true
        await startUp()
        await chat.ask(args[i + 1])
        DispatchQueue.main.async {  // after every line the turn queued
          for item in Conversation.shared.items { print(item.kind) }
          exit(0)
        }
      }
      dispatchMain()
    }
    OhMyMacApp.main()
  }
}

/// One chat window, plus Settings (⌘,).
struct OhMyMacApp: App {
  init() { Task { await startUp() } }

  var body: some Scene {
    Window("Oh My Mac", id: "chat") { ChatView() }
      .defaultSize(width: 640, height: 720)
    Settings { SettingsView() }
  }
}

/// Saved settings (reply language, model), in ~/Library/Preferences/oh-my-mac.siri.plist.
let settings = UserDefaults(suiteName: "oh-my-mac.siri")!

/// The one conversation the window shows.
@MainActor let chat = Chat()

/// Picks the model at launch: the saved model if its server answers, else Apple's. A subscription program is not
/// checked here: that would spend the subscription at every launch. If it fails, the first answer says why.
@MainActor func startUp() async {
  if let cli = CLIModel.saved {
    model = cli
  } else if let mine = ServerModel.saved {
    if (try? await ServerModel.downloaded(at: mine.url, key: mine.apiKey))?.contains(mine.name) == true {
      model = mine
    } else {
      Console.notice("\(mine.name) is not available at \(mine.url.absoluteString): using Apple's model. "
        + "Start the server, or choose another model in Settings.")
    }
  }
  if !(model is ServerModel), !appleModel.isAvailable {
    Console.notice("On-device model unavailable: \(appleModel.availability). Choose another model in Settings (⌘,).",
                   error: true)
  }
  Conversation.shared.modelLabel = modelLabel()
}

/// Switches the model (nil: Apple's) and saves the choice. Starts a new conversation: the old one was held by the
/// previous model's session.
@MainActor func use(_ next: (any LanguageModel)?) {
  ServerModel.saved = next as? ServerModel
  CLIModel.saved = next as? CLIModel
  model = next ?? appleModel
  newConversation()
  Conversation.shared.modelLabel = modelLabel()
}

/// Forgets the conversation and the approvals given in it.
@MainActor func newConversation() {
  chat.reset()
  Permissions.forgetApprovals()
  Conversation.shared.items = []
}
