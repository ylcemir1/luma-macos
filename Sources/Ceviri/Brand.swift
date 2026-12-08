import AppKit

enum Brand {
    static let logo: NSImage = {
        if let url = Bundle.main.url(forResource: "luma-mark", withExtension: "png"), let image = NSImage(contentsOf: url) { return image }
        let devURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Assets/luma-mark.png")
        if let image = NSImage(contentsOf: devURL) { return image }
        return NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Luma")!
    }()
    static let menuIcon: NSImage = {
        let image: NSImage
        if let url = Bundle.main.url(forResource: "luma-menu", withExtension: "png"), let asset = NSImage(contentsOf: url) { image = asset }
        else { image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Luma")! }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "Luma"
        return image
    }()
}
