import AppKit
import WebKit
import UniformTypeIdentifiers

/// One browser tab. Each tab is a real NSWindow, so macOS provides the tab bar, tab overview and dragging,
/// and draws the toolbar as Liquid Glass on macOS 26 and later.
final class Tab: NSWindowController {
    private(set) static var all: Set<Tab> = []

    /// Sites sniff the Safari version; the installed Safari matches the system WebKit.
    private static let userAgentSuffix: String = {
        let version = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] as? String
        return "Version/\(version ?? "14.1") Safari/605.1.15"
    }()

    private let store: WKWebsiteDataStore
    var isPrivate: Bool { !store.isPersistent }

    private var webView: WKWebView?
    private var observers: [NSKeyValueObservation] = []
    /// The page that failed to load, retried by Reload.
    private var failedURL: URL?
    private var asleep: (url: URL, state: Any?)?

    private let addressField: AddressField
    private let suggestions = Suggestions()
    private(set) var startPage: StartPage?
    private let progressLine = NSView()
    private lazy var progressWidth = progressLine.widthAnchor.constraint(equalToConstant: 0)
    private var icon: (data: Data, image: NSImage)?
    /// While true, page changes must not overwrite what the user is typing.
    private var isTyping = false
    private weak var findBar: FindBar?
    private weak var linkStatus: LinkStatus?
    /// Files are readable only here: the folder of the file the user opened.
    private var openedFolder: URL?
    private let reloadItem = NSToolbarItem(itemIdentifier: .reload)
    private let downloadsItem = NSMenuToolbarItem(itemIdentifier: .downloads)

    init(url: URL? = nil, store: WKWebsiteDataStore = .default()) {
        self.store = store
        addressField = AddressField(placeholder: store.isPersistent ? tr("Search or enter address") : tr("Private: search or enter address"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        Tab.all.insert(self)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.title = tr("New Tab")
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 480, height: 340)
        // Private and normal tabs must never end up in the same window.
        window.tabbingIdentifier = isPrivate ? "private-\(ObjectIdentifier(store).hashValue)" : "normal"
        window.tabbingMode = .automatic
        if isPrivate { window.appearance = NSAppearance(named: .darkAqua) }
        if !window.setFrameUsingName(Tab.frameName) { window.center() }

        addressField.delegate = self
        addressField.onFocus = { [weak self] in self?.showAddress(full: true) }
        addressField.onBlur = { [weak self] in
            self?.stopTyping()
            self?.showAddress(full: false)
        }
        progressLine.wantsLayer = true
        progressLine.isHidden = true
        progressLine.translatesAutoresizingMaskIntoConstraints = false

        // A unique name: AppKit copies changes between toolbars that share one, and each tab adds its own items.
        let toolbar = NSToolbar(identifier: UUID().uuidString)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        if let url = url { load(url) } else { showStartPage() }
        scheduleSleep()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static let frameName = "Browser"

    /// The browser window in front, if any.
    static var front: Tab? { NSApp.orderedWindows.lazy.compactMap { $0.windowController as? Tab }.first }

    static func openWindow(store: WKWebsiteDataStore = .default()) {
        let tab = Tab(store: store)
        // A little to the side, so the window behind stays visible.
        if let behind = front?.window, !behind.styleMask.contains(.fullScreen) {
            tab.window!.setFrame(behind.frame.offsetBy(dx: 24, dy: -24), display: false)
        }
        tab.showWindow(nil)
    }

    private func showStartPage() {
        let page = StartPage(isPrivate: isPrivate) { [weak self] in self?.open($0) }
        page.field.delegate = self
        page.field.onBlur = { [weak self] in self?.stopTyping() }
        page.frame = window!.contentView!.bounds
        page.autoresizingMask = [.width, .height]
        window!.contentView!.addSubview(page)
        window!.initialFirstResponder = page.field
        startPage = page
    }

    // MARK: Actions

    func addTab(url: URL? = nil, inBackground: Bool = false) {
        add(Tab(url: url, store: store), inBackground: inBackground)
    }

    private func add(_ tab: Tab, inBackground: Bool = false) {
        guard let window = window, let new = tab.window else { return }
        window.addTabbedWindow(new, ordered: .above)
        if !inBackground { new.makeKeyAndOrderFront(nil) }
    }

    // Not `newWindowForTab`: with that one macOS adds a second + next to the tabs.
    @objc func openNewTab(_ sender: Any?) { addTab() }
    @objc func forward(_ sender: Any?) { webView?.goForward() }

    @objc func back(_ sender: Any?) {
        // A page that failed to load never enters the history: "back" is the page still current there.
        if failedURL != nil, let item = webView?.backForwardList.currentItem {
            webView?.go(to: item)
        } else {
            webView?.goBack()
        }
    }

    @objc func focusAddress(_ sender: Any?) { addressField.focus() }

    @objc func reloadPage(_ sender: Any?) {
        if let url = failedURL { load(url) } else { webView?.reload() }
    }

    @objc private func reloadOrStop(_ sender: Any?) {
        if webView?.isLoading == true { webView?.stopLoading() } else { reloadPage(sender) }
    }

    @objc func toggleFavorite(_ sender: Any?) {
        guard let webView = webView, let url = webView.url, failedURL == nil else { return }
        Library.shared.toggleFavorite(Page(url: url, title: webView.title ?? "", icon: icon?.data))
        Tab.all.forEach { $0.startPage?.reload() }
    }

    /// Loads an address the user picked, and hands the keyboard to the page.
    private func open(_ url: URL) {
        suggestions.hide()
        load(url)
        window?.makeFirstResponder(webView)
    }

    private func stopTyping() {
        isTyping = false
        suggestions.hide()
    }

    private func load(_ url: URL) {
        failedURL = nil
        asleep = nil
        let webView = self.webView ?? attach(makeWebView())
        if url.isFileURL {
            openedFolder = url.deletingLastPathComponent()
            webView.loadFileURL(url, allowingReadAccessTo: openedFolder!)
        } else {
            webView.load(URLRequest(url: url))
        }
        refresh()
    }

    /// Opens a page in the frontmost normal window, or in a new one.
    static func openInFront(_ url: URL) {
        let front = NSApp.orderedWindows.lazy.compactMap { $0.windowController as? Tab }.first { !$0.isPrivate }
        if let front = front { front.addTab(url: url) } else { Tab(url: url).showWindow(nil) }
    }

    /// Pages of recently closed tabs, last closed at the end. Never from private windows.
    private(set) static var closed: [URL] = []

    static func reopenClosed() {
        if let url = closed.popLast() { openInFront(url) }
    }

    static func forgetClosed() { closed = [] }

    /// ⌘1 to ⌘8 pick a tab by position, ⌘9 picks the last one.
    @objc func selectTab(_ sender: NSMenuItem) {
        guard let tabs = window?.tabGroup?.windows, !tabs.isEmpty else { return }
        let index = sender.tag == 9 ? tabs.count - 1 : sender.tag - 1
        if tabs.indices.contains(index) { tabs[index].makeKeyAndOrderFront(nil) }
    }

    @objc func reloadFromOrigin(_ sender: Any?) {
        if failedURL == nil { webView?.reloadFromOrigin() } else { reloadPage(sender) }
    }

    @objc func copyAddress(_ sender: Any?) {
        guard let page = currentPage else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(page.url.absoluteString, forType: .string)
    }

    @objc func sharePage(_ sender: Any?) {
        guard let page = currentPage else { return }
        NSSharingServicePicker(items: [page.url]).show(relativeTo: addressField.bounds, of: addressField, preferredEdge: .minY)
    }

    @objc func printPage(_ sender: Any?) {
        guard let webView = webView, let window = window else { return }
        let operation = webView.printOperation(with: .shared)
        // Without a size WebKit prints blank pages.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// Pages as a web archive, which keeps pictures and styles. Pictures, PDFs and videos as they are.
    @objc func savePage(_ sender: Any?) {
        guard let webView = webView, let url = webView.url, let window = window else { return }
        webView.evaluateJavaScript("document.contentType") { type, _ in
            guard (type as? String)?.contains("html") == true else {
                return webView.startDownload(using: URLRequest(url: url)) { $0.delegate = Downloads.shared }
            }
            webView.createWebArchiveData { result in
                guard case .success(let data) = result else { return NSSound.beep() }
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.webArchive]
                let title = webView.title ?? ""
                panel.nameFieldStringValue = title.isEmpty ? displayName(for: url) : title.replacingOccurrences(of: "/", with: "-")
                panel.beginSheetModal(for: window) {
                    guard $0 == .OK, let file = panel.url else { return }
                    do { try data.write(to: file, options: .atomic) } catch { NSApp.presentError(error) }
                }
            }
        }
    }

    // MARK: Zoom

    @objc func zoomIn(_ sender: Any?) { zoom(to: (webView?.pageZoom ?? 1) + 0.1) }
    @objc func zoomOut(_ sender: Any?) { zoom(to: (webView?.pageZoom ?? 1) - 0.1) }
    @objc func zoomReset(_ sender: Any?) { zoom(to: 1) }

    /// Remembered for each site, except in private windows.
    private func zoom(to value: CGFloat) {
        guard let webView = webView else { return }
        let value = (min(max(value, 0.5), 3) * 10).rounded() / 10
        webView.pageZoom = value
        if !isPrivate, let host = webView.url?.host { Settings.zoom[host] = value == 1 ? nil : Double(value) }
    }

    // MARK: Find

    @objc func showFind(_ sender: Any?) {
        guard let webView = webView, let content = window?.contentView else { return }
        if let bar = findBar, bar.superview != nil { return bar.focus() }
        let bar = FindBar(webView: webView)
        content.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: (window!.contentLayoutGuide as! NSLayoutGuide).topAnchor, constant: 10),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
        findBar = bar
        bar.focus()
        bar.alphaValue = 0
        Motion.run(0.15, { bar.animator().alphaValue = 1 })
    }

    @objc func findNext(_ sender: Any?) { findBar?.findNext(sender) }
    @objc func findPrevious(_ sender: Any?) { findBar?.findPrevious(sender) }

    // MARK: Blocker

    func applyBlocker() {
        if let webView = webView { Blocker.apply(to: webView, host: webView.url?.host) }
    }

    @objc func toggleBlocker(_ sender: Any?) {
        guard let host = webView?.url?.host else { return }
        if Settings.unblockedSites.contains(host) {
            Settings.unblockedSites.removeAll { $0 == host }
        } else {
            Settings.unblockedSites.append(host)
        }
        applyBlocker()
        reloadPage(sender)
    }

    // MARK: Web view

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.applicationNameForUserAgent = Tab.userAgentSuffix
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(macOS 12.3, *) { configuration.preferences.isElementFullscreenEnabled = true }
        // "Inspect Element" in the context menu. Not in the public headers, so check before relying on it.
        if configuration.preferences.responds(to: Selector(("_setDeveloperExtrasEnabled:"))) {
            configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        }
        // The same for picture in picture.
        if configuration.preferences.responds(to: Selector(("_setAllowsPictureInPictureMediaPlayback:"))) {
            configuration.preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
        }
        // Videos may start by themselves only without sound.
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        return WKWebView(frame: .zero, configuration: configuration)
    }

    @discardableResult
    private func attach(_ webView: WKWebView) -> WKWebView {
        self.webView = webView
        let status = LinkStatus()
        status.watch(webView.configuration.userContentController)
        linkStatus = status
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.frame = window!.contentView!.bounds
        webView.autoresizingMask = [.width, .height]
        window!.contentView!.addSubview(webView, positioned: .below, relativeTo: startPage)
        window!.contentView!.addSubview(progressLine)
        NSLayoutConstraint.activate([
            progressLine.topAnchor.constraint(equalTo: (window!.contentLayoutGuide as! NSLayoutGuide).topAnchor),
            progressLine.leadingAnchor.constraint(equalTo: window!.contentView!.leadingAnchor),
            progressLine.heightAnchor.constraint(equalToConstant: 3), progressWidth,
        ])
        status.add(to: window!.contentView!)
        startPage?.leave()
        startPage = nil
        window!.initialFirstResponder = webView
        observers = [
            webView.observe(\.url) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.title) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.isLoading) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.estimatedProgress) { [weak self] _, _ in self?.showProgress() },
            webView.observe(\.canGoBack) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.canGoForward) { [weak self] _, _ in self?.refresh() },
        ]
        return webView
    }

    private func detach() {
        findBar?.removeFromSuperview()
        linkStatus?.removeFromSuperview()
        observers = []
        webView?.removeFromSuperview()
        webView = nil
    }

    private func refresh() {
        guard let webView = webView else { return }
        if !isTyping { showAddress(full: addressField.currentEditor() != nil) }
        let title = webView.title ?? ""
        window?.title = title.isEmpty ? (webView.url?.host ?? tr("New Tab")) : title
        showTabTitle()
        showProgress()
        let loading = webView.isLoading
        reloadItem.image = NSImage(systemSymbolName: loading ? "xmark" : "arrow.clockwise", accessibilityDescription: nil)
        reloadItem.label = loading ? tr("Stop") : tr("Reload")
        reloadItem.toolTip = reloadItem.label
        window?.toolbar?.validateVisibleItems()
    }

    private func showAddress(full: Bool) {
        guard let url = failedURL ?? webView?.url ?? asleep?.url else { return addressField.stringValue = "" }
        addressField.stringValue = full && url.absoluteString != "about:blank" ? url.absoluteString : displayName(for: url)
    }

    /// A thin line under the toolbar.
    private func showProgress() {
        guard let window = window, let webView = webView else { return }
        if !webView.isLoading && progressLine.isHidden { return }
        progressLine.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        let width = window.contentLayoutRect.width * (webView.isLoading ? CGFloat(webView.estimatedProgress) : 1)
        // A new load starts over instead of sliding back.
        if width < progressWidth.constant { progressWidth.constant = width }
        progressLine.isHidden = false
        Motion.run(0.25, {
            progressWidth.animator().constant = width
            progressLine.animator().alphaValue = webView.isLoading ? 1 : 0
        }, then: { [weak self] in
            guard let self = self, self.webView?.isLoading != true else { return }
            self.progressLine.isHidden = true
            self.progressWidth.constant = 0
        })
    }

    func showDownloads() {
        downloadsItem.image = Downloads.shared.icon
        guard let toolbar = window?.toolbar, !Downloads.shared.isEmpty,
              !toolbar.items.contains(where: { $0.itemIdentifier == .downloads }) else { return }
        toolbar.insertItem(withItemIdentifier: .downloads, at: toolbar.items.count - 1)
    }

    // MARK: Site icon

    /// Never sends or keeps cookies, so asking for an icon says nothing about the user.
    private static let iconSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration)
    }()

    private func loadIcon() {
        guard let webView = webView, let page = webView.url else { return }
        let find = "(document.querySelector('link[rel~=icon]') || {}).href || location.origin + '/favicon.ico'"
        webView.evaluateJavaScript(find) { [weak self] result, _ in
            guard let url = (result as? String).flatMap(URL.init), ["https", "http", "data"].contains(url.scheme) else { return }
            Tab.iconSession.dataTask(with: url) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                guard status == 200, let data = data, data.count < 500_000 else { return }
                DispatchQueue.main.async {
                    guard let self = self, self.webView?.url?.host == page.host, let image = NSImage(data: data) else { return }
                    self.icon = (data, image)
                    self.showTabTitle()
                }
            }.resume()
        }
    }

    private func showTabTitle() {
        guard let window = window else { return }
        guard let icon = icon else { return window.tab.attributedTitle = nil }
        let attachment = NSTextAttachment()
        attachment.image = icon.image
        attachment.bounds = NSRect(x: 0, y: -3, width: 14, height: 14)
        let title = NSMutableAttributedString(attachment: attachment)
        title.append(NSAttributedString(string: "  " + window.title))
        window.tab.attributedTitle = title
    }

    // MARK: Session

    private struct SavedWindow: Codable {
        var frame: String
        var selected: Int
        var tabs: [Page]
    }

    /// Quitting closes the windows one by one: from then on the saved session must not change.
    static var isQuitting = false

    /// Remembers the open tabs for the next launch. Private windows are left out.
    static func saveSession() {
        if isQuitting { return }
        var saved: [SavedWindow] = [], seen = Set<Tab>()
        for tab in all where !tab.isPrivate && !seen.contains(tab) {
            guard let window = tab.window else { continue }
            let tabs = (window.tabGroup?.windows ?? [window]).compactMap { $0.windowController as? Tab }
            seen.formUnion(tabs)
            let open = tabs.filter { $0.currentPage != nil }
            if open.isEmpty { continue }
            let selected = open.firstIndex { !$0.isBehindAnotherTab } ?? 0
            saved.append(SavedWindow(frame: window.frameDescriptor, selected: selected, tabs: open.map { $0.currentPage! }))
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "session")
    }

    private var currentPage: Page? {
        guard let url = failedURL ?? webView?.url ?? asleep?.url, ["http", "https"].contains(url.scheme) else { return nil }
        return Page(url: url, title: window?.title ?? "")
    }

    /// Reopens the saved tabs asleep, so only the visible ones load.
    static func restoreSession() {
        guard Settings.reopensTabs, let data = UserDefaults.standard.data(forKey: "session"),
              let saved = try? JSONDecoder().decode([SavedWindow].self, from: data) else { return }
        for window in saved {
            let tabs = window.tabs.map(Tab.init(sleeping:))
            guard tabs.indices.contains(window.selected), let front = tabs[window.selected].window else { continue }
            front.setFrame(from: window.frame)
            // Only the front tab is ever shown, since showing a tab wakes it. The others are slotted in around it.
            front.makeKeyAndOrderFront(nil)
            tabs[..<window.selected].forEach { front.addTabbedWindow($0.window!, ordered: .below) }
            tabs[(window.selected + 1)...].reversed().forEach { front.addTabbedWindow($0.window!, ordered: .above) }
            tabs[window.selected].wake()
        }
    }

    private convenience init(sleeping page: Page) {
        self.init()
        startPage?.removeFromSuperview()
        startPage = nil
        asleep = (page.url, nil)
        window?.title = page.title
        showAddress(full: false)
    }

    private func showError(_ message: String, for url: URL?) {
        failedURL = url
        let safe = message.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        webView?.loadHTMLString("""
            <!doctype html><meta name="color-scheme" content="light dark"><title>\(tr("Page not loaded"))</title>
            <body style="font:16px -apple-system;display:grid;place-content:center;height:90vh;text-align:center">
            <h1 style="font-size:22px">\(tr("This page can’t be opened"))</h1><p>\(safe)</p>
            """, baseURL: nil)
    }

    // MARK: Sleeping

    private func scheduleSleep() {
        cancelSleep()
        if Settings.sleepAfter < 0 { return }
        perform(#selector(sleepIfIdle), with: nil, afterDelay: Settings.sleepAfter)
    }

    private func cancelSleep() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(sleepIfIdle), object: nil)
    }

    private var isBehindAnotherTab: Bool {
        guard let window = window, let selected = window.tabGroup?.selectedWindow else { return false }
        return selected !== window
    }

    /// Frees the memory of a hidden tab, unless that would interrupt the page or lose typed text.
    @objc private func sleepIfIdle() {
        guard Settings.sleepAfter > 0, isBehindAnotherTab, let webView = webView, let url = webView.url, failedURL == nil else { return }
        if #available(macOS 12, *), webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none {
            return scheduleSleep()
        }
        // shortcut: does not see into cross-origin iframes, check every frame if sleeping ever interrupts one.
        let busy = """
            !!window.opener
            || [...document.querySelectorAll('video,audio')].some(m => !m.paused)
            || [...document.querySelectorAll('input:not([type=hidden]),textarea')].some(e =>
                e.value !== e.defaultValue || e.checked !== e.defaultChecked)
            || !!document.querySelector('[contenteditable]:not([contenteditable=false])')
            """
        webView.evaluateJavaScript(busy) { [weak self] result, _ in
            guard let self = self, self.webView === webView, self.isBehindAnotherTab else { return }
            guard result as? Bool == false, !webView.isLoading else { return self.scheduleSleep() }
            var state: Any?
            if #available(macOS 12, *) { state = webView.interactionState }
            self.asleep = (url, state)
            self.detach()
        }
    }

    private func wake() {
        cancelSleep()
        guard let (url, state) = asleep else { return }
        asleep = nil
        let webView = attach(makeWebView())
        if #available(macOS 12, *), let state = state {
            webView.interactionState = state
        } else {
            webView.load(URLRequest(url: url))
        }
    }
}

