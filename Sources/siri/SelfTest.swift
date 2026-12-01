import Foundation
import FoundationModels

/// `--selftest`: checks the logic behind language, web pages, the window, permissions, the calendar and local models.
/// Needs no model and no network.
@MainActor func runSelfTest() async {
  precondition(ReplyLanguage.detect("hi") == nil && ReplyLanguage.detect("ok") == nil, "short input must not be guessed")
  precondition(ReplyLanguage.detect("kfc 행사 메뉴를 알려줘") == "ko" && ReplyLanguage.detect("그럼 버거킹은?") == "ko")
  precondition(ReplyLanguage.detect("오늘 날씨를 알려줘") == "ko" && ReplyLanguage.detect("What is the weather like today?") == "en")
  precondition(ReplyLanguage.detect("KFC의 진행 중인 이벤트는 다음과 같습니다 ```print('hello world, this is code')```") == "ko")
  precondition(ReplyLanguage.differs("The capital of Korea is Seoul, a large city.", from: "ko"))
  precondition(!ReplyLanguage.differs("ok", from: "ko"), "unknown language is not a mismatch")
  precondition(Web.plainText("<p>a&amp;b</p><script>x()</script> <b>c</b>") == "a&b c")
  precondition(Web.captures("<a href=\"([^\"]+)\">(.*?)</a>", in: "<a href=\"u\">t</a>") == [["u", "t"]])
  precondition(ToolSupport.clip(String(repeating: "x", count: 5000)).count < 2200)
  // The window: a streamed answer stays one item however many snapshots arrive, and lines keep their order.
  do {
    let c = Conversation()
    let id = UUID()
    c.add(.user("q"))
    c.setAnswer("a", id: id)
    c.add(.step("tool", sub: false))
    c.setAnswer("ab", id: id)
    precondition(c.items.count == 3 && c.items[1].id == id)
    if case .answer(let text) = c.items[1].kind { precondition(text == "ab") } else { preconditionFailure("answer moved") }
  }
  // Permissions: auto never asks. Two tools asking at once each get their own question, in order, and their own
  // answer. A yes is remembered for the conversation.
  do {
    let c = Conversation.shared
    func waitFor(_ n: Int) async {
      for _ in 0..<200 where c.pending.count < n { try? await Task.sleep(for: .milliseconds(5)) }
    }
    Permissions.mode = .auto
    let auto = await Permissions.refusal("auto", key: "a")
    precondition(auto == nil)
    Permissions.mode = .manual
    let one = Task { await Permissions.refusal("one", key: "k1") }
    await waitFor(1)
    let two = Task { await Permissions.refusal("two", key: "k2") }
    await waitFor(2)
    precondition(c.pending.map(\.text) == ["one", "two"], "questions must wait in line, not replace each other")
    c.answerPending(false)
    c.answerPending(true)
    let (r1, r2) = (await one.value, await two.value)
    precondition(r1?.hasPrefix("The user did not allow this") == true && r2 == nil, "each question gets its own answer")
    let again = await Permissions.refusal("again", key: "k2")
    precondition(again == nil, "a yes is remembered")
    // An address the model chose is asked about every time, even in auto mode, and the yes is not remembered.
    Permissions.mode = .auto
    let fetch1 = Task { await Permissions.refusal("fetch: x", key: "fetch", everyTime: true) }
    await waitFor(1)
    precondition(c.pending.map(\.text) == ["fetch: x"], "auto mode must still ask before fetch")
    c.answerPending(true)
    let fetchAllowed = await fetch1.value
    let fetch2 = Task { await Permissions.refusal("fetch: y", key: "fetch", everyTime: true) }
    await waitFor(1)
    precondition(fetchAllowed == nil && c.pending.count == 1, "a yes for fetch must not be remembered")
    c.answerPending(false)
    _ = await fetch2.value
    Permissions.mode = .manual
    Permissions.forgetApprovals()
  }
  // Web pages are read in their own encoding: some Korean sites still send EUC-KR.
  let eucKR = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))
  let page = "<html><head><meta charset=\"euc-kr\"></head><body>서울 날씨</body></html>".data(using: eucKR)!
  precondition(Web.decode(page, charset: nil).contains("서울 날씨"), "charset from <meta>")
  precondition(Web.decode("한글".data(using: eucKR)!, charset: "EUC-KR") == "한글", "charset from the HTTP header")
  precondition(Web.decode(Data("한글".utf8), charset: nil) == "한글", "UTF-8 when nothing says otherwise")
  // Calendar: macOS reads the user's day words, in Korean and English. Checked against today's real date.
  let cal = Calendar.current
  let today = cal.startOfDay(for: Date())
  func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
  let sinceMonday = (cal.component(.weekday, from: today) + 5) % 7  // weekday: Sunday = 1
  let saturday = sinceMonday >= 5 ? today : day(5 - sinceMonday)
  for (words, start) in [("내일", day(1)), ("tomorrow", day(1)), ("다음 주", day(7 - sinceMonday)), ("이번 주", today),
                         ("", today), ("x", today), ("이번 주말", saturday), ("다음 주말", cal.date(byAdding: .day, value: 7, to: saturday)!),
                         ("2027-01-15", cal.date(from: DateComponents(year: 2027, month: 1, day: 15))!)] {
    let (from, to) = CalendarTool.window(firstDay: words, days: 7)
    precondition(from == start && cal.dateComponents([.day], from: from, to: to).day == 7, "calendar day for '\(words)'")
  }
  for words in ["다음 주 화요일", "next Tuesday"] {  // which Tuesday can depend on today's weekday: check only the kind
    let (from, _) = CalendarTool.window(firstDay: words, days: 1)
    precondition(cal.component(.weekday, from: from) == 3 && from > today && from <= day(13), "calendar day for '\(words)'")
  }
  let (_, oneDay) = CalendarTool.window(firstDay: "", days: 0)  // nonsense day counts are clamped to one day
  precondition(oneDay == day(1))
  let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: today)!
  let ev = CalendarTool.line(start: noon, end: noon.addingTimeInterval(3600), allDay: false, title: "치과", location: "강남")
  precondition(ev.hasSuffix(" 12:00-13:00 치과 (강남)"), ev)
  precondition(CalendarTool.line(start: noon, end: noon, allDay: true, title: "휴가", location: nil).hasSuffix(" all day 휴가"))
  // A promise to check, with no tool call, gets a follow-up. Answers and refusals do not.
  for r in ["내일 일정 확인해볼게요.", "내일 일정 확인해 드릴게요. 캘린더에서 찾아보겠습니다.", "일정을 가져오겠습니다.", "I'll check your calendar."] {
    precondition(Chat.onlyPromises(r), "promise: \(r)")
  }
  for r in ["내일 일정은 없습니다.", "일정을 확인할 수 없었습니다.", "서울은 맑고 10°C입니다."] {
    precondition(!Chat.onlyPromises(r), "answer: \(r)")
  }
  // An AI service gets the user's key as a bearer token; a local server gets no header at all.
  precondition(ServerModel.request(URL(string: "https://x/v1/models")!, key: "sk-1", timeout: 5)
    .value(forHTTPHeaderField: "Authorization") == "Bearer sk-1")
  precondition(ServerModel.request(URL(string: "http://localhost/v1/models")!, key: "", timeout: 5)
    .value(forHTTPHeaderField: "Authorization") == nil)
  // Subscription programs: the conversation and the app's tools become one prompt, and tool calls are read back.
  let cliCall = Transcript.ToolCall(id: "w1", toolName: "weather", arguments: try! GeneratedContent(json: #"{"city":"서울"}"#))
  let (cliSystem, cliPrompt) = CLIExecutor.prompt(Transcript(entries: [
    .instructions(.init(segments: [.text(.init(content: "Be brief."))], toolDefinitions: [])),
    .prompt(.init(segments: [.text(.init(content: "서울 날씨?"))])),
    .toolCalls(.init([cliCall])),
    .toolOutput(.init(id: "w1", toolName: "weather", segments: [.text(.init(content: "맑음 10°C"))])),
  ]), tools: [Transcript.ToolDefinition(tool: WeatherTool())])
  precondition(cliSystem.hasPrefix("Be brief.") && cliSystem.contains("- weather: ") && cliSystem.contains("<tool_call>"))
  precondition(cliPrompt.hasPrefix("User: 서울 날씨?") && cliPrompt.contains("Result of the tool weather: 맑음 10°C")
    && cliPrompt.hasSuffix("Assistant:"))
  let parsed = CLIExecutor.toolCalls(in: "sure\n<tool_call>{\"name\": \"weather\", \"arguments\": {\"city\": \"부산\"}}</tool_call>")
  precondition(parsed.count == 1 && parsed[0].name == "weather" && parsed[0].arguments.contains("부산"))
  precondition(CLIExecutor.toolCalls(in: "서울은 맑습니다.").isEmpty && CLIExecutor.toolCalls(in: "<tool_call>not json</tool_call>").isEmpty)
  // Local model: the conversation becomes chat messages, and a tool's output answers its call by id.
  let call = Transcript.ToolCall(id: "c1", toolName: "read", arguments: try! GeneratedContent(json: #"{"path":"a"}"#))
  let sent = ServerExecutor.messages(Transcript(entries: [
    .instructions(.init(segments: [.text(.init(content: "be brief"))], toolDefinitions: [])),
    .prompt(.init(segments: [.text(.init(content: "hi"))])),
    .toolCalls(.init([call])),
    .toolOutput(.init(id: "c1", toolName: "read", segments: [.text(.init(content: "x"))])),
    .response(.init(assetIDs: [], segments: [.text(.init(content: "done"))])),
  ]))
  precondition(sent.map { $0["role"] as? String } == ["system", "user", "assistant", "tool", "assistant"])
  precondition(sent[3]["tool_call_id"] as? String == "c1" && sent[4]["content"] as? String == "done")
  // Streamed tool calls arrive in pieces: id and name first, then argument text.
  var calls: [Int: ServerExecutor.ToolCallParts] = [:]
  ServerExecutor.merge([["index": 0, "id": "c1", "function": ["name": "read", "arguments": #"{"pa"#]]], into: &calls)
  ServerExecutor.merge([["index": 0, "function": ["arguments": #"th":"a"}"#]]], into: &calls)
  precondition(calls.count == 1 && calls[0]?.id == "c1" && calls[0]?.name == "read" && calls[0]?.arguments == #"{"path":"a"}"#)
  print("ok")
}
