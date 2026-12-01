import EventKit
import Foundation
import FoundationModels

// EventKit tools: calendar (events) and reminders, on every account the Calendar and Reminders apps show (iCloud,
// Google, Exchange…). Reading asks like any lookup; adding, changing or deleting asks every time, showing the item.
// Days and times come from the user's words, read by macOS: the model got relative dates ("다음 주 화요일") wrong when
// it counted days, and with a list of dates in its instructions it answered from the list without reading the calendar.
// To change or delete, the model names the item by its day and a word of its title and the tool finds it: asked to
// list first and pass a number, the on-device model never called the tool.

@Generable enum EditAction { case list, add, change, delete }

@Generable struct CalendarArgs {
  @Guide(description: "list to read events; add, change or delete to edit one") var action: EditAction
  // Concrete examples here got copied: asked about 이번 주, the model passed "next Tuesday" from the list.
  @Guide(description: "The user's own words for the day of the events, with the time if the user gave one, copied exactly from the question. Empty if the user named none")
  var when: String
  @Guide(description: "list: how many days to list, 1 = that day only, 7 = a week") var days: Int
  @Guide(description: "add: the new event's title. change or delete: a word from the title of the event the user means")
  var title: String
  @Guide(description: "change: the user's own words for the new day or time. Empty to keep it") var newWhen: String
  @Guide(description: "change: the new title. Empty to keep it") var newTitle: String
}

struct CalendarTool: Tool {
  let name = "calendar"
  let description = "List, add, change or delete the user's calendar events."

  /// One store for the app's life, as Apple advises.
  nonisolated(unsafe) static let store = EKEventStore()

  func call(arguments a: CalendarArgs) async throws -> String {
    await ToolSupport.run {
      switch a.action {
      case .list: await list(firstDay: a.when, days: a.days)
      case .add: await add(title: a.title.trimmingCharacters(in: .whitespaces), when: a.when)
      case .change, .delete: await edit(a)
      }
    }
  }

  private func list(firstDay words: String, days: Int) async -> String {
    let (start, end) = Self.window(firstDay: words, days: days)
    // The model's words stay on the line: if it asked for the wrong day, the user sees why.
    let what = "calendar \"\(words)\": \(Self.span(start, end))"
    if let no = await Permissions.refusal(what, key: "calendar") { return no }
    if let no = await Self.access(.event) { return no }
    let events = Self.events(from: start, to: end)
    guard !events.isEmpty else { return "No events from \(Self.day.string(from: start)) for \(days) day(s)." }
    return ToolSupport.clip(events.map { Self.line($0) }.joined(separator: "\n"))
  }

  private func add(title: String, when words: String) async -> String {
    guard !title.isEmpty else { return "Ask the user for the event's title first." }
    guard let m = Self.moment(words) else { return "Could not read a day from \"\(words)\". Ask the user for the day and time." }
    let end = m.hasTime ? m.date.addingTimeInterval(m.duration > 0 ? m.duration : 3600) : m.date
    let what = "calendar add: " + Self.line(start: m.date, end: end, allDay: !m.hasTime, title: title, location: nil)
    if let no = await Permissions.refusal(what, key: "calendar-add", everyTime: true) { return no }
    if let no = await Self.access(.event) { return no }
    guard let target = Self.store.defaultCalendarForNewEvents else { return "There is no calendar to add events to." }
    let e = EKEvent(eventStore: Self.store)
    (e.title, e.startDate, e.endDate, e.isAllDay, e.calendar) = (title, m.date, end, !m.hasTime, target)
    do { try Self.store.save(e, span: .thisEvent) } catch { return "Error: the event was not added: \(error.localizedDescription)" }
    return "Added to the calendar \(target.title): " + Self.line(e)
  }