// MARK: - Window

extension Tab: NSWindowDelegate, NSUserInterfaceValidations {
    func windowDidBecomeKey(_ notification: Notification) { wake() }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        if window?.occlusionState.contains(.visible) == true { wake() } else { scheduleSleep() }
    }

    func windowDidResignKey(_ notification: Notification) { suggestions.hide() }

    func windowWillClose(_ notification: Notification) {
        cancelSleep()
        suggestions.hide()
        if !isPrivate, let page = currentPage { Tab.closed = Tab.closed.suffix(19) + [page.url] }
        detach()
        (asleep, failedURL) = (nil, nil)
        window?.saveFrame(usingName: Tab.frameName)
        Tab.all.remove(self)
        Tab.saveSession()
    }

    func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(back(_:)): 
            return webView?.canGoBack == true || (failedURL != nil && webView?.backForwardList.currentItem != nil)
        case #selector(forward(_:)): return webView?.canGoForward == true
        case #selector(toggleFavorite(_:)):
            let url = failedURL == nil ? webView?.url : nil
            let isFavorite = url.map(Library.shared.isFavorite) == true
            (item as? NSMenuItem)?.title = isFavorite ? tr("Remove from Favorites") : tr("Add to Favorites")
            return url != nil
        case #selector(toggleBlocker(_:)):
            let host = webView?.url?.host
            (item as? NSMenuItem)?.state = host.map(Settings.unblockedSites.contains) == false ? .on : .off
            return host != nil && Settings.blocksTrackers && !isPrivate
        case #selector(findNext(_:)), #selector(findPrevious(_:)): return findBar?.superview != nil
        case #selector(copyAddress(_:)), #selector(sharePage(_:)): return currentPage != nil
        case #selector(printPage(_:)), #selector(savePage(_:)), #selector(showFind(_:)), #selector(reloadFromOrigin(_:)),
             #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(zoomReset(_:)): return webView != nil
        case #selector(reloadPage(_:)), #selector(reloadOrStop(_:)): return webView != nil
        default: return true
        }
    }
}

