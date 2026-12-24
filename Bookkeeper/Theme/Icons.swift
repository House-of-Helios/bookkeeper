import AppKit

enum Icons {
    static func exists(_ name: String?) -> Bool {
        guard let name, !name.isEmpty else { return false }
        return NSImage(named: name) != nil
    }
}
