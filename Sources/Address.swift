import Foundation

/// Turns what the user typed in the address bar into a URL: an address if it looks like one, otherwise a web search.
func destination(for input: String) -> URL? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return nil }
    return address(text) ?? search(text)
}

private func address(_ text: String) -> URL? {
    if text.contains(where: \.isWhitespace) { return nil }
    let lower = text.lowercased()
    // Only web schemes: pasted "javascript:" or "file:" text must never run or open.
    if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
        guard let url = URL(string: text), url.host?.isEmpty == false else { return nil }
        return url
    }
    guard let parts = URLComponents(string: "https://" + text), parts.user == nil,
          let host = parts.host, !host.isEmpty else { return nil }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    let isIP = host.contains(":") || (labels.count == 4 && labels.allSatisfy { UInt8($0) != nil })
    // Local servers rarely have a certificate.
    if host.lowercased() == "localhost" || isIP { return URL(string: "http://" + text) }
    guard labels.count > 1, labels.allSatisfy({ !$0.isEmpty }),
          let tld = labels.last, tld.count > 1, tld.contains(where: \.isLetter) else { return nil }
    return parts.url
}

enum SearchEngine: String, CaseIterable {
    case duckDuckGo = "DuckDuckGo", google = "Google", bing = "Bing", brave = "Brave Search", ecosia = "Ecosia"

    static let key = "searchEngine"
    static var current: SearchEngine { UserDefaults.standard.string(forKey: key).flatMap(SearchEngine.init) ?? .duckDuckGo }

    fileprivate var address: String {
        switch self {
        case .duckDuckGo: return "https://duckduckgo.com/"
        case .google: return "https://www.google.com/search"
        case .bing: return "https://www.bing.com/search"
        case .brave: return "https://search.brave.com/search"
        case .ecosia: return "https://www.ecosia.org/search"
        }
    }
}

private func search(_ text: String) -> URL? {
    var parts = URLComponents(string: SearchEngine.current.address)!
    parts.queryItems = [URLQueryItem(name: "q", value: text)]
    // URLComponents leaves "+" alone, but servers read it as a space.
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return parts.url
}

/// What the address bar shows while not editing: the site's name, which is what tells a real site from a fake one.
func displayName(for url: URL) -> String {
    if url.isFileURL { return url.lastPathComponent }
    guard let host = url.host, url.scheme == "https" || url.scheme == "http" else {
        return url.absoluteString == "about:blank" ? "" : url.absoluteString
    }
    let name = (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + (url.port.map { ":\($0)" } ?? "")
    let isLocal = ["localhost", "127.0.0.1", "::1"].contains(host)
    return url.scheme == "https" || isLocal ? name : tr("Not Secure — %@", name)
}