// MARK: - Toolbar

private extension NSToolbarItem.Identifier {
    static let back = Self("back"), forward = Self("forward"), reload = Self("reload")
    static let address = Self("address"), newTab = Self("newTab"), downloads = Self("downloads"), privacy = Self("privacy")
}

extension Tab: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.back, .forward, .reload] + (isPrivate ? [.privacy] : []) + [.space, .address, .space]
            + (Downloads.shared.isEmpty ? [] : [.downloads]) + [.newTab]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.back, .forward, .reload, .privacy, .space, .address, .downloads, .newTab]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        func button(_ item: NSToolbarItem, _ label: String, _ symbol: String, _ action: Selector?) -> NSToolbarItem {
            item.label = label
            item.toolTip = label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.isBordered = true
            item.target = self
            item.action = action
            return item
        }
        let item = NSToolbarItem(itemIdentifier: id)
        switch id {
        case .back: return button(item, tr("Back"), "chevron.left", #selector(back(_:)))
        case .forward: return button(item, tr("Forward"), "chevron.right", #selector(forward(_:)))
        case .reload: return button(reloadItem, tr("Reload"), "arrow.clockwise", #selector(reloadOrStop(_:)))
        case .downloads:
            downloadsItem.menu = Downloads.shared.menu
            return button(downloadsItem, tr("Downloads"), "arrow.down.circle", nil)
        case .newTab: return button(item, tr("New Tab"), "plus", #selector(openNewTab(_:)))
        case .privacy:
            item.label = tr("Private window")
            item.view = NSImageView(image: NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: tr("Private window"))!)
            item.minSize = NSSize(width: 40, height: 28)
            item.maxSize = item.minSize
            item.toolTip = tr("Private window: history and cookies are forgotten when it closes.")
            return item
        case .address:
            item.label = tr("Address")
            item.view = capsule(around: addressField)
            // Deprecated, but the only sizing that lets the field fill the toolbar without pushing out the buttons.
            let height: CGFloat
            if #available(macOS 26, *) { height = 36 } else { height = 28 }
            item.minSize = NSSize(width: 180, height: height)
            item.maxSize = NSSize(width: 4000, height: height)
            item.visibilityPriority = .high
            return item
        default: return nil
        }
    }
}

// MARK: - Address field

extension Tab: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? AddressField else { return }
        isTyping = true
        suggestions.show(Library.shared.suggestions(for: field.stringValue), under: field.superview ?? field) { [weak self] in
            self?.open($0.url)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if let url = destination(for: control.stringValue) { open(url) }
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard let page = suggestions.move(selector == #selector(NSResponder.moveDown(_:)) ? 1 : -1) else { return false }
            control.stringValue = page.url.absoluteString
            textView.moveToEndOfLine(nil)
        case #selector(NSResponder.cancelOperation(_:)):
            suggestions.hide()
            if control === addressField { window?.makeFirstResponder(webView ?? startPage?.field) } else { control.stringValue = "" }
        default: return false
        }
        return true
    }
}

