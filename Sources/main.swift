import AppKit
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Before any link that launched the app is opened, so the link gets its own tab in front.
    func applicationWillFinishLaunching(_ notification: Notification) { Tab.restoreSession() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Tab.all.isEmpty { newWindow(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if let icon = AppIcon.saved { icon.apply() } else { chooseIcon(nil) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where ["http", "https"].contains(url.scheme?.lowercased()) {
            let current = (NSApp.mainWindow ?? NSApp.orderedWindows.first { $0.windowController is Tab })?.windowController as? Tab
            if let current = current, !current.isPrivate { current.addTab(url: url) } else { Tab(url: url).showWindow(nil) }
        }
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
        alert.messageText = "Quit and cancel downloads?"
        alert.informativeText = "Some downloads are still in progress."
        alert.addButton(withTitle: "Keep Downloading")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc func newWindow(_ sender: Any?) { Tab().showWindow(sender) }
    @objc func newPrivateWindow(_ sender: Any?) { Tab(store: .nonPersistent()).showWindow(sender) }
    @objc func clearHistory(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Clear history and website data?"
        alert.informativeText = "Murano forgets the pages you visited and signs you out of websites. Favorites stay. This can’t be undone."
        alert.addButton(withTitle: "Clear").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Library.shared.clearHistory()
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {}
    }

    @objc func chooseIcon(_ sender: Any?) { IconPicker().run() }
    // Reached only when no browser window handles it first.
    @objc func newWindowForTab(_ sender: Any?) { newWindow(sender) }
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
    _ = menu("Murano", [
        item("About Murano", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        item("Choose Icon…", #selector(AppDelegate.chooseIcon(_:))),
        .separator(),
        item("Hide Murano", #selector(NSApplication.hide(_:)), "h"),
        item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
        item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
        .separator(),
        item("Quit Murano", #selector(NSApplication.terminate(_:)), "q"),
    ])
    _ = menu("File", [
        item("New Tab", #selector(NSResponder.newWindowForTab(_:)), "t"),
        item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
        item("New Private Window", #selector(AppDelegate.newPrivateWindow(_:)), "n", [.command, .shift]),
        item("Open Location…", #selector(Tab.focusAddress(_:)), "l"),
        .separator(),
        item("Close Tab", #selector(NSWindow.performClose(_:)), "w"),
    ])
    _ = menu("Edit", [
        item("Undo", Selector(("undo:")), "z"),
        item("Redo", Selector(("redo:")), "z", [.command, .shift]),
        .separator(),
        item("Cut", #selector(NSText.cut(_:)), "x"),
        item("Copy", #selector(NSText.copy(_:)), "c"),
        item("Paste", #selector(NSText.paste(_:)), "v"),
        item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    _ = menu("View", [
        item("Reload Page", #selector(Tab.reloadPage(_:)), "r"),
        .separator(),
        item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])
    _ = menu("History", [
        item("Back", #selector(Tab.back(_:)), "["),
        item("Forward", #selector(Tab.forward(_:)), "]"),
        .separator(),
        item("Add to Favorites", #selector(Tab.toggleFavorite(_:)), "d"),
        .separator(),
        item("Clear History…", #selector(AppDelegate.clearHistory(_:))),
    ])
    // AppKit adds the tab commands to this menu.
    NSApp.windowsMenu = menu("Window", [
        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        item("Zoom", #selector(NSWindow.performZoom(_:))),
    ])
    return bar
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.mainMenu = makeMenu()
app.run()
