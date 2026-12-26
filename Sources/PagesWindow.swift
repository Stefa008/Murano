import AppKit

/// A searchable list of pages: the history, or the favorites, which can also be renamed and dragged into order.
final class PagesWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    static let history = PagesWindow(showsFavorites: false)
    static let favorites = PagesWindow(showsFavorites: true)

    private let showsFavorites: Bool
    private let table = PagesTable()
    private let search = NSSearchField()
    private var pages: [Page] = []
    private let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private init(showsFavorites: Bool) {
        self.showsFavorites = showsFavorites
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = showsFavorites ? tr("Favorites") : tr("History")
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 420, height: 240)
        super.init(window: window)
        window.delegate = self
        window.center()

        let columns = [("title", tr("Page"), 340), ("site", tr("Site"), 200)] + (showsFavorites ? [] : [("date", tr("Last Visited"), 170)])
        for (id, title, width) in columns {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = CGFloat(width)
            table.addTableColumn(column)
        }
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.onDelete = { [weak self] in self?.deleteSelected() }
        table.onReturn = { [weak self] in self?.openSelected() }
        if showsFavorites { table.registerForDraggedTypes([.string]) }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        search.placeholderString = showsFavorites ? tr("Search favorites") : tr("Search history")
        search.delegate = self

        let content = window.contentView!
        for view in [search, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func windowDidBecomeKey(_ notification: Notification) { reload() }

    override func showWindow(_ sender: Any?) {
        reload()
        super.showWindow(sender)
    }

    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSSearchField === search { reload() }
    }

    func reload() {
        let library = Library.shared
        pages = library.pages(showsFavorites ? library.favorites : library.history, matching: search.stringValue)
        table.reloadData()
    }

    @objc private func openSelected() {
        let urls = table.selectedRowIndexes.map { pages[$0].url }
        // shortcut: opens at most 20 at once, so ⌘A and Return can't bury the user in tabs.
        urls.prefix(20).forEach(Tab.openInFront)
    }

    private func deleteSelected() {
        let urls = Set(table.selectedRowIndexes.map { pages[$0].url })
        if showsFavorites { Library.shared.removeFavorites(urls) } else { Library.shared.forget(urls) }
        changed()
    }

    private func changed() {
        reload()
        if showsFavorites { Tab.all.forEach { $0.startPage?.reload() } }
    }

    @objc private func rename(_ sender: NSTextField) {
        let row = table.row(for: sender)
        guard pages.indices.contains(row), sender.stringValue != pages[row].title else { return }
        Library.shared.renameFavorite(pages[row].url, to: sender.stringValue)
        changed()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { pages.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let page = pages[row], text: String
        switch column?.identifier.rawValue {
        case "title": text = page.title.isEmpty ? page.url.absoluteString : page.title
        case "site": text = displayName(for: page.url)
        default: text = page.visited.map(dates.string) ?? ""
        }
        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = page.url.absoluteString
        if showsFavorites, column?.identifier.rawValue == "title" {
            label.isEditable = true
            label.target = self
            label.action = #selector(rename(_:))
        }
        return label
    }

    // MARK: Dragging favorites into order

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        // The address as text, so a page can also be dragged to other apps.
        pages[row].url.absoluteString as NSString
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        // While searching, the rows between two results are hidden, so there is no clear place to drop.
        guard info.draggingSource as? NSTableView === table, operation == .above, search.stringValue.isEmpty else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = (info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: .string).flatMap(URL.init(string:)) }
        Library.shared.moveFavorites(Set(urls), before: row)
        changed()
        return true
    }
}

/// A table that answers to Return and Delete.
private final class PagesTable: NSTableView {
    var onDelete: (() -> Void)?
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117: onDelete?()
        case 36, 76: onReturn?()
        default: super.keyDown(with: event)
        }
    }
}
