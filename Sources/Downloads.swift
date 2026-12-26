import AppKit
import WebKit

/// Saves downloads to ~/Downloads. Shared, so a download survives closing its tab.
final class Downloads: NSObject, WKDownloadDelegate {
    static let shared = Downloads()
    private var active: [ObjectIdentifier: (download: WKDownload, file: URL)] = [:]
    var isActive: Bool { !active.isEmpty }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        // The name comes from the server: keep only its last component.
        var name = (suggestedFilename as NSString).lastPathComponent
        if ["", ".", "..", "/"].contains(name) { name = "download" }
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var file = folder.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: file.path) || active.values.contains(where: { $0.file == file }) {
            file = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        active[ObjectIdentifier(download)] = (download, file)
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard var file = active.removeValue(forKey: ObjectIdentifier(download))?.file else { return }
        // Quarantine makes Gatekeeper check downloaded apps before they open.
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
        do { try file.setResourceValues(values) } catch { NSApp.presentError(error) }
        // Makes the Downloads stack in the Dock bounce.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: file.path)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        active[ObjectIdentifier(download)] = nil
        NSApp.presentError(error)
    }
}