  private func edit(_ a: CalendarArgs) async -> String {
    // Finding the event reads the calendar, so it asks like a list; the change itself asks again, showing the event.
    let target = Self.moment(a.when)
    let start = target.map { Calendar.current.startOfDay(for: $0.date) } ?? Calendar.current.startOfDay(for: Date())
    let end = Calendar.current.date(byAdding: .day, value: target == nil ? 31 : 1, to: start)!
    let words = a.title.trimmingCharacters(in: .whitespaces)
    let verb = a.action == .delete ? "delete" : "change"
    if let no = await Permissions.refusal("calendar \(verb), finding \"\(words)\": \(Self.span(start, end))", key: "calendar") { return no }
    if let no = await Self.access(.event) { return no }
    var found = Self.events(from: start, to: end).filter { Self.matches($0.title ?? "", words) }
    if let t = target, t.hasTime, found.contains(where: { $0.startDate == t.date }) { found = found.filter { $0.startDate == t.date } }
    guard let e = found.first else { return "No event matching \"\(words)\" from \(Self.span(start, end)). Tell the user." }
    guard found.count == 1 else {
      return ToolSupport.clip("Several events match. Ask the user which one they mean, by its day and time:\n"
        + found.map { Self.line($0) }.joined(separator: "\n"))
    }
    if a.action == .delete {
      if let no = await Permissions.refusal("calendar delete: " + Self.line(e), key: "calendar-delete", everyTime: true) { return no }
      do { try Self.store.remove(e, span: .thisEvent) } catch { return "Error: the event was not deleted: \(error.localizedDescription)" }
      return "Deleted: " + Self.line(e)
    }
    let newTitle = a.newTitle.trimmingCharacters(in: .whitespaces)
    let newWords = a.newWhen.trimmingCharacters(in: .whitespaces)
    guard !newTitle.isEmpty || !newWords.isEmpty else { return "Nothing to change: ask the user for the new day, time or title." }
    var (from, to, allDay) = (e.startDate!, e.endDate!, e.isAllDay)
    if !newWords.isEmpty {
      guard let m = Self.moment(newWords, on: from) else { return "Could not read a day from \"\(newWords)\". Ask the user." }
      (from, to, allDay) = Self.moved(start: from, end: to, allDay: allDay, to: m)
    }
    let title = newTitle.isEmpty ? e.title ?? "" : newTitle
    let what = "calendar change: \(Self.line(e)) → " + Self.line(start: from, end: to, allDay: allDay, title: title, location: e.location)
    if let no = await Permissions.refusal(what, key: "calendar-change", everyTime: true) { return no }
    (e.title, e.startDate, e.endDate, e.isAllDay) = (title, from, to, allDay)
    do { try Self.store.save(e, span: .thisEvent) } catch { return "Error: the event was not changed: \(error.localizedDescription)" }
    return "Changed to: " + Self.line(e)
  }

