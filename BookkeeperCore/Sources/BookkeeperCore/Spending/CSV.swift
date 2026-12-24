import Foundation

public enum CSV {
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var rowOpen = false

        var chars = Array(text.unicodeScalars)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }

        func endField() { row.append(field); field = "" }
        func endRow() { endField(); rows.append(row); row = []; rowOpen = false }

        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.unicodeScalars.append("\""); i += 1 }
                    else { quoted = false }
                } else {
                    field.unicodeScalars.append(c)
                }
            } else {
                switch c {
                case "\"": quoted = true; rowOpen = true
                case ",": endField(); rowOpen = true
                case "\r":
                    endRow()
                    if i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                case "\n": endRow()
                default: field.unicodeScalars.append(c); rowOpen = true
                }
            }
            i += 1
        }
        if rowOpen || !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}
