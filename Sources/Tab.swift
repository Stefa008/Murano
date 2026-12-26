import AppKit
import WebKit

/// One browser tab. Each tab is a real NSWindow, so macOS provides the tab bar, tab overview and dragging,
/// and draws the toolbar as Liquid Glass on macOS 26 and later.
final class Tab: NSWindowController {
    private(set) static var all: Set<Tab> = []

    /// Seconds a hidden tab stays loaded. Override: `defaults write io.github.stefa008.murano sleepAfter 60`.
    private static let sleepAfter: TimeInterval = {
        let seconds = UserDefaults.standard.double(forKey: "sleepAfter")
        return seconds > 0 ? seconds : 600
    }()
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

    private let addressField = AddressField()
    /// While true, page changes must not overwrite what the user is typing.
    private var isTyping = false
    private let reloadItem = NSToolbarItem(itemIdentifier: .reload)

    init(url: URL? = nil, store: WKWebsiteDataStore = .default()) {
        self.store = store
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        Tab.all.insert(self)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.title = "New Tab"
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 480, height: 320)
        // Private and normal tabs must never end up in the same window.
        window.tabbingIdentifier = isPrivate ? "private-\(ObjectIdentifier(store).hashValue)" : "normal"
        window.tabbingMode = .automatic
        if isPrivate { window.appearance = NSAppearance(named: .darkAqua) }
        window.center()

        addressField.placeholderString = isPrivate ? "Private: search or enter address" : "Search or enter address"
        addressField.setAccessibilityLabel("Address and search")
        addressField.target = self
        addressField.action = #selector(go(_:))
        addressField.delegate = self

        let toolbar = NSToolbar(identifier: isPrivate ? "private" : "normal")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        window.initialFirstResponder = addressField
        if let url = url { load(url) }
        scheduleSleep()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Actions

    func addTab(url: URL? = nil, inBackground: Bool = false) {
        add(Tab(url: url, store: store), inBackground: inBackground)
    }

    private func add(_ tab: Tab, inBackground: Bool = false) {
        guard let window = window, let new = tab.window else { return }
        window.addTabbedWindow(new, ordered: .above)
        if !inBackground { new.makeKeyAndOrderFront(nil) }
    }

    @objc override func newWindowForTab(_ sender: Any?) { addTab() }
    @objc func forward(_ sender: Any?) { webView?.goForward() }

    @objc func back(_ sender: Any?) {
        // A page that failed to load never enters the history: "back" is the page still current there.
        if failedURL != nil, let item = webView?.backForwardList.currentItem {
            webView?.go(to: item)
        } else {
            webView?.goBack()
        }
    }

    @objc func focusAddress(_ sender: Any?) { addressField.selectText(sender) }

    @objc func reloadPage(_ sender: Any?) {
        if let url = failedURL { load(url) } else { webView?.reload() }
    }

    @objc private func reloadOrStop(_ sender: Any?) {
        if webView?.isLoading == true { webView?.stopLoading() } else { reloadPage(sender) }
    }

    @objc private func go(_ sender: Any?) {
        guard let url = destination(for: addressField.stringValue) else { return }
        load(url)
        window?.makeFirstResponder(webView)
    }

    private func load(_ url: URL) {
        failedURL = nil
        asleep = nil
        (webView ?? attach(makeWebView())).load(URLRequest(url: url))
        addressField.stringValue = url.absoluteString
    }

    // MARK: Web view

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.applicationNameForUserAgent = Tab.userAgentSuffix
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(macOS 12.3, *) { configuration.preferences.isElementFullscreenEnabled = true }
        return WKWebView(frame: .zero, configuration: configuration)
    }

    @discardableResult
    private func attach(_ webView: WKWebView) -> WKWebView {
        self.webView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.frame = window!.contentView!.bounds
        webView.autoresizingMask = [.width, .height]
        window!.contentView!.addSubview(webView)
        window!.initialFirstResponder = webView
        observers = [
            webView.observe(\.url) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.title) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.isLoading) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.canGoBack) { [weak self] _, _ in self?.refresh() },
            webView.observe(\.canGoForward) { [weak self] _, _ in self?.refresh() },
        ]
        return webView
    }

    private func detach() {
        observers = []
        webView?.removeFromSuperview()
        webView = nil
    }

    private func refresh() {
        guard let webView = webView else { return }
        if !isTyping { showCurrentURL() }
        let title = webView.title ?? ""
        window?.title = title.isEmpty ? (webView.url?.host ?? "New Tab") : title
        let loading = webView.isLoading
        reloadItem.image = NSImage(systemSymbolName: loading ? "xmark" : "arrow.clockwise", accessibilityDescription: nil)
        reloadItem.label = loading ? "Stop" : "Reload"
        reloadItem.toolTip = reloadItem.label
        window?.toolbar?.validateVisibleItems()
    }

    private func showCurrentURL() {
        let url = (failedURL ?? webView?.url ?? asleep?.url)?.absoluteString ?? ""
        addressField.stringValue = url == "about:blank" ? "" : url
    }

    private func showError(_ message: String, for url: URL?) {
        failedURL = url
        let safe = message.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        webView?.loadHTMLString("""
            <!doctype html><meta name="color-scheme" content="light dark"><title>Page not loaded</title>
            <body style="font:16px -apple-system;display:grid;place-content:center;height:90vh;text-align:center">
            <h1 style="font-size:22px">This page can’t be opened</h1><p>\(safe)</p>
            """, baseURL: nil)
    }

    // MARK: Sleeping

    private func scheduleSleep() {
        cancelSleep()
        perform(#selector(sleepIfIdle), with: nil, afterDelay: Tab.sleepAfter)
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
        guard isBehindAnotherTab, let webView = webView, let url = webView.url, failedURL == nil else { return }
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

    func windowWillClose(_ notification: Notification) {
        cancelSleep()
        detach()
        Tab.all.remove(self)
    }

    func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(back(_:)): 
            return webView?.canGoBack == true || (failedURL != nil && webView?.backForwardList.currentItem != nil)
        case #selector(forward(_:)): return webView?.canGoForward == true
        case #selector(reloadPage(_:)), #selector(reloadOrStop(_:)): return webView != nil
        default: return true
        }
    }
}

