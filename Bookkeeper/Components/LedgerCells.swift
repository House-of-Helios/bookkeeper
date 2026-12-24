import SwiftUI
import BookkeeperCore

enum Ledger {
    static let radius: CGFloat = 5
    static let rowHeight: CGFloat = 22

    static func mono(_ size: CGFloat) -> Font { .custom("RobotoMono-Bold", size: size * Look.shared.textScale) }

    static func width(_ text: String, size: CGFloat, tracking: CGFloat = 0) -> CGFloat {
        let font = NSFont(name: "RobotoMono-Bold", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .bold)
        let w = (text as NSString).size(withAttributes: [.font: font]).width
        return w + tracking * CGFloat(max(text.count - 1, 0))
    }

    static func value(_ d: Decimal?) -> String {
        guard let d else { return "—" }
        let v = NSDecimalNumber(decimal: d).doubleValue
        if abs(v) >= 100_000 {
            return v.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        }
        return v.formatted(.number.precision(.fractionLength(1)))
    }

    static func ink(on fill: Color) -> Color {
        let ns = NSColor(fill).usingColorSpace(.sRGB) ?? .white
        let l = 0.2126 * ns.redComponent + 0.7152 * ns.greenComponent + 0.0722 * ns.blueComponent
        return l > 0.62 ? Color(hex: "#0B0B0B") : .white
    }

    static func change(_ up: Bool) -> Color {
        let ink = Look.shared.ink
        if ink.isDark { return Color(hex: up ? "#7FBF6B" : "#F4A07A") }
        return up ? ink.up : ink.warm
    }

    @MainActor static func fill(for token: Token) -> Color {
        IconCache.shared.tint(for: token) ?? Palette.token(token.colorHex)
    }
}

struct NetworkTab: View {
    let letter: String
    let color: Color

    var fullName: String = ""
    var height: CGFloat = 0

    private var spelledOut: Bool {
        height >= CGFloat(fullName.count) * 8.5 + 18
    }

    var body: some View {
        RoundedRectangle(cornerRadius: Ledger.radius)
            .fill(color)
            .frame(width: 30)
            .overlay {
                if spelledOut {
                    Text(fullName.uppercased())
                        .font(Ledger.mono(11)).tracking(1.4)
                        .foregroundStyle(Ledger.ink(on: color))
                        .fixedSize()
                        .rotationEffect(.degrees(-90))
                } else {
                    Text(letter.uppercased())
                        .font(Ledger.mono(14))
                        .foregroundStyle(Ledger.ink(on: color))
                }
            }
            .help(fullName)
    }
}
