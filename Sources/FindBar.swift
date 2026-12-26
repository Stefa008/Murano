import AppKit
import WebKit

/// Find in page, floating at the top right of the page.
final class FindBar: NSView, NSSearchFieldDelegate {
    private let field = NSSearchField()
    private let status = NSTextField(labelWithString: "")
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        field.placeholderString = tr("Find on page")
        field.delegate = self
        field.widthAnchor.constraint(equalToConstant: 200).isActive = true
        status.textColor = .secondaryLabelColor
        func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
            let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label)!, target: self, action: action)
            button.isBordered = false
            button.toolTip = label
            button.widthAnchor.constraint(equalToConstant: 24).isActive = true
            return button
        }
        let row = NSStackView(views: [
            field, status,
            button("chevron.up", tr("Previous"), #selector(findPrevious(_:))),
            button("chevron.down", tr("Next"), #selector(findNext(_:))),
            button("xmark", tr("Close"), #selector(close)),
        ])
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 10)

        let background: NSView
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 20
            glass.contentView = row
            background = glass
        } else {
            let blur = NSVisualEffectView()
            blur.material = .popover
            blur.blendingMode = .withinWindow
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 10
            blur.addSubview(row)
            background = blur
        }
        addSubview(background)
        heightAnchor.constraint(equalToConstant: 40).isActive = true
        for (inner, outer) in [(background, self as NSView), (row, background)] {
            inner.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                inner.topAnchor.constraint(equalTo: outer.topAnchor), inner.bottomAnchor.constraint(equalTo: outer.bottomAnchor),
                inner.leadingAnchor.constraint(equalTo: outer.leadingAnchor), inner.trailingAnchor.constraint(equalTo: outer.trailingAnchor),
            ])
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func focus() { window?.makeFirstResponder(field) }

    @objc func findNext(_ sender: Any?) { find(backwards: false) }
    @objc func findPrevious(_ sender: Any?) { find(backwards: true) }

    private func find(backwards: Bool) {
        let text = field.stringValue
        guard !text.isEmpty else { return status.stringValue = "" }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        webView?.find(text, configuration: configuration) { [weak self] in
            self?.status.stringValue = $0.matchFound ? "" : tr("Not found")
        }
    }

    @objc func close() {
        let webView = self.webView
        removeFromSuperview()
        webView?.window?.makeFirstResponder(webView)
    }

    func controlTextDidChange(_ notification: Notification) { find(backwards: false) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): find(backwards: NSEvent.modifierFlags.contains(.shift))
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }
}
