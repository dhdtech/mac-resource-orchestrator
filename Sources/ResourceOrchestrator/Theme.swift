import SwiftUI
import AppKit

public enum Theme {
    static func color(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        color(light: light, dark: dark, alphaLight: alpha, alphaDark: alpha)
    }

    static func color(light: UInt32, dark: UInt32, alphaLight: CGFloat, alphaDark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? alphaDark : alphaLight)
        })
    }

    public static let panel = color(light: 0xFAFAFC, dark: 0x1E1F23, alphaLight: 0.86, alphaDark: 0.84)
    public static let card = color(light: 0xFFFFFF, dark: 0x232428)
    public static let ink = color(light: 0x1C1C1E, dark: 0xF4F4F6)
    public static let ink2 = color(light: 0x48484A, dark: 0xB8B8BE)
    public static let muted = color(light: 0x636366, dark: 0xA0A0A6)
    public static let line = color(light: 0x3C3C43, dark: 0xFFFFFF, alphaLight: 0.14, alphaDark: 0.1)
    public static let lineStrong = color(light: 0x3C3C43, dark: 0xFFFFFF, alphaLight: 0.22, alphaDark: 0.18)
    public static let tint = color(light: 0x767680, dark: 0xFFFFFF, alpha: 0.08)
    public static let blue = color(light: 0x0A84FF, dark: 0x5FA8FF)
    public static let blueInk = color(light: 0x0057C2, dark: 0x5FA8FF)
    public static let green = color(light: 0x30B15A, dark: 0x4CC472)
    public static let greenInk = color(light: 0x1F7A43, dark: 0x4CC472)
    public static let red = color(light: 0xFF3B30, dark: 0xFF6961)
    public static let redInk = color(light: 0xC81E1E, dark: 0xFF8A80)
    public static let cpuStat = color(light: 0xC2410C, dark: 0xFDBA74)
    public static let cpuHot = color(light: 0xC81E1E, dark: 0xFF7A6E)
    public static let ramStat = color(light: 0x52525B, dark: 0x9A9AA1)
    public static let ruleInk = color(light: 0x1F6B3A, dark: 0x8EDCA6)
    public static let ruleBg = color(light: 0x30B15A, dark: 0x4CC472, alphaLight: 0.12, alphaDark: 0.16)
    public static let focus = color(light: 0x0A6EDB, dark: 0x5FA8FF)
    public static let switchOff = color(light: 0x787880, dark: 0xFFFFFF, alpha: 0.32)
    public static let switchKnob = color(light: 0xFFFFFF, dark: 0xFFFFFF)
    public static let cardHover = color(light: 0x767680, dark: 0xFFFFFF, alphaLight: 0.05, alphaDark: 0.05)
    public static let cardShadow = color(light: 0x141E3C, dark: 0x000000, alphaLight: 0.06, alphaDark: 0.3)
    public static let cardOutline = color(light: 0x141E3C, dark: 0xFFFFFF, alphaLight: 0.06, alphaDark: 0.07)
    public static let segOn = color(light: 0xFFFFFF, dark: 0x3A3B40)
    public static let segOnShadow = color(light: 0x000000, dark: 0x000000, alphaLight: 0.12, alphaDark: 0.45)
    public static let sidebarBg = color(light: 0xF0F1F6, dark: 0xFFFFFF, alphaLight: 0.62, alphaDark: 0.03)
    public static let toastBg = color(light: 0x1C1C1E, dark: 0x3A3B40, alphaLight: 0.92, alphaDark: 0.96)
    public static let toastInk = color(light: 0xFFFFFF, dark: 0xFFFFFF)
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}