  private static func events(from start: Date, to end: Date) -> [EKEvent] {
    store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).sorted { $0.startDate < $1.startDate }
  }

  private static func span(_ start: Date, _ end: Date) -> String {
    "\(day.string(from: start)) to \(day.string(from: end.addingTimeInterval(-1)))"
  }

  /// Whether a title is the one the user's words mean: either holds the other ("치과" and "치과 예약").
  static func matches(_ title: String, _ words: String) -> Bool {
    words.isEmpty || !title.isEmpty && (title.localizedCaseInsensitiveContains(words) || words.localizedCaseInsensitiveContains(title))
  }

  /// An event moved to the day (and time) the user named. A day alone keeps the time of day and the length;
  /// a time without an end keeps the length, or takes an hour for an all-day event.
  static func moved(start: Date, end: Date, allDay: Bool, to m: Moment) -> (Date, Date, Bool) {
    let length = end.timeIntervalSince(start)
    if m.hasTime { return (m.date, m.date.addingTimeInterval(m.duration > 0 ? m.duration : allDay ? 3600 : length), false) }
    let t = Calendar.current.dateComponents([.hour, .minute], from: start)
    let moved = Calendar.current.date(bySettingHour: t.hour!, minute: t.minute!, second: 0, of: m.date)!
    return (moved, moved.addingTimeInterval(length), allDay)
  }

  /// nil once access is granted, else what to tell the model. macOS asks the user the first time.
  static func access(_ type: EKEntityType) async -> String? {
    let before = EKEventStore.authorizationStatus(for: type)
    let granted = (try? await (type == .event ? store.requestFullAccessToEvents() : store.requestFullAccessToReminders())) == true
    if granted {
      if before != .fullAccess { store.reset() }  // a store made before access was granted sees no calendars
      return nil
    }
    let (word, pane) = type == .event ? ("calendar", "Calendars") : ("reminders", "Reminders")
    Console.notice("no \(word) access: allow Oh My Mac in System Settings → Privacy & Security → \(pane)")
    return "\(pane) access is not allowed. Tell the user to allow it in System Settings, Privacy & Security, \(pane)."
  }

  /// Start of the first day and start of the day after the last, in the user's time zone. At least one day, at most 31.
  /// Words with no day in them (이번 주, this week, or nothing) mean today.
  static func window(firstDay words: String, days: Int) -> (Date, Date) {
    let start = firstDay(words) ?? Calendar.current.startOfDay(for: Date())
    return (start, Calendar.current.date(byAdding: .day, value: min(31, max(1, days)), to: start)!)
  }

  /// The start of the day the words name, or nil when they name none.
  static func firstDay(_ words: String) -> Date? {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let w = words.trimmingCharacters(in: .whitespaces).lowercased()
    let sinceMonday = (cal.component(.weekday, from: today) + 5) % 7  // weekday: Sunday = 1
    func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
    // The detector finds no date in weekends or in "next week" alone.
    if w.contains("주말") || w.contains("weekend") {
      let saturday = sinceMonday >= 5 ? today : day(5 - sinceMonday)  // on the weekend itself: today
      return w.contains("다음") || w.contains("next") ? cal.date(byAdding: .day, value: 7, to: saturday)! : saturday
    }
    if ["다음 주", "다음주", "next week"].contains(w) { return day(7 - sinceMonday) }
    return dates.firstMatch(in: w, range: NSRange(w.startIndex..., in: w))?.date.map { cal.startOfDay(for: $0) }
  }

  /// A day, and the time on it when the words give one ("내일 오후 3시", "금요일 10시부터 11시 반까지").
  struct Moment { let date: Date; let hasTime: Bool; let duration: TimeInterval }

  /// The day and time the words name. A time with no day ("3시로") is on `base`'s day, or today.
  /// Nil when the words name neither.
  static func moment(_ words: String, on base: Date? = nil) -> Moment? {
    let cal = Calendar.current
    let w = words.trimmingCharacters(in: .whitespaces).lowercased()
    let clock = #"(오전|오후|아침|저녁|밤|새벽|낮)?\s*\d{1,2}\s*(시(\s*\d{1,2}\s*분|\s*반)?|:\d{2}\s*(am|pm|a\.m\.?|p\.m\.?)?|(am|pm|a\.m\.?|p\.m\.?))"#
    let hasTime = w.range(of: clock, options: .regularExpression) != nil
    // The day is read with the times taken out: given "3시" alone the detector answers today.
    let dayWords = w.replacingOccurrences(of: clock, with: " ", options: .regularExpression)
    guard let day = firstDay(dayWords) ?? (hasTime ? cal.startOfDay(for: base ?? Date()) : nil) else { return nil }
    guard hasTime, let m = dates.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)), let at = m.date else {
      return Moment(date: day, hasTime: false, duration: 0)
    }
    var t = cal.dateComponents([.hour, .minute], from: at)
    // shortcut: "3시" with no day reads as 03:00; appointments that early are rare, so 1 to 6 o'clock means afternoon
    // unless the words say 오전, 새벽 or am. The Allow bar shows the time either way.
    if (1...6).contains(t.hour!), w.range(of: #"오전|새벽|am|a\.m"#, options: .regularExpression) == nil { t.hour! += 12 }
    return Moment(date: cal.date(bySettingHour: t.hour!, minute: t.minute!, second: 0, of: day)!, hasTime: true, duration: m.duration)
  }

  static func line(_ e: EKEvent) -> String {
    line(start: e.startDate, end: e.endDate, allDay: e.isAllDay, title: e.title ?? "", location: e.location)
  }

  /// One event as one line, for example "2026-12-02 Wed 15:00-16:00 Dentist (Gangnam)".
  static func line(start: Date, end: Date, allDay: Bool, title: String, location: String?) -> String {
    let place = location.map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    return "\(day.string(from: start)) " + (allDay ? "all day" : "\(time.string(from: start))-\(time.string(from: end))")
      + " \(title)\(place)"
  }

  static let day = formatter("yyyy-MM-dd EEE")
  static let time = formatter("HH:mm")
  private static let dates = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    return f
  }
}