// MARK: - Toolbar

private extension NSToolbarItem.Identifier {
    static let back = Self("back"), forward = Self("forward"), reload = Self("reload")
    static let address = Self("address"), newTab = Self("newTab"), privacy = Self("privacy")
}

extension Tab: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.back, .forward, .reload] + (isPrivate ? [.privacy] : []) + [.space, .address, .space, .newTab]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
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
        case .back: return button(item, "Back", "chevron.left", #selector(back(_:)))
        case .forward: return button(item, "Forward", "chevron.right", #selector(forward(_:)))
        case .reload: return button(reloadItem, "Reload", "arrow.clockwise", #selector(reloadOrStop(_:)))
        case .newTab: return button(item, "New Tab", "plus", #selector(newWindowForTab(_:)))
        case .privacy:
            item.label = "Private Window"
            item.view = NSImageView(image: NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "Private window")!)
            item.minSize = NSSize(width: 40, height: 28)
            item.maxSize = item.minSize
            item.toolTip = "Private window: history and cookies are forgotten when it closes"
            return item
        case .address:
            item.label = "Address"
            if #available(macOS 26, *) { item.view = glassCapsule(around: addressField) } else { item.view = addressField }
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

private final class AddressField: NSTextField {
    init() {
        super.init(frame: .zero)
        bezelStyle = .roundedBezel
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        cell?.sendsActionOnEndEditing = false
        lineBreakMode = .byTruncatingTail
        font = .systemFont(ofSize: 13)
        controlSize = .large
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The first click selects the whole address, unless the user dragged a selection.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if currentEditor()?.selectedRange.length == 0 { selectText(nil) }
    }
}

/// Text fields don't become glass on their own, unlike toolbar buttons.
@available(macOS 26, *)
private func glassCapsule(around field: AddressField) -> NSView {
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.translatesAutoresizingMaskIntoConstraints = false
    let content = ClickToFocusView()
    content.addSubview(field)
    NSLayoutConstraint.activate([
        field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
        field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
        field.centerYAnchor.constraint(equalTo: content.centerYAnchor),
    ])
    let glass = NSGlassEffectView()
    glass.cornerRadius = 18
    glass.contentView = content
    return glass
}

/// Makes the capsule's padding clickable too, not only the line of text.
private final class ClickToFocusView: NSView {
    override func mouseDown(with event: NSEvent) { (subviews.first as? NSTextField)?.selectText(nil) }
}

extension Tab: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { isTyping = true }
    func controlTextDidEndEditing(_ notification: Notification) { isTyping = false }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        showCurrentURL()
        window?.makeFirstResponder(webView)
        return true
    }
}

// MARK: - Navigation

extension Tab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        guard ["http", "https", "about", "blob", "data"].contains(scheme) else {
            decisionHandler(.cancel)
            if scheme != "file" && scheme != "javascript" { offerToOpen(url) }
            return
        }
        if action.navigationType == .linkActivated, action.modifierFlags.contains(.command) {
            decisionHandler(.cancel)
            return addTab(url: url, inBackground: true)
        }
        decisionHandler(.allow)
    }

    /// mailto:, zoommtg: and the like. Always asks: any page can trigger these.
    private func offerToOpen(_ url: URL) {
        guard let window = window, window.attachedSheet == nil,
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return }
        let alert = NSAlert()
        alert.messageText = "Open this link in \(app.deletingPathExtension().lastPathComponent)?"
        alert.informativeText = String(url.absoluteString.prefix(200))
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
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

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // The error page itself commits as about:blank.
        if webView.url?.absoluteString != "about:blank" { failedURL = nil }
        refresh()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let error = error as NSError
        // Stopped by the user, or (WebKit 102) turned into a download or handed to another app.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) {
            return refresh()
        }
        showError(error.localizedDescription, for: error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        showError("The page stopped working. Reload to try again.", for: webView.url)
    }
}

// MARK: - Page requests

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let tab = Tab(store: store)
        // WebKit requires the view to use the configuration it passes in.
        let popup = tab.attach(WKWebView(frame: .zero, configuration: configuration))
        add(tab)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) { window?.close() }

    private func pageAlert(_ message: String, _ frame: WKFrameInfo, cancel: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host.isEmpty ? "This page says" : "\(frame.securityOrigin.host) says"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if cancel { alert.addButton(withTitle: "Cancel") }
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
