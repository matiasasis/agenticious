import Foundation
import Observation

@Observable
final class ReplyDraft {
    var text = ""
    var images: [PastedImage] = []
    private(set) var files: [URL] = []

    var isEmpty: Bool { images.isEmpty && files.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL && !files.contains(url) { files.append(url) }
    }

    func remove(_ file: URL) {
        files.removeAll { $0 == file }
    }

    private var message: String {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !files.isEmpty else { return body }
        let paths = files.map { "- " + $0.path.debugDescription }.joined(separator: "\n")
        let attachments = "Attached files (open these local paths):\n" + paths
        return body.isEmpty ? attachments : body + "\n\n" + attachments
    }

    func submit(using send: (String) throws -> Bool) rethrows {
        guard !isEmpty, try send(message) else { return }
        text = ""
        files = []
        images = []
    }
}
