import Foundation

public enum ThemeChoice: String, Codable, CaseIterable, Sendable {
    case system, light, dark, black
}

public struct SpendingSettings: Codable, Hashable, Sendable {
    public var theme: ThemeChoice
    public var textSize: TextSize

    public init(theme: ThemeChoice = .system, textSize: TextSize = .standard) {
        self.theme = theme; self.textSize = textSize
    }

    private enum CodingKeys: String, CodingKey { case theme, textSize }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decodeIfPresent(String.self, forKey: .theme)
        theme = raw.flatMap(ThemeChoice.init(rawValue:)) ?? .system
        let size = try c.decodeIfPresent(String.self, forKey: .textSize)
        textSize = size.flatMap(TextSize.init(rawValue:)) ?? .standard
    }
}

public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small, standard, large, larger

    public var scale: Double {
        switch self {
        case .small: return 1.0
        case .standard: return 1.08
        case .large: return 1.18
        case .larger: return 1.3
        }
    }
}
