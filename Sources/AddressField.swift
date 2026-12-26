import AppKit

final class AddressField: NSTextField {
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?

    init(placeholder: String = tr("Search or enter address")) {
        super.init(frame: .zero)
        // On glass the default color comes out as dark as typed text.
        placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 13),
        ])
        bezelStyle = .roundedBezel
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        // The end of a site's name is the part that can't be faked, so cut the beginning.
        lineBreakMode = .byTruncatingHead
        font = .systemFont(ofSize: 13)
        controlSize = .large
        setAccessibilityLabel(tr("Address and search"))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Selects the text, keeping it if the user is already typing.
    func focus() {
        if currentEditor() != nil { selectText(nil) } else { window?.makeFirstResponder(self) }
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        return super.becomeFirstResponder()
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onBlur?()
    }

    /// The first click selects the whole address, unless the user dragged a selection.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if currentEditor()?.selectedRange.length == 0 { selectText(nil) }
    }
}

/// Wraps the field in Liquid Glass where it exists: text fields don't become glass on their own, unlike toolbar buttons.
func capsule(around field: AddressField) -> NSView {
    guard #available(macOS 26, *) else { return field }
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
    override func mouseDown(with event: NSEvent) { (subviews.first as? AddressField)?.focus() }
}

/// The list under the address field. It never takes the keyboard: the field forwards the arrow keys.
final class Suggestions: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let table = NSTableView()
    private var pages: [Page] = []
    private var onPick: ((Page) -> Void)?

    override init() {
        super.init()
        table.addTableColumn(NSTableColumn(identifier: .init("page")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 32
        table.intercellSpacing = .zero
        table.style = .inset
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel(tr("Suggestions"))
        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.masksToBounds = true
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.verticalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = table
        scroll.autoresizingMask = [.width, .height]
        background.addSubview(scroll)
        panel.contentView = background
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
    }

    func show(_ pages: [Page], under field: NSView, onPick: @escaping (Page) -> Void) {
        guard !pages.isEmpty, let window = field.window else { return hide() }
        self.pages = pages
        self.onPick = onPick
        table.reloadData()
        table.deselectAll(nil)
        let anchor = window.convertToScreen(field.convert(field.bounds, to: nil))
        let height = CGFloat(pages.count) * table.rowHeight + 20
        panel.setFrame(NSRect(x: anchor.minX, y: anchor.minY - height - 6, width: anchor.width, height: height), display: true)
        // Private windows are always dark, whatever the system uses.
        panel.appearance = window.effectiveAppearance
        if panel.parent == nil {
            panel.alphaValue = 0
            window.addChildWindow(panel, ordered: .above)
            Motion.run(0.12, { panel.animator().alphaValue = 1 })
        }
    }

    func hide() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        pages = []
    }

    /// Moves the highlight and returns the page now highlighted.
    func move(_ step: Int) -> Page? {
        guard !pages.isEmpty else { return nil }
        let row = min(max(table.selectedRow + step, 0), pages.count - 1)
        table.selectRowIndexes([row], byExtendingSelection: false)
        return pages[row]
    }

    @objc private func clicked() {
        guard pages.indices.contains(table.clickedRow) else { return }
        onPick?(pages[table.clickedRow])
    }

    func numberOfRows(in tableView: NSTableView) -> Int { pages.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let page = pages[row], site = displayName(for: page.url)
        let text = NSMutableAttributedString(string: page.title.isEmpty ? site : page.title,
                                             attributes: [.foregroundColor: NSColor.labelColor])
        text.append(NSAttributedString(string: "   " + site, attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
        let label = NSTextField(labelWithAttributedString: text)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
