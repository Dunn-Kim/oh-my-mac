# oh-my-mac

**Oh My Mac**: a macOS assistant app (SwiftUI) whose model the user brings: Apple's on-device model
(FoundationModels), a local LLM or an AI service API key (OpenAI-compatible), or a subscription through the
official Claude Code / Codex CLI. The app owns the tools, permissions and language handling; any model plugs in
through the `LanguageModel` protocol. One Swift module, no dependencies, no Xcode project.

## Commands

```sh
make          # build "Oh My Mac.app" (swiftc + Info.plist, ad hoc signed)
make test     # the app binary with --selftest: pure-logic checks, no model or network needed
make run      # open the built app
make install  # copy into ~/Applications
SIRI_DEBUG=1 "Oh My Mac.app/Contents/MacOS/OhMyMac"   # also show what each tool returned to the model
"Oh My Mac.app/Contents/MacOS/OhMyMac" --ask "이번 주 일정 알려줘"   # one turn, no window: prints every line.
                                      # Permission questions are answered no, so it shows the tool chosen and its
                                      # arguments without reading or sending anything.
```

Building needs full Xcode. With only Command Line Tools the `@Generable` macros fail
(`plugin for module 'FoundationModelsMacros' not found`); prefix `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

## Where things live

Read the one file that owns the concern. Each file starts with a comment saying what it is for.

| To change… | File (under `Sources/siri/`) |
|---|---|
| Entry point, `--selftest`, `--ask`, saved `settings`, the model chosen at launch, switching model, New Chat | `App/OhMyMacApp.swift` |
| The chat window: messages, permission bar, input, Stop, toolbar | `App/ChatView.swift` |
| The Settings window: reply language, model | `App/SettingsView.swift` |
| A turn: system instructions, streaming, follow-ups (promise only, change claimed without a tool, link only), context overflow. The shared `model` | `Chat.swift` |
| Every line the window shows (`step`, `notice`, `info`, `answer`, `status`), the permission question | `Console/Console.swift` |
| Permission modes (Ask first, Auto), what asks for confirmation | `Permissions/Permissions.swift` |
| Reply language: detection, translation, the saved setting | `Language/ReplyLanguage.swift` |
| The bring-your-own-model bridge (local LLM or AI service, OpenAI-compatible API), API key in the keychain | `Model/ServerModel.swift` |
| Subscription models through `claude -p` / `codex exec`: prompt-based tool calls, the locked-down process | `Model/CLIModel.swift` |
| Which tools a session gets, the result size cap, per-call bookkeeping | `Tools/ToolSupport.swift` |
| `calendar` `reminders` (EventKit): list, add, change, delete; reading the user's day and time words | `Tools/CalendarTool.swift` |
| `web_search` `fetch` | `Tools/WebTools.swift` |
| HTTP, HTML to text, extracting facts from a page | `Tools/Web.swift` |
| `weather` | `Tools/WeatherTool.swift` |
| Bundle id, privacy usage strings | `Info.plist` |
| Built-in checks | `SelfTest.swift` |

## Rules

- Every tool body runs inside `ToolSupport.run { }` and awaits `Permissions.refusal(...)` before it changes
  anything, uses the network, or reads private data (calendar, reminders). Anything that changes the user's data, or
  sends to an address the model chose, passes `everyTime: true`: asked in both modes, never remembered. Lookups ask
  every time in Ask first and once per conversation in Auto. Refusals tell the model it got no result: before that
  it guessed.
  Why: that is the only place permission modes and call counting are applied.
- Everything shown in the window goes through `Console`. Tools call it from any thread; it queues each change
  onto the main thread in order. Why: lines must appear in the order things happened.
- Anything in the instructions that changes over time (the date) belongs in `Chat.Setup`, which the framework
  re-reads for every request. Why: a conversation stays open for days, and a date line in the prompt was
  repeated at the top of answers.
- A tool that needs a date takes the user's own words for it and turns them into a date in code (`NSDataDetector`
  reads Korean and English). Why: the model counted days wrong; with a date list in the instructions it answered
  from the list without calling the tool; and concrete examples in a `@Guide` were copied as the answer.
- A tool that changes an existing item takes the user's words for it (its day, a word of its title) and finds it
  in code; several matches go back as a list to ask about. Why: asked to list first and pass a number, the on-device
  model never called the tool. A change asks again, showing the item it found.
- New tool: add the struct in `Tools/`, list it in `ToolSupport.tools()`. Keep the set small: with 16 tools the
  on-device model picked the wrong tool for requests it handled with 8. A tool that reads private data needs a usage string in
  `Info.plist`.
- Wording of instructions sent to the model is behavior. Changing it needs a rerun of real sessions (`--ask`, a few
  runs per question), not just `make test`.
- New pure logic (a parser, a filter, a formatter) gets a case in `SelfTest.swift`.
