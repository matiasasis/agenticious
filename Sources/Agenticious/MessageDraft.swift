import Foundation
import Observation

/// A reply written while the agent was busy. It goes out when the agent's turn ends.
struct QueuedMessage: Identifiable {
    let id = UUID()
    let text: String
    let files: [URL]
    let images: [PastedImage]

    /// What the agent receives, apart from the images.
    var message: String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [body, MessageDraft.list(files) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// One line for the queue: the words, or what is attached when there are none.
    var summary: String {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard words.isEmpty else { return words }
        let attachments = files.map(\.lastPathComponent)
            + (images.isEmpty ? [] : [images.count == 1 ? "1 image" : "\(images.count) images"])
        return attachments.joined(separator: ", ")
    }
}

/// What is typed and attached in a message box before it is sent: a reply, or Summon's Task input.
@Observable
final class MessageDraft {
    var text = ""
    var focusRequested = false
    var images: [PastedImage] = []
    private(set) var files: [URL] = []

    var isEmpty: Bool { images.isEmpty && files.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The agent is told where the files are; they stay in place and are not copied.
    var fileList: String? { Self.list(files) }

    static func list(_ files: [URL]) -> String? {
        guard !files.isEmpty else { return nil }
        return "Attached files (open these local paths):\n" + files.map { "- " + $0.path.debugDescription }.joined(separator: "\n")
    }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL && !files.contains(url) { files.append(url) }
    }

    func remove(_ file: URL) {
        files.removeAll { $0 == file }
    }

    private var queued: QueuedMessage { QueuedMessage(text: text, files: files, images: images) }

    /// Empties the box into a message for the queue; nil when there is nothing in it.
    func takeForQueue() -> QueuedMessage? {
        guard !isEmpty else { return nil }
        defer { clear() }
        return queued
    }

    /// Puts a queued message back in the box to edit, ahead of anything typed since.
    func restore(_ message: QueuedMessage) {
        text = [message.text, text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        images = message.images + images
        files = message.files + files.filter { !message.files.contains($0) }
    }

    private func clear() {
        text = ""
        files = []
        images = []
    }

    func submit(using send: (String) throws -> Bool) rethrows {
        guard !isEmpty, try send(queued.message) else { return }
        clear()
    }
}
