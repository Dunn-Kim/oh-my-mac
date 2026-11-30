# oh-my-mac

`siri`: a terminal CLI for Apple's on-device model (FoundationModels). One Swift module, no dependencies.

## Commands

```sh
make          # build ./siri
make test     # ./siri selftest: pure-logic checks, no model or network needed
make install  # symlink into ~/.local/bin
SIRI_DEBUG=1 ./siri   # also print what each tool returned to the model
```

## Where things live

Read the one file that owns the concern. Each file starts with a comment saying what it is for.

| To change… | File (under `Sources/siri/`) |
|---|---|
| Command-line arguments, startup banner, the prompt loop | `main.swift` |
| Slash commands (`/clear`, `/config`) | `Commands.swift` |
| A turn: system instructions, streaming, automatic follow-ups, context overflow. Also the shared `model` | `Chat.swift` |
| Colors, the `⎿` `!` `?` `●` lines, progress status | `Console/Console.swift` |
| How an answer is broken into lines | `Console/AnswerLayout.swift` |
| Keyboard input, Shift+Tab | `Console/Prompt.swift` |
| Permission modes, what asks for confirmation, the delete-command filter | `Permissions/Permissions.swift` |
| Reply language: detection, translation, the saved setting | `Language/ReplyLanguage.swift` |
| Which tools a session gets, the result size cap, per-call bookkeeping | `Tools/ToolSupport.swift` |
| `bash` `read` `write` `edit` | `Tools/FileTools.swift` |
| `web_search` `fetch` | `Tools/WebTools.swift` |
| HTTP, HTML to text, extracting facts from a page | `Tools/Web.swift` |
| `weather` | `Tools/WeatherTool.swift` |
| Built-in checks | `SelfTest.swift` |

## Rules

- Every tool body runs inside `ToolSupport.run { }` and calls `Permissions.refusal(...)` before it changes
  anything, runs anything, uses the network, or reads a file outside the project. Reading inside the project
  is the one ungated action. Why: that is the only place permission modes and call counting are applied.
- Styling and system lines go through `Console` (`style`, `dim`, `step`, `notice`, `status`). Code that prints
  directly must call `Console.clearStatus()` first, or go through one of those. Why: a leftover status line
  garbles the output, and piped output must stay free of escape codes.
- `Console.layout` must stay prefix-stable (see its comment). Why: answers are streamed. `make test` checks it.
- New tool: add the struct in `Tools/`, list it in `ToolSupport.tools(code:)`. Keep each session's set small:
  with seven tools at once the model stopped editing files.
- Wording of instructions sent to the model is behavior. Changing it needs a rerun of real sessions, not just `make test`.
- New pure logic (a parser, a filter, a formatter) gets a case in `SelfTest.swift`.
