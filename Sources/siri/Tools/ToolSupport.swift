import Foundation
import FoundationModels

/// Shared by every tool: call counting, result size limit, and the tools a conversation gets.
enum ToolSupport {
  nonisolated(unsafe) static var calls = 0  // bumped by every tool, to tell acting from talking
  static let cap = 2000  // max chars of a tool result fed back to the model (context is ~8k tokens)

  /// Keep this list short: with 16 tools the on-device model picked the wrong one where 8 worked.
  static func tools() -> [any Tool] { [WeatherTool(), CalendarTool(), RemindersTool(), SearchTool(), FetchTool()] }

  /// Wraps a tool body: counts the call, and shows "thinking…" again once the tool hands back to the model.
  static func run(_ body: () async throws -> String) async rethrows -> String {
    calls += 1
    defer { Console.status("thinking…") }
    return try await body()
  }

  static func clip(_ s: String) -> String {
    s.count <= cap ? s : String(s.prefix(cap)) + "\n[truncated: \(s.count) chars total]"
  }
}
