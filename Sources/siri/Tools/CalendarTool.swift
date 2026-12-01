import EventKit
import Foundation
import FoundationModels

@Generable struct CalendarArgs {
  // Concrete examples here got copied: asked about 이번 주, the model passed "next Tuesday" from the list.
  @Guide(description: "The user's own words for the first day, copied exactly from the question. Empty if the user named no day")
  var firstDay: String
  @Guide(description: "How many days to list: 1 = that day only, 7 = a week") var days: Int
}

/// The user's calendar events, read only. The model passes the user's words for the day and macOS turns them into a
/// date: the model got relative dates ("다음 주 화요일") wrong when it counted days, and with a list of dates in its
/// instructions it answered from the list without reading the calendar.
struct CalendarTool: Tool {
  let name = "calendar"
  let description = "List the user's calendar events for some days. Read only."
  func call(arguments a: CalendarArgs) async throws -> String {
    await ToolSupport.run {
      let (start, end) = Self.window(firstDay: a.firstDay, days: a.days)
      // The model's words stay on the line: if it asked for the wrong day, the user sees why.
      let what = "calendar \"\(a.firstDay)\": \(Self.day.string(from: start)) to \(Self.day.string(from: end.addingTimeInterval(-1)))"
      if let no = await Permissions.refusal(what, key: "calendar") { return no }
      let store = EKEventStore()
      guard (try? await store.requestFullAccessToEvents()) == true else {
        Console.notice("no calendar access: allow Oh My Mac in System Settings → Privacy & Security → Calendars")
        return "Calendar access is not allowed. Tell the user to allow it in System Settings, Privacy & Security, Calendars."
      }
      let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        .sorted { $0.startDate < $1.startDate }
      guard !events.isEmpty else { return "No events from \(Self.day.string(from: start)) for \(a.days) day(s)." }
      return ToolSupport.clip(events.map {
        Self.line(start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, title: $0.title ?? "", location: $0.location)
      }.joined(separator: "\n"))
    }
  }

  /// Start of the first day and start of the day after the last, in the user's time zone. At least one day, at most 31.
  /// Words with no date in them (이번 주, this week, or nothing) mean today.
  static func window(firstDay words: String, days: Int) -> (Date, Date) {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let w = words.trimmingCharacters(in: .whitespaces).lowercased()
    let sinceMonday = (cal.component(.weekday, from: today) + 5) % 7  // weekday: Sunday = 1
    func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
    // The detector finds no date in weekends or in "next week" alone.
    let start: Date
    if w.contains("주말") || w.contains("weekend") {
      let saturday = sinceMonday >= 5 ? today : day(5 - sinceMonday)  // on the weekend itself: today
      start = w.contains("다음") || w.contains("next") ? cal.date(byAdding: .day, value: 7, to: saturday)! : saturday
    } else if ["다음 주", "다음주", "next week"].contains(w) {
      start = day(7 - sinceMonday)
    } else {
      start = cal.startOfDay(for: dates.firstMatch(in: w, range: NSRange(w.startIndex..., in: w))?.date ?? today)
    }
    return (start, cal.date(byAdding: .day, value: min(31, max(1, days)), to: start)!)
  }

  /// One event as one line, for example "2026-12-02 Wed 15:00-16:00 Dentist (Gangnam)".
  static func line(start: Date, end: Date, allDay: Bool, title: String, location: String?) -> String {
    let place = location.map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    return "\(day.string(from: start)) " + (allDay ? "all day" : "\(time.string(from: start))-\(time.string(from: end))")
      + " \(title)\(place)"
  }

  private static let day = formatter("yyyy-MM-dd EEE")
  private static let time = formatter("HH:mm")
  private static let dates = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    return f
  }
}
