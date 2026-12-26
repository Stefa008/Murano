import AppKit
import WebKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Before any link that launched the app is opened, so the link gets its own tab in front.
    func applicationWillFinishLaunching(_ notification: Notification) {
        Blocker.load { Tab.all.forEach { $0.applyBlocker() } }
        Tab.restoreSession()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Tab.all.isEmpty { newWindow(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if let icon = AppIcon.saved { icon.apply(); icon.applyToFile() } else { chooseIcon(nil) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.filter { ["http", "https", "file"].contains($0.scheme?.lowercased()) }.forEach(Tab.openInFront)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if Tab.all.isEmpty { newWindow(nil) }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Downloads.shared.isActive || confirmQuit() else { return .terminateCancel }
        Tab.saveSession()
        Tab.isQuitting = true
        return .terminateNow
    }

    private func confirmQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = tr("Quit and cancel downloads?")
        alert.informativeText = tr("Some downloads are still in progress.")
        alert.addButton(withTitle: tr("Keep Downloading"))
        alert.addButton(withTitle: tr("Quit"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc func newWindow(_ sender: Any?) { Tab.openWindow() }
    @objc func newPrivateWindow(_ sender: Any?) { Tab.openWindow(store: .nonPersistent()) }
    @objc func clearHistory(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = tr("Clear history and website data?")
        alert.informativeText = tr("Murano forgets the pages you visited and signs you out of websites. Favorites stay. This can’t be undone.")
        alert.addButton(withTitle: tr("Clear")).hasDestructiveAction = true
        alert.addButton(withTitle: tr("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Library.shared.clearHistory()
        Settings.zoom = [:]
        Tab.forgetClosed()
        PagesWindow.history.reload()
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {}
    }

    func applicationDidBecomeActive(_ notification: Notification) { Updates.checkIfDue() }
    @objc func checkForUpdates(_ sender: Any?) { Updates.check(quietly: false) }
    @objc func showSettings(_ sender: Any?) { SettingsWindow.shared.showWindow(sender) }
    @objc func showHistory(_ sender: Any?) { PagesWindow.history.showWindow(sender) }
    @objc func showFavorites(_ sender: Any?) { PagesWindow.favorites.showWindow(sender) }
    @objc func openFavorite(_ sender: NSMenuItem) { (sender.representedObject as? URL).map(Tab.openInFront) }
    @objc func reportProblem(_ sender: Any?) { Tab.openInFront(URL(string: "https://github.com/Stefa008/Murano/issues/new?template=report.yml")!) }

    @objc func openFile(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html, .webArchive, .pdf, .image, .movie, .audio, .text]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { panel.urls.forEach(Tab.openInFront) }
    }

    @objc func importFavorites(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html]
        panel.message = tr("Choose the bookmarks file exported from your other browser. In Safari: File, Export. In Chrome: Bookmark Manager, Export.")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let alert = NSAlert()
        do {
            let pages = Bookmarks.read(String(decoding: try Data(contentsOf: file), as: UTF8.self))
            let added = Library.shared.addFavorites(pages)
            alert.messageText = pages.isEmpty ? tr("No bookmarks found in this file") : tr("Favorites added: %d", added)
            if added < pages.count { alert.informativeText = tr("Already there: %d", pages.count - added) }
        } catch {
            alert.messageText = error.localizedDescription
        }
        Tab.all.forEach { $0.startPage?.reload() }
        PagesWindow.favorites.reload()
        alert.runModal()
    }

    @objc func exportFavorites(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = tr("Favorites")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do { try Data(Bookmarks.write(Library.shared.favorites).utf8).write(to: file, options: .atomic) } catch { NSApp.presentError(error) }
    }

    @objc func reopenClosedTab(_ sender: Any?) { Tab.reopenClosed() }

    @objc func chooseIcon(_ sender: Any?) { IconPicker().run() }
    // Reached only when no browser window handles it first.
    @objc func openNewTab(_ sender: Any?) { newWindow(sender) }
}

/// The first favorites, under the commands of the Favorites menu.
extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.filter { $0.representedObject is URL }.forEach(menu.removeItem)
        // shortcut: 30 of them, the rest are in the Favorites window.
        for page in Library.shared.favorites.prefix(30) {
            let title = page.title.isEmpty ? displayName(for: page.url) : page.title
            let item = NSMenuItem(title: title.count > 60 ? title.prefix(59) + "…" : title, action: #selector(openFavorite(_:)), keyEquivalent: "")
            item.representedObject = page.url
            item.image = page.icon.flatMap(NSImage.init(data:)) ?? NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
        }
    }
}

func makeMenu() -> NSMenu {
    let bar = NSMenu()
    func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem()
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }
    func item(_ title: String, _ action: Selector, _ key: String = "",
              _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
    func hidden(_ item: NSMenuItem) -> NSMenuItem {
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }
    _ = menu("Murano", [
        item(tr("About Murano"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        item(tr("Check for Updates…"), #selector(AppDelegate.checkForUpdates(_:))),
        .separator(),
        item(tr("Settings…"), #selector(AppDelegate.showSettings(_:)), ","),
        item(tr("Choose Icon…"), #selector(AppDelegate.chooseIcon(_:))),
        .separator(),
        item(tr("Hide Murano"), #selector(NSApplication.hide(_:)), "h"),
        item(tr("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        item(tr("Show All"), #selector(NSApplication.unhideAllApplications(_:))),
        .separator(),
        item(tr("Quit Murano"), #selector(NSApplication.terminate(_:)), "q"),
    ])
    _ = menu(tr("File"), [
        item(tr("New Tab"), #selector(Tab.openNewTab(_:)), "t"),
        item(tr("New Window"), #selector(AppDelegate.newWindow(_:)), "n"),
        item(tr("New Private Window"), #selector(AppDelegate.newPrivateWindow(_:)), "n", [.command, .shift]),
        item(tr("Open Location…"), #selector(Tab.focusAddress(_:)), "l"),
        item(tr("Open File…"), #selector(AppDelegate.openFile(_:)), "o"),
        item(tr("Reopen Closed Tab"), #selector(AppDelegate.reopenClosedTab(_:)), "t", [.command, .shift]),
        .separator(),
        item(tr("Copy Address"), #selector(Tab.copyAddress(_:)), "c", [.command, .shift]),
        item(tr("Save As…"), #selector(Tab.savePage(_:)), "s"),
        item(tr("Share…"), #selector(Tab.sharePage(_:))),
        item(tr("Print…"), #selector(Tab.printPage(_:)), "p"),
        .separator(),
        item(tr("Close Tab"), #selector(NSWindow.performClose(_:)), "w"),
    ])
    _ = menu(tr("Edit"), [
        item(tr("Undo"), Selector(("undo:")), "z"),
        item(tr("Redo"), Selector(("redo:")), "z", [.command, .shift]),
        .separator(),
        item(tr("Cut"), #selector(NSText.cut(_:)), "x"),
        item(tr("Copy"), #selector(NSText.copy(_:)), "c"),
        item(tr("Paste"), #selector(NSText.paste(_:)), "v"),
        item(tr("Select All"), #selector(NSText.selectAll(_:)), "a"),
        .separator(),
        item(tr("Find on Page…"), #selector(Tab.showFind(_:)), "f"),
        item(tr("Find Next"), #selector(Tab.findNext(_:)), "g"),
        item(tr("Find Previous"), #selector(Tab.findPrevious(_:)), "g", [.command, .shift]),
    ])
    _ = menu(tr("View"), [
        item(tr("Reload Page"), #selector(Tab.reloadPage(_:)), "r"),
        item(tr("Reload Without Cache"), #selector(Tab.reloadFromOrigin(_:)), "r", [.command, .shift]),
        .separator(),
        item(tr("Zoom In"), #selector(Tab.zoomIn(_:)), "+"),
        // The same key without Shift, on keyboards where + needs it.
        hidden(item(tr("Zoom In"), #selector(Tab.zoomIn(_:)), "=")),
        item(tr("Zoom Out"), #selector(Tab.zoomOut(_:)), "-"),
        item(tr("Actual Size"), #selector(Tab.zoomReset(_:)), "0"),
        .separator(),
        item(tr("Block Ads and Trackers on This Site"), #selector(Tab.toggleBlocker(_:))),
        .separator(),
        item(tr("Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])
    _ = menu(tr("History"), [
        item(tr("Back"), #selector(Tab.back(_:)), "["),
        item(tr("Forward"), #selector(Tab.forward(_:)), "]"),
        .separator(),
        item(tr("Show History"), #selector(AppDelegate.showHistory(_:)), "y"),
        item(tr("Clear History…"), #selector(AppDelegate.clearHistory(_:))),
    ])
    menu(tr("Favorites"), [
        item(tr("Add to Favorites"), #selector(Tab.toggleFavorite(_:)), "d"),
        item(tr("Show Favorites"), #selector(AppDelegate.showFavorites(_:)), "b", [.command, .option]),
        .separator(),
        item(tr("Import…"), #selector(AppDelegate.importFavorites(_:))),
        item(tr("Export…"), #selector(AppDelegate.exportFavorites(_:))),
        .separator(),
    ]).delegate = delegate
    // AppKit adds the tab commands to this menu.
    NSApp.windowsMenu = menu(tr("Window"), [
        item(tr("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
        item(tr("Zoom"), #selector(NSWindow.performZoom(_:))),
    ] + (1...9).map { number in
        let item = hidden(item(tr("Tab %d", number), #selector(Tab.selectTab(_:)), "\(number)"))
        item.tag = number
        return item
    })
    // AppKit adds the search field that finds commands.
    NSApp.helpMenu = menu(tr("Help"), [item(tr("Report a Problem…"), #selector(AppDelegate.reportProblem(_:)))])
    return bar
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.mainMenu = makeMenu()
app.run()
