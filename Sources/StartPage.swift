import AppKit

/// What a new tab shows: logo, search and favorites.
final class StartPage: NSView {
    let field = AddressField()
    private let logo = NSImageView(image: AppIcon.murano.image)
    private let favorites = NSStackView()
    private var tiles: [FavoriteButton] = []
    private var isLeaving = false
    private let open: (URL) -> Void
    private let glows = [CAGradientLayer(), CAGradientLayer()]

    init(isPrivate: Bool, open: @escaping (URL) -> Void) {
        self.open = open
        super.init(frame: .zero)
        wantsLayer = true
        // The logo's two colors, as soft light for the glass to pick up.
        for (glow, color) in zip(glows, [NSColor.systemOrange, NSColor.systemTeal]) {
            glow.type = .radial
            glow.colors = [color.withAlphaComponent(isPrivate ? 0.08 : 0.28).cgColor, color.withAlphaComponent(0).cgColor]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(glow)
        }

        logo.wantsLayer = true
        logo.setAccessibilityElement(false)
        let search = capsule(around: field)
        favorites.orientation = .vertical
        let stack = NSStackView(views: [logo, search, favorites])
        stack.orientation = .vertical
        stack.spacing = 28
        if isPrivate {
            let note = NSTextField(labelWithString: tr("Private window: history and cookies are forgotten when it closes."))
            note.textColor = .secondaryLabelColor
            stack.insertArrangedSubview(note, at: 2)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let centered = stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        centered.priority = .defaultLow
        let wide = search.widthAnchor.constraint(equalToConstant: 520)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 112), logo.heightAnchor.constraint(equalToConstant: 112),
            wide, search.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48),
            search.heightAnchor.constraint(equalToConstant: 40),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor), centered,
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 68),
        ])
        reload()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let size = max(bounds.width, bounds.height)
        glows[0].frame = CGRect(x: -size * 0.45, y: bounds.midY - size * 0.6, width: size, height: size)
        glows[1].frame = CGRect(x: bounds.width - size * 0.55, y: bounds.midY - size * 0.4, width: size, height: size)
    }

    /// Small windows give the logo's space to the favorites.
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        logo.isHidden = size.height < 440
    }

    /// The search field stays still, so it is ready to type in from the first moment.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        layoutSubtreeIfNeeded()
        Motion.appear(logo)
        for (index, tile) in tiles.enumerated() { Motion.appear(tile, delay: 0.04 + Double(index) * 0.025) }
    }

    /// Fades out over the page that takes its place, ignoring clicks meanwhile.
    func leave() {
        isLeaving = true
        window?.makeFirstResponder(nil)
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        Motion.run(0.2, { animator().alphaValue = 0 }, then: removeFromSuperview)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }

    func reload() {
        favorites.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // shortcut: shows the first 16, scroll if people keep more. All of them stay reachable from the address bar.
        let pages = Array(Library.shared.favorites.prefix(16))
        if pages.isEmpty {
            let hint = NSTextField(labelWithString: tr("Press ⌘D on a page to keep it here."))
            hint.textColor = .secondaryLabelColor
            favorites.addArrangedSubview(hint)
        }
        tiles = pages.map(tile)
        if !tiles.isEmpty {
            let grid = NSGridView(views: stride(from: 0, to: tiles.count, by: 4).map { Array(tiles[$0..<min($0 + 4, tiles.count)]) })
            grid.columnSpacing = 16
            grid.rowSpacing = 16
            // Without a fixed width the last column stretches and the grid is no longer centered.
            grid.widthAnchor.constraint(equalToConstant: CGFloat(min(tiles.count, 4)) * 112 - 16).isActive = true
            favorites.addArrangedSubview(grid)
        }
    }

    private func tile(_ page: Page) -> FavoriteButton {
        let button = FavoriteButton(page: page)
        button.target = self
        button.action = #selector(openFavorite(_:))
        let remove = NSMenuItem(title: tr("Remove from Favorites"), action: #selector(removeFavorite(_:)), keyEquivalent: "")
        remove.target = self
        remove.representedObject = page.url
        button.menu = NSMenu()
        button.menu?.addItem(remove)
        return button
    }

    @objc private func openFavorite(_ sender: FavoriteButton) { open(sender.page.url) }

    @objc private func removeFavorite(_ sender: NSMenuItem) {
        guard let page = Library.shared.favorites.first(where: { $0.url == sender.representedObject as? URL }) else { return }
        Library.shared.toggleFavorite(page)
        Tab.all.forEach { $0.startPage?.reload() }
    }
}

private final class FavoriteButton: NSButton {
    let page: Page

    init(page: Page) {
        self.page = page
        super.init(frame: .zero)
        title = page.title.isEmpty ? displayName(for: page.url) : page.title
        isBordered = false
        wantsLayer = true
        imagePosition = .imageAbove
        imageHugsTitle = true
        font = .systemFont(ofSize: 11)
        cell?.lineBreakMode = .byTruncatingTail
        allowsExpansionToolTips = true
        image = Self.tile(for: page)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 96), heightAnchor.constraint(equalToConstant: 88)])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var isHovered = false { didSet { Motion.resize(self, to: isHovered ? 1.07 : 1) } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        Motion.resize(self, to: 0.93)
        super.mouseDown(with: event)
        Motion.resize(self, to: isHovered ? 1.07 : 1)
    }

    /// The site's icon on a rounded tile, or its first letter.
    private static func tile(for page: Page) -> NSImage {
        let icon = page.icon.flatMap(NSImage.init(data:))
        let letter = displayName(for: page.url).prefix(1).uppercased()
        // The empty strip at the bottom keeps the name off the tile: buttons have no setting for that gap.
        return NSImage(size: NSSize(width: 56, height: 64), flipped: false) { _ in
            let rect = NSRect(x: 0, y: 8, width: 56, height: 56)
            // Site icons are drawn for light backgrounds: black ones would vanish on a dark tile.
            (icon == nil ? NSColor.labelColor.withAlphaComponent(0.09) : NSColor.white.withAlphaComponent(0.9)).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            if let icon = icon {
                icon.draw(in: rect.insetBy(dx: 12, dy: 12))
            } else {
                let text = NSAttributedString(string: letter, attributes: [
                    .font: NSFont.systemFont(ofSize: 24, weight: .semibold), .foregroundColor: NSColor.labelColor,
                ])
                let size = text.size()
                text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            }
            return true
        }
    }
}
