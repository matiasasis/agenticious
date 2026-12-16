import Foundation
import Observation

/// What is typed and attached in a message box before it is sent: a reply, or Summon's Task input.
@Observable
final class MessageDraft {
    var text = ""
    var images: [PastedImage] = []
    private(set) var files: [URL] = []

    var isEmpty: Bool { images.isEmpty && files.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The agent is told where the files are; they stay in place and are not copied.
    var fileList: String? {
        guard !files.isEmpty else { return nil }
        return "Attached files (open these local paths):\n" + files.map { "- " + $0.path.debugDescription }.joined(separator: "\n")
    }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL && !files.contains(url) { files.append(url) }
    }

    func remove(_ file: URL) {
        files.removeAll { $0 == file }
    }

    private var message: String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return [body, fileList ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func submit(using send: (String) throws -> Bool) rethrows {
        guard !isEmpty, try send(message) else { return }
        text = ""
        files = []
        images = []
    }
}
