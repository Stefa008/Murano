import AppKit

/// The user's preferences, stored in UserDefaults.
enum Settings {
    private static let defaults = UserDefaults.standard

    static var searchEngine: SearchEngine {
        get { SearchEngine.current }
        set { defaults.set(newValue.rawValue, forKey: SearchEngine.key) }
    }
    static var reopensTabs: Bool {
        get { defaults.object(forKey: "reopensTabs") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "reopensTabs") }
    }
    /// Seconds before a hidden tab sleeps. Negative means never.
    static var sleepAfter: Double {
        get { defaults.object(forKey: "sleepAfter") == nil ? 600 : defaults.double(forKey: "sleepAfter") }
        set { defaults.set(newValue, forKey: "sleepAfter") }
    }
    static var blocksTrackers: Bool {
        get { defaults.object(forKey: "blocksTrackers") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "blocksTrackers") }
    }
    /// Sites where the user turned the blocker off.
    static var unblockedSites: [String] {
        get { defaults.stringArray(forKey: "unblockedSites") ?? [] }
        set { defaults.set(newValue, forKey: "unblockedSites") }
    }
    /// Page zoom by site.
    static var zoom: [String: Double] {
        get { defaults.dictionary(forKey: "zoom") as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: "zoom") }
    }
    static var downloadFolder: URL {
        get {
            var isFolder: ObjCBool = false
            if let path = defaults.string(forKey: "downloadFolder"),
               FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
                return URL(fileURLWithPath: path)
            }
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        set { defaults.set(newValue.path, forKey: "downloadFolder") }
    }
}

final class SettingsWindow: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindow()

    private static let sleepChoices: [(title: String, seconds: Double)] = [
        ("After 5 minutes", 300), ("After 10 minutes", 600), ("After 30 minutes", 1800), ("After 1 hour", 3600), ("Never", -1),
    ]
    private let folder = NSPopUpButton()
    private let defaultButton = NSButton(title: "", target: nil, action: nil)

    private init() {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self

        let engine = popUp(SearchEngine.allCases.map(\.rawValue), #selector(setEngine(_:)))
        engine.selectItem(withTitle: Settings.searchEngine.rawValue)
        let sleep = popUp(Self.sleepChoices.map(\.title), #selector(setSleep(_:)))
        sleep.selectItem(at: Self.sleepChoices.firstIndex { $0.seconds == Settings.sleepAfter } ?? 1)
        let reopen = NSButton(checkboxWithTitle: "Reopen the tabs from last time", target: self, action: #selector(setReopen(_:)))
        reopen.state = Settings.reopensTabs ? .on : .off
        let block = NSButton(checkboxWithTitle: "Block common ads and trackers", target: self, action: #selector(setBlock(_:)))
        block.state = Settings.blocksTrackers ? .on : .off
        folder.target = self
        folder.action = #selector(setFolder(_:))
        showFolder()
        defaultButton.target = self
        defaultButton.action = #selector(makeDefault(_:))
        defaultButton.bezelStyle = .rounded
        let clear = NSButton(title: "Clear History…", target: nil, action: #selector(AppDelegate.clearHistory(_:)))
        let icon = NSButton(title: "Choose Icon…", target: nil, action: #selector(AppDelegate.chooseIcon(_:)))

        func row(_ title: String, _ control: NSView) -> [NSView] {
            if !title.isEmpty { control.setAccessibilityLabel(title) }
            return [NSTextField(labelWithString: title.isEmpty ? "" : title + ":"), control]
        }
        let grid = NSGridView(views: [
            row("Search with", engine), row("Default browser", defaultButton), row("App icon", icon),
            row("When Murano opens", reopen), row("Put hidden tabs to sleep", sleep), row("Save downloads to", folder),
            row("Privacy", block), row("", clear),
        ])
        // These buttons name themselves better than their row does.
        for control in [reopen, block, icon, defaultButton] { control.setAccessibilityLabel(nil) }
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 14
        grid.columnSpacing = 10
        grid.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 32),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -32),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func popUp(_ titles: [String], _ action: Selector) -> NSPopUpButton {
        let button = NSPopUpButton()
        button.addItems(withTitles: titles)
        button.target = self
        button.action = action
        return button
    }

    // Also runs when coming back from the system's "change default browser" question.
    func windowDidBecomeKey(_ notification: Notification) {
        let current = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let isDefault = current.flatMap(Bundle.init(url:))?.bundleIdentifier == Bundle.main.bundleIdentifier
        defaultButton.title = isDefault ? "Murano is your default browser" : "Make Murano the Default Browser"
        defaultButton.isEnabled = !isDefault
    }

    @objc private func setEngine(_ sender: NSPopUpButton) { Settings.searchEngine = SearchEngine.allCases[sender.indexOfSelectedItem] }
    @objc private func setSleep(_ sender: NSPopUpButton) { Settings.sleepAfter = Self.sleepChoices[sender.indexOfSelectedItem].seconds }
    @objc private func setReopen(_ sender: NSButton) { Settings.reopensTabs = sender.state == .on }

    @objc private func setBlock(_ sender: NSButton) {
        Settings.blocksTrackers = sender.state == .on
        Tab.all.forEach { $0.applyBlocker() }
    }

    private func showFolder() {
        folder.removeAllItems()
        folder.addItem(withTitle: FileManager.default.displayName(atPath: Settings.downloadFolder.path))
        folder.lastItem?.image = NSWorkspace.shared.icon(forFile: Settings.downloadFolder.path)
        folder.lastItem?.image?.size = NSSize(width: 16, height: 16)
        folder.menu?.addItem(.separator())
        folder.addItem(withTitle: "Other…")
    }

    @objc private func setFolder(_ sender: NSPopUpButton) {
        guard sender.indexOfSelectedItem == 2 else { return }
        sender.selectItem(at: 0)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.beginSheetModal(for: window!) { [weak self] in
            guard $0 == .OK, let url = panel.url else { return }
            Settings.downloadFolder = url
            self?.showFolder()
        }
    }

    @objc private func makeDefault(_ sender: Any?) {
        // macOS asks the user to confirm.
        if #available(macOS 12, *) {
            NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "http") { _ in }
        } else {
            LSSetDefaultHandlerForURLScheme("http" as CFString, Bundle.main.bundleIdentifier! as CFString)
        }
    }
}
