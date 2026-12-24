import SwiftUI

enum Theme {
    static var ground: Color { Look.shared.ink.ground }
    static var raised: Color { Look.shared.ink.active }
    static var ink: Color { Look.shared.ink.text }
    static var dim: Color { Look.shared.ink.muted }
    static var rule: Color { Look.shared.ink.track }
    static var positive: Color { Look.shared.ink.up }
    static let negative = Color(hex: "#D0021B")
}
