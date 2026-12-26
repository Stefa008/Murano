import AppKit

final class HistoryWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    static let shared = HistoryWindow()

    private let table = HistoryTable()
    private let search = NSSearchField()
    private var pages: [Page] = []
    private let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        window.title = tr("History")
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 420, height: 240)
        super.init(window: window)
        window.delegate = self
        window.center()

        for (id, title, width) in [("title", tr("Page"), 340), ("site", tr("Site"), 200), ("date", tr("Last Visited"), 170)] {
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
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        search.placeholderString = tr("Search history")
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
    func controlTextDidChange(_ notification: Notification) { reload() }

    func reload() {
        pages = Library.shared.history(matching: search.stringValue)
        table.reloadData()
    }

    @objc private func openSelected() { table.selectedRowIndexes.map { pages[$0].url }.forEach(Tab.openInFront) }

    private func deleteSelected() {
        Library.shared.forget(Set(table.selectedRowIndexes.map { pages[$0].url }))
        reload()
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
        return label
    }
}

/// A table that answers to Return and Delete.
private final class HistoryTable: NSTableView {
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
