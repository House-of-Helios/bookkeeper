import SwiftUI
import AppKit

enum AppFont {

    static func num(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("RobotoMono-Bold", size: size * Look.shared.textScale).weight(weight).monospacedDigit()
    }

    static func ui(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("RobotoMono-Bold", size: size * Look.shared.textScale).weight(weight)
    }

    static func eyebrow(_ size: CGFloat = 10.5) -> Font {
        .custom("RobotoMono-Bold", size: size * Look.shared.textScale)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        num(size, weight: weight)
    }
}

extension View {
    func eyebrowStyle() -> some View {
        self.font(AppFont.eyebrow())
            .tracking(1.1)
            .foregroundStyle(Palette.dim)
    }
}

enum HouseFont {
    static func jost(_ size: CGFloat, _ weight: CGFloat = 400) -> Font {
        Font(variable("Jost-Regular", size: size * Look.shared.textScale, axes: [wght: weight]))
    }

    static func fraunces(_ size: CGFloat, _ weight: CGFloat = 600) -> Font {
        let size = size * Look.shared.textScale
        return Font(variable("Fraunces-Regular", size: size,
                      axes: [wght: weight, opsz: min(144, max(9, size)), wonk: 0, soft: 0]))
    }

    static func raw(_ size: CGFloat) -> Font {
        Font(variable("RobotoMono-Regular", size: size * Look.shared.textScale, axes: [wght: 400]))
    }

    static func nsJost(_ size: CGFloat, _ weight: CGFloat = 400) -> NSFont {
        variable("Jost-Regular", size: size * Look.shared.textScale, axes: [wght: weight])
    }

    private static let wght = 0x7767_6874, opsz = 0x6F70_737A, wonk = 0x574F_4E4B, soft = 0x534F_4654

    private static var cache: [String: NSFont] = [:]
    private static let lock = NSLock()

    private static func variable(_ name: String, size: CGFloat, axes: [Int: CGFloat]) -> NSFont {
        let key = "\(name)|\(size)|\(axes.sorted { $0.key < $1.key })"
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        let variation = Dictionary(uniqueKeysWithValues: axes.map { (NSNumber(value: $0.key), NSNumber(value: Double($0.value))) })
        let descriptor = NSFontDescriptor(fontAttributes: [
            .name: name,
            NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): variation,
        ])
        let font = NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
        cache[key] = font
        return font
    }
}
