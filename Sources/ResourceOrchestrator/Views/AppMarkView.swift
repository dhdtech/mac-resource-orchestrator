import SwiftUI
import AppKit

/// The Bouncer app icon (from the bundle), with a gradient fallback when running outside a bundle.
struct AppMarkView: View {
    let size: CGFloat
    var cornerRadius: CGFloat { size * 0.28 }

    var body: some View {
        Group {
            if let icon = Self.icon() {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.blue, Theme.blueInk],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                    .overlay(
                        Image(nsImage: MenuBarGlyph.image())
                            .resizable()
                            .renderingMode(.template)
                            .foregroundColor(.white)
                            .frame(width: size * 0.55, height: size * 0.55)
                    )
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: Theme.blue.opacity(0.18), radius: size * 0.1, x: 0, y: size * 0.06)
        .accessibilityHidden(true)
    }

    private static let cachedIcon: NSImage? = loadIcon()

    static func icon() -> NSImage? {
        cachedIcon
    }

    private static func loadIcon() -> NSImage? {
        if let appIcon = NSImage(named: NSImage.applicationIconName) {
            return appIcon
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }
}
