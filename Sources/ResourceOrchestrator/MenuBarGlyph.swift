import AppKit

enum MenuBarGlyph {
    static func image() -> NSImage {
        if let url = Bundle.main.url(forResource: "bouncer-template-18@2x", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            img.size = NSSize(width: 18, height: 18)
            img.isTemplate = true
            return img
        }
        let fallback = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: "Mac Resource Orchestrator")
            ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }
}
