import Foundation

/// The bookmarks file every browser can export and import: a web page with one link for each bookmark.
enum Bookmarks {
    static func read(_ html: String) -> [Page] {
        let link = try! NSRegularExpression(pattern: #"<a\s[^>]*?href="([^"]*)"[^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
        var seen = Set<URL>()
        return link.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            let part = { decode(String(html[Range(match.range(at: $0), in: html)!])) }
            // Leaves out bookmarks that run scripts, and addresses with a password in them.
            guard let url = URL(string: part(1)), ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil,
                  url.user == nil, seen.insert(url).inserted else { return nil }
            return Page(url: url, title: part(2).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func write(_ pages: [Page]) -> String {
        "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n"
            + pages.map { "<DT><A HREF=\"\(encode($0.url.absoluteString))\">\(encode($0.title))</A>\n" }.joined() + "</DL><p>\n"
    }

    // The ampersand goes first when writing and last when reading, so "&amp;lt;" stays "&lt;".
    private static let entities = [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")]
    private static func encode(_ text: String) -> String { entities.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) } }
    private static func decode(_ text: String) -> String { entities.reversed().reduce(text) { $0.replacingOccurrences(of: $1.1, with: $1.0) } }
}
