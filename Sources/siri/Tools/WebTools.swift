import Foundation
import FoundationModels

// Web tools of a chat session: web_search and fetch. Page handling lives in Web.swift.

@Generable struct SearchArgs {
  @Guide(description: "Search keywords, including the place or person the user means") var query: String
  @Guide(description: "What the user wants to know, as a full question") var question: String
}
@Generable struct FetchArgs {
  @Guide(description: "Full URL starting with https://") var url: String
  @Guide(description: "What the user wants to know from this page") var question: String
}

struct SearchTool: Tool {
  let name = "web_search"
  let description = "Search the web for news, prices or facts and read the top pages. Returns search results plus facts found on those pages. Not for weather: use the weather tool."
  func call(arguments a: SearchArgs) async throws -> String {
    await ToolSupport.run {
      var c = URLComponents(string: "https://html.duckduckgo.com/html/")!
      c.queryItems = [URLQueryItem(name: "q", value: a.query)]
      let what = "web search (DuckDuckGo, then opens the top results): \(a.query)"
      if let no = await Permissions.refusal(what, key: "web") { return no }
      Console.status("searching…")
      guard let html = try? await Web.get(c.url!) else { return "Error: search request failed." }
      let titles = Web.captures("class=\"result__a\" href=\"([^\"]+)\"[^>]*>(.*?)</a>", in: html)
      let snippets = Web.captures("class=\"result__snippet\"[^>]*>(.*?)</a>", in: html)
      var lines: [String] = [], links: [String] = []
      for (i, r) in zip(titles, snippets).prefix(5).enumerated() {
        // DuckDuckGo wraps the target as /l/?uddg=<encoded url>
        let link = URLComponents(string: "https:" + r.0[0])?.queryItems?.first { $0.name == "uddg" }?.value ?? r.0[0]
        links.append(link)
        lines.append("\(i + 1). \(Web.plainText(r.0[1])): \(Web.plainText(r.1[0]))")
      }
      guard !lines.isEmpty else { return "No results." }
      // Snippets alone rarely hold the answer, and the model tends to reply with just a link.
      // So read the first two pages here and hand back the facts, not URLs.
      var facts: [String] = []
      for link in links.prefix(2) {
        guard let url = URL(string: link), let page = try? await Web.get(url) else { continue }
        Console.step("reading \(url.host ?? link)", sub: true)
        let found = await Web.extract(from: Web.plainText(page), answering: a.question, maxChunks: 2)
        if !found.hasPrefix("Nothing") { facts.append("From \(url.host ?? link):\n\(found)") }
      }
      return Console.debug(ToolSupport.clip("Search results:\n" + lines.joined(separator: "\n")
        + (facts.isEmpty ? "" : "\n\nFacts found on the pages:\n" + facts.joined(separator: "\n"))))
    }
  }
}

struct FetchTool: Tool {
  let name = "fetch"
  let description = "Open one web page (for example a search result URL) and return the parts that answer the question."
  func call(arguments a: FetchArgs) async throws -> String {
    await ToolSupport.run {
      guard let url = URL(string: a.url), url.scheme == "https" || url.scheme == "http", url.host != nil else {
        return "Error: not a valid http(s) URL."
      }
      if let no = await Permissions.refusal("fetch: \(url.absoluteString)", key: "fetch", everyTime: true) { return no }
      Console.status("loading page…")
      guard let html = try? await Web.get(url) else { return "Error: could not load the page." }
      return Console.debug(await Web.extract(from: Web.plainText(html), answering: a.question))
    }
  }
}
