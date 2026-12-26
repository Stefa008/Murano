import AppKit
import WebKit

/// Shows where a link goes while the pointer is on it, at the bottom left of the page.
final class LinkStatus: NSVisualEffectView, WKScriptMessageHandler {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        isHidden = true
        // The page already tells screen readers about its links.
        setAccessibilityElement(false)
        translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The script lives in a world of its own: pages can neither see it nor send it messages.
    func watch(_ controller: WKUserContentController) {
        let script = """
            let last = ''
            const tell = link => {
              const address = link ? String(link.href.baseVal ?? link.href).slice(0, 500) : ''
              if (address !== last) webkit.messageHandlers.link.postMessage(last = address)
            }
            addEventListener('mouseover', e => tell(e.composedPath().find(n => n.localName === 'a' && n.href)), true)
            document.documentElement.addEventListener('mouseleave', () => tell())
            addEventListener('pagehide', () => tell())
            """
        controller.add(self, contentWorld: .defaultClient, name: "link")
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        show(message.body as? String ?? "")
    }

    func show(_ address: String) {
        isHidden = address.isEmpty
        label.stringValue = address
    }

    func add(to content: NSView) {
        content.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, multiplier: 0.6),
        ])
    }
}