// A separate action for done: told to change it with done set, the model deleted the reminder instead.
@Generable enum ReminderAction { case list, add, change, complete, delete }

@Generable struct RemindersArgs {
  @Guide(description: "list to read open reminders; add a new one; complete one the user has done; change or delete one")
  var action: ReminderAction
  @Guide(description: "add: what to remind of. change, complete or delete: a word from the reminder the user means") var title: String
  @Guide(description: "add: the user's own words for when it is due, copied exactly from the question. Empty if the user gave no day or time")
  var when: String
  @Guide(description: "change: the new text. Empty to keep it") var newTitle: String
  @Guide(description: "change: the user's own words for the new due day or time. Empty to keep it") var newWhen: String
}

/// Reminders, which also serve as alarms: one due at a time alerts the user at that time.
struct RemindersTool: Tool {
  let name = "reminders"
  let description = "List, add, complete, change or delete the user's reminders (to-dos). A reminder with a time alerts the user then, so use it for alarms too."

  private var store: EKEventStore { CalendarTool.store }

  func call(arguments a: RemindersArgs) async throws -> String {
    await ToolSupport.run {
      switch a.action {
      case .list: await list()
      case .add: await add(a)
      case .change, .complete, .delete: await edit(a)
      }
    }
  }

  /// The open reminders, soonest due first; nil with the refusal when not allowed.
  private func open(_ what: String) async -> (reminders: [EKReminder], refusal: String?) {
    if let no = await Permissions.refusal(what, key: "reminders") { return ([], no) }
    if let no = await CalendarTool.access(.reminder) { return ([], no) }
    let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
    let found = await withCheckedContinuation { done in store.fetchReminders(matching: predicate) { done.resume(returning: $0 ?? []) } }
    return (found.sorted { Self.dueDate($0.dueDateComponents) < Self.dueDate($1.dueDateComponents) }, nil)
  }

  private func list() async -> String {
    let (open, refusal) = await open("reminders: open ones")
    if let refusal { return refusal }
    guard !open.isEmpty else { return "No open reminders." }
    return ToolSupport.clip(open.map { Self.line($0) }.joined(separator: "\n"))
  }

  private func add(_ a: RemindersArgs) async -> String {
    let title = a.title.trimmingCharacters(in: .whitespaces)
    guard !title.isEmpty else { return "Ask the user what to remind them of." }
    var due: CalendarTool.Moment?
    if !a.when.trimmingCharacters(in: .whitespaces).isEmpty {
      due = CalendarTool.moment(a.when)
      guard due != nil else { return "Could not read a day from \"\(a.when)\". Ask the user when it is due." }
    }
    let what = "reminders add: " + Self.line(title: title, due: due.map(Self.components))
    if let no = await Permissions.refusal(what, key: "reminders-add", everyTime: true) { return no }
    if let no = await CalendarTool.access(.reminder) { return no }
    guard let target = store.defaultCalendarForNewReminders() else { return "There is no reminders list to add to." }
    let r = EKReminder(eventStore: store)
    (r.title, r.calendar) = (title, target)
    Self.setDue(due, of: r)
    do { try store.save(r, commit: true) } catch { return "Error: the reminder was not added: \(error.localizedDescription)" }
    return "Added to the list \(target.title): " + Self.line(r)
  }

