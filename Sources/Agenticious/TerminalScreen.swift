import Foundation
import SwiftTerm

extension TerminalView {
    var liveScreen: TerminalScreen {
        TerminalScreen(terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
    }
}

/// Prompts belong to the live screen even when the user has scrolled into history.
struct TerminalScreen {
    let rows: [String]
    let cursorRow: String?
    let textBeforeCursor: String?

    var text: String {
        rows.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    init(_ snapshot: TerminalContentSnapshot?) {
        rows = snapshot?.rows.map(\.text) ?? []
        guard let snapshot, let row = snapshot.rows.first(where: { $0.absoluteRow == snapshot.cursorRow }) else {
            cursorRow = nil
            textBeforeCursor = nil
            return
        }
        let text = Self.clean(row.text).trimmingCharacters(in: .whitespaces)
        cursorRow = text.isEmpty ? nil : text
        let end = row.text.count
        textBeforeCursor = snapshot.cursorColumn == end || snapshot.cursorColumn == end + 1 ? cursorRow : nil
    }

    func lastLines(limit: Int = 8) -> [String] {
        let rows = rows.map { Self.clean($0) }
        guard let last = rows.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return [] }
        return Array(rows[...last].suffix(limit).drop { $0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    /// Safe to show as text, and otherwise as printed: control characters become spaces; invisible and
    /// direction-changing marks are dropped; the length is bounded.
    static func clean(_ text: String, limit: Int = 300) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .format, .privateUse, .unassigned, .surrogate: continue
            case .control, .lineSeparator, .paragraphSeparator: result.append(" ")
            default: result.append(scalar)
            }
        }
        var line = String(result)
        while line.last?.isWhitespace == true { line.removeLast() }
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    /// One line for a status or a sidebar card: runs of spaces collapsed.
    static func oneLine(_ text: String, limit: Int = 120) -> String {
        clean(text, limit: limit).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
