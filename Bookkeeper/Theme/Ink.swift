import SwiftUI
import AppKit
import BookkeeperCore

struct Ink: Equatable {
    var ground: Color, card: Color, pill: Color
    var text: Color, muted: Color, faint: Color
    var track: Color, rule: Color, hover: Color, active: Color
    var up: Color, warm: Color, scrim: Color
    var shadow: Color
    var isDark: Bool

    var colorScheme: ColorScheme { isDark ? .dark : .light }

    static let day = Ink(
        ground: Color(hex: "#faf6ee"), card: Color(hex: "#f1eee8"), pill: Color(hex: "#e9e4da"),
        text: Color(hex: "#2e363d"), muted: Color(hex: "#585d62"), faint: Color(hex: "#8a8f94"),
        track: Color(hex: "#ddd6ca"), rule: Color(hex: "#e4ddd0"), hover: Color(hex: "#f3eee4"),
        active: Color(hex: "#fffdf8"), up: Color(hex: "#3f9a4a"), warm: Color(hex: "#c2410c"),
        scrim: Color(hex: "#1b2025").opacity(0.28), shadow: Color(hex: "#2e363d").opacity(0.10),
        isDark: false)

    static let night = Ink(
        ground: Color(hex: "#1b2025"), card: Color(hex: "#252b31"), pill: Color(hex: "#2e353c"),
        text: Color(hex: "#eef0f1"), muted: Color(hex: "#a7afb6"), faint: Color(hex: "#7f8a94"),
        track: Color(hex: "#3a424a"), rule: Color(hex: "#2c333a"), hover: Color(hex: "#222830"),
        active: Color(hex: "#3a424a"), up: Color(hex: "#74d68a"), warm: Color(hex: "#ff8a3d"),
        scrim: .black.opacity(0.5), shadow: .black.opacity(0.35), isDark: true)

    static let bookkeeperBlack = Ink(
        ground: Color(hex: "#000000"), card: Color(hex: "#141414"), pill: Color(hex: "#1e1e1e"),
        text: Color(hex: "#ffffff"), muted: Color(hex: "#9a9a9a"), faint: Color(hex: "#5e5e5e"),
        track: Color(hex: "#2e2e2e"), rule: Color(hex: "#1c1c1c"), hover: Color(hex: "#0c0c0c"),
        active: Color(hex: "#2a2a2a"), up: Color(hex: "#7ed321"), warm: Color(hex: "#f05e1c"),
        scrim: .black.opacity(0.6), shadow: .black.opacity(0.6), isDark: true)

    static func resolve(_ choice: ThemeChoice, systemIsDark: Bool) -> Ink {
        switch choice {
        case .system: return systemIsDark ? .night : .day
        case .light:  return .day
        case .dark:   return .night
        case .black:  return .bookkeeperBlack
        }
    }
}

@Observable
final class Look {
    static let shared = Look()
    var ink: Ink = .bookkeeperBlack
    var textScale: CGFloat = 1.08

    static let barHeight: CGFloat = 21
    static let panelTitle: CGFloat = 34
    static var panelCap: CGFloat { panelTitle * 0.70 * Look.shared.textScale }
}

private struct InkKey: EnvironmentKey { static let defaultValue = Ink.night }

extension EnvironmentValues {
    var ink: Ink {
        get { self[InkKey.self] }
        set { self[InkKey.self] = newValue }
    }
}

@Observable
final class SystemAppearance {
    static let shared = SystemAppearance()
    private(set) var isDark: Bool = SystemAppearance.read()
    private var token: NSObjectProtocol?

    private init() {
        token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil, queue: .main) { [weak self] _ in self?.isDark = SystemAppearance.read() }
    }

    private static func read() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?.lowercased() == "dark"
    }
}

extension Color {
    static func lifted(_ hex: String, _ t: Double) -> Color {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)
        func ch(_ v: UInt64) -> Double {
            let c = Double(v & 0xFF)
            return (c + (255 - c) * t).rounded() / 255
        }
        return Color(.sRGB, red: ch(rgb >> 16), green: ch(rgb >> 8), blue: ch(rgb), opacity: 1)
    }

    static func shade(_ hex: String, _ k: Int, _ n: Int) -> Color {
        lifted(hex, n <= 1 ? 0 : Double(k) / Double(n - 1) * 0.45)
    }
}

enum Rings {
    static let bankingAir: CGFloat = (340 - 290 - 21) / 680
    static let cryptoAir: CGFloat = (340 - 286 - 19) / 680
    static var capTop: CGFloat { (0.978 - 0.70) * Look.panelTitle * Look.shared.textScale }
    static var backRow: CGFloat { 1.25 * Look.panelTitle * Look.shared.textScale }

    static func size(width: CGFloat, room: CGFloat, under: CGFloat, air: CGFloat) -> CGFloat {
        max(260, min(width, (room - under - capTop) / (1 - air)))
    }

    static func top(ring: CGFloat, air: CGFloat) -> CGFloat { capTop - ring * air }
}