  private func edit(_ a: RemindersArgs) async -> String {
    let words = a.title.trimmingCharacters(in: .whitespaces)
    let (open, refusal) = await open("reminders \(a.action), finding \"\(words)\"")
    if let refusal { return refusal }
    let found = open.filter { CalendarTool.matches($0.title ?? "", words) }
    guard let r = found.first else { return "No open reminder matching \"\(words)\". Tell the user." }
    guard found.count == 1 else {
      return ToolSupport.clip("Several reminders match. Ask the user which one they mean:\n" + found.map { Self.line($0) }.joined(separator: "\n"))
    }
    let before = Self.line(r)
    if a.action == .delete {
      if let no = await Permissions.refusal("reminders delete: " + before, key: "reminders-delete", everyTime: true) { return no }
      do { try store.remove(r, commit: true) } catch { return "Error: the reminder was not deleted: \(error.localizedDescription)" }
      return "Deleted: " + before
    }
    let done = a.action == .complete  // only marks it done: text and due day stay as they are
    let newTitle = done ? "" : a.newTitle.trimmingCharacters(in: .whitespaces)
    let newWords = done ? "" : a.newWhen.trimmingCharacters(in: .whitespaces)
    guard !newTitle.isEmpty || !newWords.isEmpty || done else { return "Nothing to change: ask the user what to change." }
    var moment: CalendarTool.Moment?
    if !newWords.isEmpty {
      let base = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
      moment = CalendarTool.moment(newWords, on: base)
      guard moment != nil else { return "Could not read a day from \"\(newWords)\". Ask the user when it is due." }
    }
    let title = newTitle.isEmpty ? r.title ?? "" : newTitle
    let after = Self.line(title: title, due: moment.map(Self.components) ?? r.dueDateComponents) + (done ? ", done" : "")
    if let no = await Permissions.refusal("reminders \(a.action): \(before) → \(after)", key: "reminders-change", everyTime: true) { return no }
    r.title = title
    if moment != nil { Self.setDue(moment, of: r) }
    if done { r.isCompleted = true }
    do { try store.save(r, commit: true) } catch { return "Error: the reminder was not changed: \(error.localizedDescription)" }
    return "Changed to: " + after
  }

  /// Sets the due day, and an alert at the due time when there is one. Replaces the earlier alerts.
  private static func setDue(_ m: CalendarTool.Moment?, of r: EKReminder) {
    r.dueDateComponents = m.map(components)
    r.alarms?.forEach(r.removeAlarm)
    if let m, m.hasTime { r.addAlarm(EKAlarm(absoluteDate: m.date)) }
  }

  static func components(_ m: CalendarTool.Moment) -> DateComponents {
    Calendar.current.dateComponents(m.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: m.date)
  }

  private static func dueDate(_ c: DateComponents?) -> Date { c.flatMap { Calendar.current.date(from: $0) } ?? .distantFuture }

  static func line(_ r: EKReminder) -> String { line(title: r.title ?? "", due: r.dueDateComponents) }

  /// One reminder as one line, for example "Buy milk, due 2026-12-02 Wed 07:00".
  static func line(title: String, due: DateComponents?) -> String {
    guard let due, let date = Calendar.current.date(from: due) else { return title }
    return "\(title), due \(CalendarTool.day.string(from: date))" + (due.hour == nil ? "" : " \(CalendarTool.time.string(from: date))")
  }
}
