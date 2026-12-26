import Foundation

struct Page: Codable, Equatable {
    var url: URL
    var title: String
    var icon: Data?
    var visited: Date?
}

/// History and favorites, kept in one file on this Mac.
final class Library {
    static let shared = Library(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Murano/library.json"))

    private struct Contents: Codable {
        var history: [Page] = []
        var favorites: [Page] = []
    }
    private let file: URL
    private var contents = Contents()
    /// Most recent first.
    var history: [Page] { contents.history }
    var favorites: [Page] { contents.favorites }

    init(file: URL) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            contents = try JSONDecoder().decode(Contents.self, from: data)
        } catch {
            // Keep the unreadable file: the next save would erase the user's favorites.
            let backup = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
        }
    }

    func visited(_ url: URL, title: String) {
        // Addresses with a password in them must not be written down.
        guard ["http", "https"].contains(url.scheme), url.user == nil, url.password == nil else { return }
        contents.history.removeAll { $0.url == url }
        contents.history.insert(Page(url: url, title: title, visited: Date()), at: 0)
        // shortcut: the whole file is rewritten on every visit, move to SQLite if history must hold more than this.
        contents.history = Array(contents.history.prefix(1000))
        save()
    }

    func isFavorite(_ url: URL) -> Bool { favorites.contains { $0.url == url } }

    func toggleFavorite(_ page: Page) {
        if isFavorite(page.url) { contents.favorites.removeAll { $0.url == page.url } } else { contents.favorites.append(page) }
        save()
    }

    /// Adds the pages that are not favorites yet, at the end. Returns how many.
    func addFavorites(_ pages: [Page]) -> Int {
        let known = Set(favorites.map(\.url))
        let new = pages.filter { !known.contains($0.url) }
        contents.favorites += new
        save()
        return new.count
    }

    func removeFavorites(_ urls: Set<URL>) {
        contents.favorites.removeAll { urls.contains($0.url) }
        save()
    }

    func renameFavorite(_ url: URL, to title: String) {
        guard let index = favorites.firstIndex(where: { $0.url == url }) else { return }
        contents.favorites[index].title = title
        save()
    }

    /// Moves the pages, keeping their order, in front of the one now at the given position.
    func moveFavorites(_ urls: Set<URL>, before index: Int) {
        let moved = favorites.filter { urls.contains($0.url) }
        let split = favorites.prefix(index).filter { !urls.contains($0.url) }.count
        contents.favorites.removeAll { urls.contains($0.url) }
        contents.favorites.insert(contentsOf: moved, at: split)
        save()
    }

    func forget(_ urls: Set<URL>) {
        contents.history.removeAll { urls.contains($0.url) }
        save()
    }

    func clearHistory() {
        contents.history = []
        save()
    }

    /// Pages containing every typed word. Sites whose name starts with the text come first, then favorites, then recent pages.
    func suggestions(for text: String, limit: Int = 6) -> [Page] {
        let words = text.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        var seen = Set<URL>()
        let found = (favorites + history).filter { matches($0, words) && seen.insert($0.url).inserted }
        let isSite = { (page: Page) in displayName(for: page.url).lowercased().hasPrefix(words[0]) }
        return Array((found.filter(isSite) + found.filter { !isSite($0) }).prefix(limit))
    }

    /// All of them if the text is blank.
    func pages(_ pages: [Page], matching text: String) -> [Page] {
        let words = text.lowercased().split(separator: " ")
        return pages.filter { matches($0, words) }
    }

    private func matches(_ page: Page, _ words: [Substring]) -> Bool {
        let haystack = (page.title + " " + page.url.absoluteString).lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(contents).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { NSLog("Murano could not save history and favorites: \(error)") }
    }
}
