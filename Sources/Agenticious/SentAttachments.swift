import Foundation

/// What you attached to a message, taken out of the text the agent received. `PastedImage.replyMessage` and
/// `MessageDraft` tell the agent where the attachments are; the conversation shows your words and the attachments instead.
struct SentAttachments: Equatable {
    /// One for each image, nil when the log doesn't say where it is.
    var images: [URL?] = []
    var files: [URL] = []

    var isEmpty: Bool { images.isEmpty && files.isEmpty }

    private static let imageNote = "Please inspect the attached images for this reply:"
    private static let fileNote = "Attached files (open these local paths):"

    /// - Parameters:
    ///   - imageCount: The images the log holds beside the text. Claude moves them there and leaves `[Image #1]` in the text.
    ///   - imageNumbers: The numbers Claude gave them, so a label you typed yourself stays.
    static func split(_ message: String, imageCount: Int = 0, imageNumbers: [Int] = []) -> (text: String, attachments: SentAttachments) {
        var text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var attachments = SentAttachments()
        if let (before, after) = split(text, at: imageNote) {
            // A message sent while Claude works may be logged without its images: the labels still say how many there were.
            let labels = before.prefixMatch(of: #/\s*(\[Image #\d+\]\s*)*/#).map { String($0.0).components(separatedBy: "[Image #").count - 1 } ?? 0
            let imageCount = imageCount > 0 ? imageCount : imageNumbers.isEmpty ? labels : imageNumbers.count
            let paths = after.filter { $0.wholeMatch(of: #/\[Image #\d+\]/#) == nil }
            if paths.allSatisfy({ $0.hasPrefix("/") && $0.contains("/images/replies/") }), !paths.isEmpty || imageCount > 0 {
                attachments.images = paths.map { URL(fileURLWithPath: $0) } + Array(repeating: nil, count: imageCount)
                text = withoutLabels(before, count: imageCount, numbers: imageNumbers)
            }
        }
        if let (before, after) = split(text, at: fileNote), !after.isEmpty {
            let files = after.compactMap(quotedPath)
            if files.count == after.count {
                attachments.files = files.map { URL(fileURLWithPath: $0) }
                text = before
            }
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), attachments)
    }

    /// Claude logs where the images came from on the line after the message.
    mutating func locateImages(_ sources: [String]) {
        guard sources.count == images.filter({ $0 == nil }).count else { return }
        var remaining = sources[...]
        images = images.map { $0 ?? remaining.popFirst().map { URL(fileURLWithPath: $0) } }
    }

    static func imageSource(_ text: String) -> String? {
        text.wholeMatch(of: #/\[Image: source: (\/.+)\]/#).map { String($0.1) }
    }

    /// The text before the last note, and the lines after it. The note starts a line, or follows Claude's image labels.
    private static func split(_ text: String, at note: String) -> (before: String, after: [String])? {
        guard let range = text.range(of: note, options: .backwards) else { return nil }
        let before = String(text[..<range.lowerBound])
        let line = before.components(separatedBy: "\n").last ?? ""
        guard line.wholeMatch(of: #/\s*(\[Image #\d+\]\s*)*/#) != nil else { return nil }
        let after = text[range.upperBound...].components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (before, after)
    }

    private static func withoutLabels(_ text: String, count: Int, numbers: [Int]) -> String {
        var text = text[...]
        var removed = 0
        while removed < count, let label = text.prefixMatch(of: #/\s*\[Image #(\d+)\]\s*/#),
              numbers.isEmpty || Int(label.1).map(numbers.contains) == true {
            text = text[label.range.upperBound...]
            removed += 1
        }
        return String(text)
    }

    /// Reads back a line of `MessageDraft.fileList`, which quotes each path with `debugDescription`.
    private static func quotedPath(_ line: String) -> String? {
        guard let match = line.wholeMatch(of: #/- "(\/.*)"/#) else { return nil }
        return String(match.1).replacing(#/\\(?:u\{([0-9A-Fa-f]+)\}|(.))/#) { escape in
            if let code = escape.1 { return UInt32(code, radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? "" }
            switch escape.2 {
            case "n": return "\n"
            case "r": return "\r"
            case "t": return "\t"
            case "0": return "\0"
            default: return String(escape.2 ?? "")
            }
        }
    }
}
