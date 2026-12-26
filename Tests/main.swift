import Foundation

func check(_ input: String, _ expected: String?) {
    let got = destination(for: input)?.absoluteString
    if got != expected {
        print("FAIL \(input): got \(got ?? "nil"), expected \(expected ?? "nil")")
        exit(1)
    }
}

check("  ", nil)
check("apple.com", "https://apple.com")
check(" example.com/a?b=c#d ", "https://example.com/a?b=c#d")
check("http://example.com", "http://example.com")
check("localhost:3000/x", "http://localhost:3000/x")
check("192.168.1.1", "http://192.168.1.1")
check("[::1]:8080", "http://[::1]:8080")
check("3.14", "https://duckduckgo.com/?q=3.14")
check("c++ & rust", "https://duckduckgo.com/?q=c%2B%2B%20%26%20rust")
check("what is apple.com", "https://duckduckgo.com/?q=what%20is%20apple.com")
check("me@example.com", "https://duckduckgo.com/?q=me@example.com")
check("javascript:alert(1)", "https://duckduckgo.com/?q=javascript:alert(1)")
check("file:///etc/passwd", "https://duckduckgo.com/?q=file:///etc/passwd")

func expect(_ condition: Bool, _ what: String) {
    if !condition { print("FAIL \(what)"); exit(1) }
}
func name(_ s: String) -> String { displayName(for: URL(string: s)!) }
expect(name("https://www.apple.com/mac?x=1") == "apple.com", "https shows the site name")
expect(name("http://example.com/a") == "Not Secure — example.com", "http is flagged")
expect(name("http://localhost:3000/a") == "localhost:3000", "local servers are not flagged")
expect(name("https://apple.com@evil.com/") == "evil.com", "fake user names are not shown")
expect(name("about:blank") == "", "blank page is empty")

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let file = folder.appendingPathComponent("library.json")
let library = Library(file: file)
library.visited(URL(string: "https://news.example/swift")!, title: "Swift news")
library.visited(URL(string: "https://swift.org/")!, title: "Swift.org")
library.visited(URL(string: "https://user:pw@secret.example/")!, title: "Secret")
library.visited(URL(string: "about:blank")!, title: "Error")
library.visited(URL(string: "https://news.example/swift")!, title: "Swift news")
expect(library.history.map(\.title) == ["Swift news", "Swift.org"], "history is recent first, without duplicates or passwords")
expect(library.suggestions(for: "swift").map(\.title) == ["Swift.org", "Swift news"], "site names rank first")
expect(library.suggestions(for: "news swift").count == 1, "every word must match")
expect(library.suggestions(for: " ").isEmpty, "blank text suggests nothing")
expect(library.history(matching: "").count == 2 && library.history(matching: "org").map(\.title) == ["Swift.org"], "history search")
library.forget([URL(string: "https://swift.org/")!])
expect(library.history.map(\.title) == ["Swift news"], "one page can be forgotten")
library.toggleFavorite(Page(url: URL(string: "https://a.example/")!, title: "A"))
library.clearHistory()
let reopened = Library(file: file)
expect(reopened.favorites.map(\.title) == ["A"] && reopened.history.isEmpty, "favorites survive clearing history and relaunch")
try! Data("broken".utf8).write(to: file)
_ = Library(file: file)
expect(try! FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.contains("unreadable") }, "unreadable file is kept")
try! FileManager.default.removeItem(at: folder)
for engine in SearchEngine.allCases {
    UserDefaults.standard.set(engine.rawValue, forKey: SearchEngine.key)
    expect(destination(for: "a b")!.absoluteString.hasSuffix("?q=a%20b"), "\(engine.rawValue) receives the search")
}
UserDefaults.standard.removeObject(forKey: SearchEngine.key)

func releases(_ tags: String...) -> Data {
    let list = tags.map { "{\"tag_name\":\"\($0)\",\"html_url\":\"https://github.com/Stefa008/Murano/releases/tag/\($0)\"}" }
    return Data("[\(list.joined(separator: ","))]".utf8)
}
expect(try! Release.newer(than: "0.9.0", in: releases("v0.8.0", "v0.10.0", "v0.9.1"))?.version == "0.10.0", "the newest version is offered")
expect(try! Release.newer(than: "0.10.0", in: releases("v0.9.0", "v0.10.0")) == nil, "same or older versions are not offered")
let elsewhere = Data(#"[{"tag_name":"v9.0","html_url":"https://evil.example/"}]"#.utf8)
expect(try! Release.newer(than: "0.1", in: elsewhere) == nil, "only our own download page is offered")
expect((try? Release.newer(than: "0.1", in: Data(#"{"message":"Not Found"}"#.utf8))) == nil, "a wrong answer is an error")

// Every text in the code has a translation, with the same values to fill in, and none is left over.
func matches(_ pattern: String, _ text: String) -> [String] {
    let whole = NSRange(text.startIndex..., in: text)
    return try! NSRegularExpression(pattern: pattern).matches(in: text, range: whole).map { String(text[Range($0.range(at: $0.numberOfRanges - 1), in: text)!]) }
}
let sources = try! FileManager.default.contentsOfDirectory(atPath: "Sources").map { try! String(contentsOfFile: "Sources/" + $0, encoding: .utf8) }
let texts = Set(sources.flatMap { matches(#"\btr\("([^"]+)""#, $0) })
for language in ["it", "fr", "de", "es"] {
    let table = NSDictionary(contentsOfFile: "Languages/\(language).lproj/Localizable.strings") as! [String: String]
    expect(Set(table.keys) == texts, "\(language) differs: \(Set(table.keys).symmetricDifference(texts))")
    for (text, translation) in table {
        expect(matches("(%.)", text) == matches("(%.)", translation), "\(language) values in \(text)")
    }
}
print("Tests passed")
