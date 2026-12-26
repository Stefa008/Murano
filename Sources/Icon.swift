import AppKit

/// The two app icons. The raw value is both the file name in Resources and the saved preference.
enum AppIcon: String, CaseIterable {
    case murano = "Murano", murrina = "Murrina"

    static var saved: AppIcon? { UserDefaults.standard.string(forKey: "icon").flatMap(AppIcon.init) }

    var image: NSImage { NSImage(contentsOf: Bundle.main.url(forResource: rawValue, withExtension: "icns")!)! }

    /// The Dock, while the app runs.
    func apply() { NSApp.applicationIconImage = image }

    /// Finder, Spotlight and the Dock after quitting. Fails harmlessly where the app can't be changed, like on the disk image.
    // shortcut: a custom icon passes normal signature checks but not `codesign --strict`. Look again when notarizing.
    func applyToFile() {
        let app = Bundle.main.bundlePath
        // An update replaces the app and its custom icon, so this runs at every launch but writes only when needed.
        guard FileManager.default.fileExists(atPath: app + "/Icon\r") != (self != .murano) else { return }
        NSWorkspace.shared.setIcon(self == .murano ? nil : image, forFile: app)
    }
}

/// Asks which icon to use: on first launch, and from the app menu.
final class IconPicker: NSObject {
    private var choice = AppIcon.saved ?? .murano
    private var radios: [NSButton] = []

    func run() {
        let columns: [NSView] = AppIcon.allCases.enumerated().map { index, icon in
            let image = icon.image
            image.size = NSSize(width: 112, height: 112)
            let picture = NSButton(image: image, target: self, action: #selector(pick(_:)))
            picture.isBordered = false
            // The radio button below says the same thing to VoiceOver.
            picture.setAccessibilityElement(false)
            let radio = NSButton(radioButtonWithTitle: icon.rawValue, target: self, action: #selector(pick(_:)))
            picture.tag = index
            radio.tag = index
            radios.append(radio)
            let column = NSStackView(views: [picture, radio])
            column.orientation = .vertical
            return column
        }
        let row = NSStackView(views: columns)
        row.spacing = 16
        row.setFrameSize(row.fittingSize)

        let alert = NSAlert()
        alert.messageText = tr("Choose your icon")
        alert.informativeText = tr("You can change it later from the Murano menu.")
        alert.icon = AppIcon.murano.image
        alert.accessoryView = row
        alert.addButton(withTitle: tr("Done"))
        show(choice)
        alert.runModal()
        UserDefaults.standard.set(choice.rawValue, forKey: "icon")
        choice.applyToFile()
    }

    @objc private func pick(_ sender: NSButton) { show(AppIcon.allCases[sender.tag]) }

    private func show(_ icon: AppIcon) {
        choice = icon
        for radio in radios { radio.state = AppIcon.allCases[radio.tag] == icon ? .on : .off }
        icon.apply()
    }
}
