import Foundation
import FoundationModels

@Generable struct WeatherArgs {
  @Guide(description: "City name. Empty string means the user's current location.") var city: String
}

/// Weather from wttr.in as ready-made lines, so the model relays numbers instead of interpreting search results.
struct WeatherTool: Tool {
  let name = "weather"
  let description = "Get current weather plus today's and tomorrow's forecast for a city, or for the user's location when city is empty."
  func call(arguments a: WeatherArgs) async throws -> String {
    await ToolSupport.run {
      let city = a.city.trimmingCharacters(in: .whitespaces)
      let path = city.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
      let what = "weather (wttr.in): \(city.isEmpty ? "current location, found from your IP address" : city)"
      if let no = Permissions.refusal(what, key: "weather", kind: .net) { return no }
      Console.status("getting weather…")
      var req = URLRequest(url: URL(string: "https://wttr.in/\(path)?format=j1")!, timeoutInterval: 15)
      req.setValue("curl/8", forHTTPHeaderField: "User-Agent")
      guard let (data, _) = try? await URLSession.shared.data(for: req),
            let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let now = (d["current_condition"] as? [[String: Any]])?.first,
            let today = (d["weather"] as? [[String: Any]])?.first else {
        return "Error: weather service did not return data for '\(city)'."
      }
      func first(_ v: Any?) -> String { ((v as? [[String: Any]])?.first?["value"] as? String) ?? "" }
      func s(_ o: [String: Any], _ k: String) -> String { o[k] as? String ?? "?" }
      func day(_ label: String, _ w: [String: Any]) -> String {
        let rain = (w["hourly"] as? [[String: Any]])?.compactMap { Int($0["chanceofrain"] as? String ?? "") }.max() ?? 0
        return "\(label) (\(s(w, "date"))): 최저 \(s(w, "mintempC"))°C, 최고 \(s(w, "maxtempC"))°C, 강수확률 최대 \(rain)%."
      }
      let days = d["weather"] as? [[String: Any]] ?? []
      let place = city.isEmpty ? first((d["nearest_area"] as? [[String: Any]])?.first?["areaName"]) : city
      // Labels are Korean and each day is its own line: with English labels the model swapped today and tomorrow.
      return "\(place) 날씨.\n현재: \(first(now["weatherDesc"])), 기온 \(s(now, "temp_C"))°C, 체감 \(s(now, "FeelsLikeC"))°C, "
        + "습도 \(s(now, "humidity"))%, 바람 \(s(now, "windspeedKmph")) km/h.\n"
        + day("오늘", today) + (days.count > 1 ? "\n" + day("내일", days[1]) : "")
    }
  }
}
