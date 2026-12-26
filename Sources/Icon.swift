import AppKit

/// The two app icons. The raw value is both the file name in Resources and the saved preference.
enum AppIcon: String, CaseIterable {
    case murano = "Murano", murrina = "Murrina"

    static var saved: AppIcon? { UserDefaults.standard.string(forKey: "icon").flatMap(AppIcon.init) }

    var image: NSImage { NSImage(contentsOf: Bundle.main.url(forResource: rawValue, withExtension: "icns")!)! }

    // shortcut: only changes the Dock while the app runs, Finder keeps the logo. Changing the file's icon would
    // break the code signature; a Dock tile plug-in is the way if the choice must survive quitting.
    func apply() { NSApp.applicationIconImage = image }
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
        alert.messageText = "Choose your icon"
        alert.informativeText = "You can change it later from the Murano menu."
        alert.icon = AppIcon.murano.image
        alert.accessoryView = row
        alert.addButton(withTitle: "Done")
        show(choice)
        alert.runModal()
        UserDefaults.standard.set(choice.rawValue, forKey: "icon")
    }

    @objc private func pick(_ sender: NSButton) { show(AppIcon.allCases[sender.tag]) }

    private func show(_ icon: AppIcon) {
        choice = icon
        for radio in radios { radio.state = AppIcon.allCases[radio.tag] == icon ? .on : .off }
        icon.apply()
    }
}
