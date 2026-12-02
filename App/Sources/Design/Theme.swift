import Observation
import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let a = s.count == 8 ? Double((v >> 24) & 0xFF) / 255 : 1
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: a)
    }

    var hex: String {
        let c = UIColor(self).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)
        let comps = c?.components ?? [0, 0, 0, 1]
        let r = Int((comps[0] * 255).rounded()), g = Int((comps[min(1, comps.count - 1)] * 255).rounded()),
            b = Int((comps[min(2, comps.count - 1)] * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

/// A complete palette. Built-in themes + one custom theme the user designs.
struct Palette: Identifiable, Hashable {
    let id: String
    var name: String
    var dark: Bool
    var background: Color
    var surface: Color
    var elevated: Color
    var text: Color
    var secondary: Color
    var accent: Color
    var accent2: Color
    var userBubble: Color
    var charBubble: Color
    var stroke: Color
    var glow: Color

    var onAccent: Color { dark ? Color(hex: "#1A1208") : .white }
    var scheme: ColorScheme { dark ? .dark : .light }
}

extension Palette {
    static let nocturne = Palette(id: "nocturne", name: "Nocturne", dark: true, background: Color(hex: "#0B0910"),
        surface: Color(hex: "#15111C"), elevated: Color(hex: "#1E1828"), text: Color(hex: "#F4EFE8"),
        secondary: Color(hex: "#A79FB1"), accent: Color(hex: "#E9B872"), accent2: Color(hex: "#C9728A"),
        userBubble: Color(hex: "#3A2A1C"), charBubble: Color(hex: "#1E1828"), stroke: Color.white.opacity(0.08),
        glow: Color(hex: "#7A4A8C"))
    static let oled = Palette(id: "oled", name: "Black", dark: true, background: .black, surface: Color(hex: "#0E0E10"),
        elevated: Color(hex: "#18181B"), text: Color(hex: "#F5F5F7"), secondary: Color(hex: "#8E8E93"),
        accent: Color(hex: "#E9B872"), accent2: Color(hex: "#8FA8FF"), userBubble: Color(hex: "#2B2419"),
        charBubble: Color(hex: "#151517"), stroke: Color.white.opacity(0.07), glow: Color(hex: "#3B3B46"))
    static let midnight = Palette(id: "midnight", name: "Midnight", dark: true, background: Color(hex: "#070B16"),
        surface: Color(hex: "#0F1626"), elevated: Color(hex: "#162036"), text: Color(hex: "#EAF0FF"),
        secondary: Color(hex: "#8E9BB8"), accent: Color(hex: "#8FB4FF"), accent2: Color(hex: "#B48CFF"),
        userBubble: Color(hex: "#1D2C4F"), charBubble: Color(hex: "#131C30"), stroke: Color.white.opacity(0.08),
        glow: Color(hex: "#2E4C8F"))
    static let rose = Palette(id: "rose", name: "Rosewood", dark: true, background: Color(hex: "#120A0D"),
        surface: Color(hex: "#1D1116"), elevated: Color(hex: "#28171E"), text: Color(hex: "#FBEFF1"),
        secondary: Color(hex: "#BFA0A8"), accent: Color(hex: "#F19CAF"), accent2: Color(hex: "#E9B872"),
        userBubble: Color(hex: "#4A2430"), charBubble: Color(hex: "#24151B"), stroke: Color.white.opacity(0.08),
        glow: Color(hex: "#8C3B55"))
    static let forest = Palette(id: "forest", name: "Evergreen", dark: true, background: Color(hex: "#070D0B"),
        surface: Color(hex: "#0F1A16"), elevated: Color(hex: "#162520"), text: Color(hex: "#ECF5EF"),
        secondary: Color(hex: "#93ABA0"), accent: Color(hex: "#9ED9B4"), accent2: Color(hex: "#E9C98A"),
        userBubble: Color(hex: "#1F3A2E"), charBubble: Color(hex: "#13201B"), stroke: Color.white.opacity(0.08),
        glow: Color(hex: "#2F6B52"))
    static let paper = Palette(id: "paper", name: "Paper", dark: false, background: Color(hex: "#F7F3EE"),
        surface: Color(hex: "#FFFFFF"), elevated: Color(hex: "#FFFFFF"), text: Color(hex: "#1B1622"),
        secondary: Color(hex: "#6E6676"), accent: Color(hex: "#A8742F"), accent2: Color(hex: "#A6506A"),
        userBubble: Color(hex: "#F1E2CC"), charBubble: Color(hex: "#FFFFFF"), stroke: Color.black.opacity(0.08),
        glow: Color(hex: "#E8C9A0"))
    static let mist = Palette(id: "mist", name: "Mist", dark: false, background: Color(hex: "#F1F3F7"),
        surface: Color(hex: "#FFFFFF"), elevated: Color(hex: "#FFFFFF"), text: Color(hex: "#141821"),
        secondary: Color(hex: "#667085"), accent: Color(hex: "#4E6EF2"), accent2: Color(hex: "#9A63E8"),
        userBubble: Color(hex: "#DCE4FF"), charBubble: Color(hex: "#FFFFFF"), stroke: Color.black.opacity(0.07),
        glow: Color(hex: "#B9C8FF"))

    static let builtIn: [Palette] = [.nocturne, .oled, .midnight, .rose, .forest, .paper, .mist]
}

@Observable
final class ThemeStore {
    var themeId: String { didSet { save() } }
    var followSystem: Bool { didSet { save() } }
    var customAccent: Color { didSet { save() } }
    var customBackground: Color { didSet { save() } }
    var customDark: Bool { didSet { save() } }
    var haptics: Bool { didSet { UserDefaults.standard.set(haptics, forKey: "mr.haptics"); Haptics.enabled = haptics } }
    var systemDark = true

    init() {
        let d = UserDefaults.standard
        themeId = d.string(forKey: "mr.theme") ?? "nocturne"
        followSystem = d.bool(forKey: "mr.theme.system")
        customAccent = Color(hex: d.string(forKey: "mr.theme.accent") ?? "#E9B872")
        customBackground = Color(hex: d.string(forKey: "mr.theme.bg") ?? "#120E18")
        customDark = d.object(forKey: "mr.theme.dark") as? Bool ?? true
        haptics = d.object(forKey: "mr.haptics") as? Bool ?? true
        Haptics.enabled = haptics
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(themeId, forKey: "mr.theme")
        d.set(followSystem, forKey: "mr.theme.system")
        d.set(customAccent.hex, forKey: "mr.theme.accent")
        d.set(customBackground.hex, forKey: "mr.theme.bg")
        d.set(customDark, forKey: "mr.theme.dark")
    }

    var custom: Palette {
        let base = customDark ? Palette.nocturne : Palette.paper
        var p = base
        p = Palette(id: "custom", name: "Custom", dark: customDark, background: customBackground,
                    surface: customBackground.mix(customDark ? .white : .black, 0.05),
                    elevated: customBackground.mix(customDark ? .white : .black, 0.09), text: base.text,
                    secondary: base.secondary, accent: customAccent, accent2: base.accent2,
                    userBubble: customAccent.mix(customBackground, 0.72), charBubble: customBackground.mix(customDark ? .white : .black, 0.08),
                    stroke: base.stroke, glow: customAccent.mix(customBackground, 0.5))
        return p
    }

    var palette: Palette {
        if followSystem { return systemDark ? .nocturne : .paper }
        if themeId == "custom" { return custom }
        return Palette.builtIn.first { $0.id == themeId } ?? .nocturne
    }
}

extension Color {
    /// Linear mix in sRGB (works on iOS 17; Color.mix is iOS 18+).
    func mix(_ other: Color, _ t: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(t)
        return Color(.sRGB, red: Double(r1 + (r2 - r1) * k), green: Double(g1 + (g2 - g1) * k),
                     blue: Double(b1 + (b2 - b1) * k), opacity: Double(a1 + (a2 - a1) * k))
    }
}

// MARK: - Environment

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.nocturne }

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: - Type

enum MRFont {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .custom(weight == .bold || weight == .heavy ? "PlayfairDisplay-Bold" : "PlayfairDisplay-SemiBold", size: size, relativeTo: .title)
    }

    /// Reading fonts for chats.
    static func reading(_ id: String?, size: CGFloat, italic: Bool = false, bold: Bool = false) -> Font {
        var f: Font
        switch id ?? "system" {
        case "serif": f = .system(size: size, design: .serif)
        case "rounded": f = .system(size: size, design: .rounded)
        case "mono": f = .system(size: size * 0.94, design: .monospaced)
        case "literata":
            f = .custom(italic ? "Literata-Italic" : (bold ? "Literata-SemiBold" : "Literata-Regular"), size: size, relativeTo: .body)
            return f
        case "playfair": f = .custom("PlayfairDisplay-SemiBold", size: size, relativeTo: .body); return f
        default: f = .system(size: size)
        }
        if italic { f = f.italic() }
        if bold { f = f.weight(.semibold) }
        return f
    }

    static let readingOptions: [(String, String)] = [("system", "SF Pro"), ("serif", "New York"), ("literata", "Literata"),
                                                     ("rounded", "Rounded"), ("mono", "Mono"), ("playfair", "Playfair")]
}

// MARK: - Haptics

enum Haptics {
    static var enabled = true
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let softGen = UIImpactFeedbackGenerator(style: .soft)
    private static let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private static let selectGen = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()

    static func light() { if enabled { lightGen.impactOccurred() } }
    static func medium() { if enabled { mediumGen.impactOccurred() } }
    static func soft() { if enabled { softGen.impactOccurred(intensity: 0.7) } }
    static func rigid() { if enabled { rigidGen.impactOccurred() } }
    static func select() { if enabled { selectGen.selectionChanged() } }
    static func success() { if enabled { notify.notificationOccurred(.success) } }
    static func warning() { if enabled { notify.notificationOccurred(.warning) } }
    static func error() { if enabled { notify.notificationOccurred(.error) } }
}
