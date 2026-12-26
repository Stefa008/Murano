import AppKit

/// Tells the user when a new version is on GitHub. Downloading and installing stay in their hands.
enum Updates {
    private static let page = URL(string: "https://api.github.com/repos/Stefa008/Murano/releases?per_page=10")!
    private static let defaults = UserDefaults.standard
    /// Keeps nothing on disk and sends no cookies.
    private static let session = URLSession(configuration: .ephemeral)

    static var isAutomatic: Bool {
        get { defaults.object(forKey: "checksForUpdates") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "checksForUpdates") }
    }

    /// At most once a day. Not on first launch: the app was just downloaded.
    static func checkIfDue() {
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date
        guard isAutomatic, last.map({ Date().timeIntervalSince($0) > 86_400 }) != false else { return }
        defaults.set(Date(), forKey: "lastUpdateCheck")
        if last != nil { check(quietly: true) }
    }

    /// Quietly means: no message when there is no news, and none twice about the same version.
    static func check(quietly: Bool) {
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
        session.dataTask(with: page) { data, response, _ in
            let answer = (response as? HTTPURLResponse)?.statusCode == 200 ? data : nil
            let result = Result { () throws -> Release? in
                guard let answer = answer else { throw URLError(.badServerResponse) }
                return try Release.newer(than: current, in: answer)
            }
            DispatchQueue.main.async { report(result, current: current, quietly: quietly) }
        }.resume()
    }

    private static func report(_ result: Result<Release?, Error>, current: String, quietly: Bool) {
        let alert = NSAlert()
        switch result {
        case .success(let release?):
            if quietly && defaults.string(forKey: "announcedVersion") == release.version { return }
            defaults.set(release.version, forKey: "announcedVersion")
            alert.messageText = tr("Murano %@ is available", release.version)
            alert.informativeText = tr("You have version %@.", current)
            alert.addButton(withTitle: tr("Go to Download"))
            alert.addButton(withTitle: tr("Later"))
            show(alert) { if $0 == .alertFirstButtonReturn { Tab.openInFront(release.html_url) } }
        case .success(nil):
            if quietly { return }
            alert.messageText = tr("Murano is up to date")
            alert.informativeText = tr("You have version %@.", current)
            show(alert)
        case .failure:
            if quietly { return }
            alert.messageText = tr("Couldn’t check for new versions")
            alert.informativeText = tr("Check your internet connection and try again.")
            show(alert)
        }
    }

    /// On a browser window when there is one, so the rest of the app stays usable.
    private static func show(_ alert: NSAlert, then done: @escaping (NSApplication.ModalResponse) -> Void = { _ in }) {
        // Not `mainWindow`: that is nil if the user moved to another app while waiting for the answer.
        if let window = NSApp.orderedWindows.first(where: { $0.windowController is Tab }), window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: done)
        } else {
            done(alert.runModal())
        }
    }
}
