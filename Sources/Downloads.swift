import AppKit
import WebKit

/// Saves downloads to ~/Downloads and lists them in the toolbar. Shared, so a download survives closing its tab.
final class Downloads: NSObject, WKDownloadDelegate, NSMenuDelegate {
    static let shared = Downloads()

    private final class Item {
        let file: URL
        /// Nil once finished.
        var download: WKDownload?
        var observer: NSKeyValueObservation?
        init(file: URL, download: WKDownload) { (self.file, self.download) = (file, download) }
    }
    /// This session's downloads, oldest first.
    private var items: [Item] = []
    private var active: [Item] { items.filter { $0.download != nil } }
    var isActive: Bool { !active.isEmpty }
    var isEmpty: Bool { items.isEmpty }

    private(set) lazy var menu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()

    // MARK: WebKit

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        // The name comes from the server: keep only its last component.
        var name = (suggestedFilename as NSString).lastPathComponent
        if ["", ".", "..", "/"].contains(name) { name = "download" }
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var file = folder.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: file.path) || active.contains(where: { $0.file == file }) {
            file = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        let item = Item(file: file, download: download)
        item.observer = download.progress.observe(\.fractionCompleted) { [weak self] _, _ in
            DispatchQueue.main.async { self?.changed() }
        }
        items.append(item)
        changed()
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = items.first(where: { $0.download === download }) else { return }
        item.download = nil
        item.observer = nil
        // Quarantine makes Gatekeeper check downloaded apps before they open.
        var values = URLResourceValues(), file = item.file
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
        do { try file.setResourceValues(values) } catch { NSApp.presentError(error) }
        // Makes the Downloads stack in the Dock bounce.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: file.path)
        changed()
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        // Already gone if the user cancelled it.
        guard let index = items.firstIndex(where: { $0.download === download }) else { return }
        items.remove(at: index)
        changed()
        NSApp.presentError(error)
    }

    // MARK: Toolbar

    private func changed() { Tab.all.forEach { $0.showDownloads() } }

    /// A ring that fills up while something is downloading.
    var icon: NSImage {
        let running = active
        guard !running.isEmpty else {
            return NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Downloads")!
        }
        let fraction = running.map { $0.download!.progress.fractionCompleted }.reduce(0, +) / Double(running.count)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            func ring(_ part: Double, _ alpha: CGFloat) {
                let path = NSBezierPath()
                path.appendArc(withCenter: center, radius: 7.5, startAngle: 90, endAngle: 90 - 360 * CGFloat(part), clockwise: true)
                path.lineWidth = 2
                NSColor.black.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }
            ring(0.9999, 0.25)
            if fraction > 0 { ring(min(fraction, 0.9999), 1) }
            NSColor.black.setFill()
            NSBezierPath(rect: NSRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Downloading, \(Int(fraction * 100)) percent"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for item in items.reversed() {
            let entry = NSMenuItem(title: item.file.lastPathComponent, action: nil, keyEquivalent: "")
            entry.representedObject = item
            entry.target = self
            if let download = item.download {
                entry.title += " — \(Int(download.progress.fractionCompleted * 100))%"
                let cancel = NSMenuItem(title: "Cancel Download", action: #selector(cancel(_:)), keyEquivalent: "")
                cancel.target = self
                cancel.representedObject = item
                entry.submenu = NSMenu()
                entry.submenu?.addItem(cancel)
            } else {
                entry.action = #selector(reveal(_:))
                entry.toolTip = "Show in Finder"
                entry.image = NSWorkspace.shared.icon(forFile: item.file.path)
                entry.image?.size = NSSize(width: 16, height: 16)
            }
            menu.addItem(entry)
        }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? Item else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.file])
    }

    @objc private func cancel(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? Item, let download = item.download else { return }
        items.removeAll { $0 === item }
        download.cancel { _ in }
        changed()
    }
}
