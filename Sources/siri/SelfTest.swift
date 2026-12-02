import Foundation
import FoundationModels

/// `--selftest`: checks the logic behind language, web pages, the window, permissions, calendar and reminders, and models.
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
  // Permissions. Ask first asks every time. Auto asks once per kind of lookup in a conversation. Changes, and pages
  // at an address the model chose, ask every time in both modes.
  do {
    let c = Conversation.shared
    func waitFor(_ n: Int) async {
      for _ in 0..<200 where c.pending.count < n { try? await Task.sleep(for: .milliseconds(5)) }
    }
    /// One permission check, clicking `click` if it asks. Whether it asked, and whether the action may go ahead.
    func check(_ key: String, everyTime: Bool = false, click: Bool = true) async -> (asked: Bool, allowed: Bool) {
      let t = Task { await Permissions.refusal(key, key: key, everyTime: everyTime) }
      await waitFor(1)
      let asked = !c.pending.isEmpty
      if asked { c.answerPending(click) }
      return (asked, await t.value == nil)
    }
    Permissions.mode = .manual
    let m1 = await check("weather"), m2 = await check("weather"), m3 = await check("web", click: false)
    precondition(m1 == (true, true) && m2 == (true, true) && m3 == (true, false), "Ask first asks every time")
    // Two tools asking at once each get their own question, in order, and their own answer.
    let one = Task { await Permissions.refusal("one", key: "k1") }
    await waitFor(1)
    let two = Task { await Permissions.refusal("two", key: "k2") }
    await waitFor(2)
    precondition(c.pending.map(\.text) == ["one", "two"], "questions must wait in line, not replace each other")
    c.answerPending(false)
    c.answerPending(true)
    let (r1, r2) = (await one.value, await two.value)
    precondition(r1?.hasPrefix("The user did not allow this") == true && r2 == nil, "each question gets its own answer")
    Permissions.mode = .auto
    let a1 = await check("calendar", click: false), a2 = await check("calendar"), a3 = await check("calendar")
    precondition(a1 == (true, false) && a2 == (true, true) && a3 == (false, true), "auto asks once per lookup; a no is not kept")
    // Two lookups of one kind at the same moment share one question.
    let s1 = Task { await Permissions.refusal("web 1", key: "web") }
    await waitFor(1)
    let s2 = Task { await Permissions.refusal("web 2", key: "web") }
    try? await Task.sleep(for: .milliseconds(50))
    precondition(c.pending.map(\.text) == ["web 1"], "one question for two lookups of one kind")
    c.answerPending(true)
    let (sr1, sr2) = (await s1.value, await s2.value)
    precondition(sr1 == nil && sr2 == nil, "both go ahead on one yes")
    let w1 = await check("calendar-add", everyTime: true), w2 = await check("calendar-add", everyTime: true)
    precondition(w1 == (true, true) && w2 == (true, true), "auto mode asks before every change")
    Permissions.forgetApprovals()
    let a4 = await check("calendar")
    precondition(a4.asked, "New Chat forgets approvals")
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
  // Adding: a day with a time. The day still comes from `firstDay`, which knows weekends; no day means ask the user.
  func at(_ hour: Int, _ d: Date) -> Date { cal.date(bySettingHour: hour, minute: 0, second: 0, of: d)! }
  let three = CalendarTool.moment("내일 오후 3시")!, span = CalendarTool.moment("내일 3시부터 5시까지")!
  precondition(three.hasTime && three.date == at(15, day(1)) && span.date == at(15, day(1)) && span.duration == 7200)
  precondition(CalendarTool.moment("이번 주말 오후 3시")?.date == at(15, saturday) && CalendarTool.moment("tomorrow 9am")?.date == at(9, day(1)))
  let friday = CalendarTool.moment("금요일")!
  precondition(!friday.hasTime && cal.component(.weekday, from: friday.date) == 6 && friday.date == cal.startOfDay(for: friday.date))
  precondition(CalendarTool.moment("") == nil && CalendarTool.moment("회의") == nil, "no day: ask the user")
  // A time with no day is on the event's own day; 1 to 6 o'clock is afternoon unless the words say morning.
  precondition(CalendarTool.moment("3시로", on: at(10, day(3)))?.date == at(15, day(3)) && CalendarTool.moment("3시")?.date == at(15, today))
  precondition(CalendarTool.moment("새벽 3시")?.date == at(3, today) && CalendarTool.moment("오전 10시 반")?.date == at(10, today) + 1800)
  // The event the user means: either title holds the other.
  precondition(CalendarTool.matches("치과", "치과 예약") && CalendarTool.matches("팀 회의", "회의") && CalendarTool.matches("x", ""))
  precondition(!CalendarTool.matches("강남 치과", "치과 예약") && !CalendarTool.matches("", "치과"))
  // Changing: a new day keeps the time and the length; a new time keeps the length; an all-day event gets an hour.
  let nine = at(9, today)
  let toFriday = CalendarTool.moved(start: nine, end: nine + 1800, allDay: false, to: friday)
  precondition(toFriday.0 == at(9, friday.date) && toFriday.1 == toFriday.0 + 1800 && !toFriday.2)
  let toThree = CalendarTool.moved(start: nine, end: nine + 1800, allDay: false, to: three)
  precondition(toThree.0 == three.date && toThree.1 == three.date + 1800)
  let allDayToThree = CalendarTool.moved(start: today, end: today + 86399, allDay: true, to: three)
  precondition(allDayToThree.1 == three.date + 3600 && !allDayToThree.2)
  // Reminders: a due time is kept to the minute, a due day without one has no hour.
  precondition(RemindersTool.line(title: "우유", due: nil) == "우유" && RemindersTool.components(friday).hour == nil)
  precondition(RemindersTool.line(title: "우유", due: RemindersTool.components(three)).hasSuffix(" 15:00"))
  // The actions reach server and subscription models through the tool's JSON schema.
  let schema = String(decoding: try! JSONEncoder().encode(Transcript.ToolDefinition(tool: CalendarTool()).parameters), as: UTF8.self)
  precondition(["list", "add", "change", "delete"].allSatisfy(schema.contains), schema)
  // A promise to check, with no tool call, gets a follow-up. Answers and refusals do not.
  for r in ["내일 일정 확인해볼게요.", "내일 일정 확인해 드릴게요. 캘린더에서 찾아보겠습니다.", "일정을 가져오겠습니다.", "I'll check your calendar."] {
    precondition(Chat.onlyPromises(r), "promise: \(r)")
  }
  for r in ["내일 일정은 없습니다.", "일정을 확인할 수 없었습니다.", "서울은 맑고 10°C입니다."] {
    precondition(!Chat.onlyPromises(r), "answer: \(r)")
  }
  // A change claimed with no tool call gets a follow-up too: nothing was changed.
  for r in ["내일 치과 일정을 취소했습니다.", "취소 요청을 처리했습니다.", "알람을 맞췄어요.", "미리 알림에 추가해 드렸습니다.", "I've added it to your calendar."] {
    precondition(Chat.claimsDone(r), "claimed: \(r)")
  }
  for r in ["내일 일정은 없습니다.", "추가할 수 없었습니다.", "서울은 맑습니다."] { precondition(!Chat.claimsDone(r), "answer: \(r)") }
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
