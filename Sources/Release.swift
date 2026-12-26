import Foundation

/// The user's language for a text of the interface, which is itself the key. Missing ones show in English.
func tr(_ text: String) -> String { NSLocalizedString(text, comment: "") }
func tr(_ format: String, _ values: CVarArg...) -> String { String(format: tr(format), arguments: values) }

/// A version published on GitHub.
struct Release: Decodable {
    let tag_name: String
    let html_url: URL
    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }

    /// The newest release in GitHub's answer, if it is newer than the given version. Throws when the answer makes no sense.
    static func newer(than current: String, in answer: Data) throws -> Release? {
        try JSONDecoder().decode([Release].self, from: answer)
            // Only our own pages: the address is opened when the user clicks Download.
            .filter { $0.html_url.absoluteString.hasPrefix("https://github.com/Stefa008/Murano/releases/") }
            .filter { $0.version.compare(current, options: .numeric) == .orderedDescending }
            .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }
}