// MARK: - Navigation

extension Tab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        let isMain = action.targetFrame?.isMainFrame != false
        // WebKit already stops websites from opening files; this keeps opened files inside their folder.
        if url.isFileURL, let folder = openedFolder, url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/") {
            return decisionHandler(.allow)
        }
        // As the whole page, "data:" addresses are used to imitate other sites.
        if isMain && scheme == "data" { return decisionHandler(.cancel) }
        guard ["http", "https", "about", "blob", "data"].contains(scheme) else {
            decisionHandler(.cancel)
            if scheme != "file" && scheme != "javascript" { offerToOpen(url) }
            return
        }
        // 4 is the middle button.
        if action.navigationType == .linkActivated, action.modifierFlags.contains(.command) || action.buttonNumber == 4 {
            decisionHandler(.cancel)
            return addTab(url: url, inBackground: !action.modifierFlags.contains(.shift))
        }
        if action.targetFrame?.isMainFrame == true { Blocker.apply(to: webView, host: url.host) }
        decisionHandler(.allow)
    }

    /// mailto:, zoommtg: and the like. Always asks: any page can trigger these.
    private func offerToOpen(_ url: URL) {
        guard let window = window, window.attachedSheet == nil,
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return }
        let alert = NSAlert()
        alert.messageText = tr("Open this link in %@?", app.deletingPathExtension().lastPathComponent)
        alert.informativeText = String(url.absoluteString.prefix(200))
        alert.addButton(withTitle: tr("Open"))
        alert.addButton(withTitle: tr("Cancel"))
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { NSWorkspace.shared.open(url) } }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isAttachment = disposition?.lowercased().hasPrefix("attachment") == true
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = Downloads.shared
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = Downloads.shared
    }

    /// "Download" in the context menu. Not in the public headers: without it WebKit drops those downloads.
    @objc(_webView:contextMenuDidCreateDownload:)
    func webView(_ webView: WKWebView, contextMenuDidCreate download: WKDownload) {
        download.delegate = Downloads.shared
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // The error page itself commits as about:blank.
        if webView.url?.absoluteString != "about:blank" { failedURL = nil }
        icon = nil
        webView.pageZoom = CGFloat(webView.url?.host.flatMap { Settings.zoom[$0] } ?? 1)
        refresh()
        Tab.saveSession()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard failedURL == nil, let url = webView.url else { return }
        if !isPrivate {
            // webView.title can still be empty at this point.
            webView.evaluateJavaScript("document.title") { title, _ in
                Library.shared.visited(url, title: title as? String ?? "")
            }
        }
        loadIcon()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let error = error as NSError
        // Stopped by the user, or (WebKit 102) turned into a download or handed to another app.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) {
            return refresh()
        }
        showError(error.localizedDescription, for: error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
    }

    /// Asks for the name and password of sites that use the browser's own login box.
    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        let methods = [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM]
        guard methods.contains(space.authenticationMethod), let window = window else {
            return completionHandler(.performDefaultHandling, nil)
        }
        let name = NSTextField(), password = NSSecureTextField()
        name.placeholderString = tr("Name")
        password.placeholderString = tr("Password")
        let fields = NSStackView(views: [name, password])
        fields.orientation = .vertical
        fields.frame = NSRect(x: 0, y: 0, width: 240, height: 56)
        for field in [name, password] { field.widthAnchor.constraint(equalToConstant: 240).isActive = true }
        let alert = NSAlert()
        alert.messageText = tr("Sign in to %@", space.host)
        alert.informativeText = [challenge.previousFailureCount > 0 ? tr("The name or password was wrong.") : "",
                                 space.receivesCredentialSecurely ? "" : tr("Your password will be sent without encryption.")]
            .filter { !$0.isEmpty }.joined(separator: " ")
        alert.accessoryView = fields
        alert.addButton(withTitle: tr("Sign In"))
        alert.addButton(withTitle: tr("Cancel"))
        alert.window.initialFirstResponder = name
        alert.beginSheetModal(for: window) {
            guard $0 == .alertFirstButtonReturn else { return completionHandler(.performDefaultHandling, nil) }
            completionHandler(.useCredential, URLCredential(user: name.stringValue, password: password.stringValue, persistence: .forSession))
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showError(tr("The page stopped working. Reload to try again."), for: webView.url)
    }
}

// MARK: - Page requests

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let tab = Tab(store: store)
        // WebKit requires the view to use the configuration it passes in, but this part would be shared with
        // the page that opens it, and so would turning the blocker off.
        configuration.userContentController = WKUserContentController()
        let popup = tab.attach(WKWebView(frame: .zero, configuration: configuration))
        add(tab)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) { window?.close() }

    private func pageAlert(_ message: String, _ frame: WKFrameInfo, cancel: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host.isEmpty ? tr("This page says") : tr("%@ says", frame.securityOrigin.host)
        alert.informativeText = message
        alert.addButton(withTitle: tr("OK"))
        if cancel { alert.addButton(withTitle: tr("Cancel")) }
        return alert
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        pageAlert(message, frame, cancel: false).beginSheetModal(for: window!) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        pageAlert(message, frame, cancel: true).beginSheetModal(for: window!) {
            completionHandler($0 == .alertFirstButtonReturn)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = pageAlert(prompt, frame, cancel: true)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window!) {
            completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.beginSheetModal(for: window!) { completionHandler($0 == .OK ? panel.urls : nil) }
    }
}
