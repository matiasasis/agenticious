import AppKit
import UniformTypeIdentifiers

/// Attachments stay in memory until sent. Archiving removes the session’s saved images.
struct PastedImage: Identifiable {
    let id = UUID()
    let data: Data
    let fileExtension: String
    let preview: NSImage

    /// Formats the agents read as-is; anything else (HEIC, TIFF, …) is converted to PNG.
    private static let readableExtensions: Set = ["png", "jpg", "jpeg", "gif", "webp"]

    init?(file: URL) {
        guard let data = try? Data(contentsOf: file), let preview = NSImage(data: data) else { return nil }
        let fileExtension = file.pathExtension.lowercased()
        if Self.readableExtensions.contains(fileExtension) {
            self.init(data: data, fileExtension: fileExtension, preview: preview)
        } else {
            guard let png = Self.png(from: preview) else { return nil }
            self.init(data: png, fileExtension: "png", preview: preview)
        }
    }

    private init(data: Data, fileExtension: String, preview: NSImage) {
        self.data = data
        self.fileExtension = fileExtension
        self.preview = preview
    }

    /// Image files (a Finder copy) or, when there's no text to paste instead, raw image data (a screenshot).
    static func read(from pasteboard: NSPasteboard) -> [PastedImage] {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]) as? [URL] ?? []
        if !files.isEmpty { return files.compactMap(PastedImage.init(file:)) }

        guard pasteboard.string(forType: .string) == nil,
              let image = NSImage(pasteboard: pasteboard),
              let png = pasteboard.data(forType: .png) ?? png(from: image) else { return [] }
        return [PastedImage(data: png, fileExtension: "png", preview: image)]
    }

    static func save(_ images: [PastedImage], into directory: URL) throws -> [URL] {
        guard !images.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try images.enumerated().map { index, image in
            let url = directory.appendingPathComponent("image-\(index + 1).\(image.fileExtension)")
            try image.data.write(to: url)
            return url
        }
    }

    static func replyMessage(_ text: String, images: [PastedImage], sessionDirectory: URL) throws -> String {
        let folder = sessionDirectory.appendingPathComponent("images/replies").appendingPathComponent(UUID().uuidString)
        do {
            let files = try save(images, into: folder)
            let paths = files.map { $0.path }.joined(separator: "\n")
            return [text, "Please inspect the attached images for this reply:\n" + paths]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// The images an agent was started with, for starting it again the same way.
    static func saved(for id: UUID) -> [URL] {
        guard let folder = try? AgentLauncher.sessionDirectory(for: id).appendingPathComponent("images"),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { !$0.hasDirectoryPath }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Codex also gets the files attached with `--image`; Claude reads them from these paths.
    static func instructions(for files: [URL]) -> String {
        guard !files.isEmpty else { return "" }
        let paths = files.map { "- " + $0.path }.joined(separator: "\n")
        return """


        Attached images:
        The human attached these images to the task. Look at each one before beginning.
        \(paths)
        """
    }

    private static func png(from image: NSImage) -> Data? {
        image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
    }
}
