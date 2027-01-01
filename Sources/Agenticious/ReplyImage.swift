import AppKit
import ImageIO
import UniformTypeIdentifiers

struct ReplyImage: Equatable {
    let url: URL
    let caption: String
    let type: UTType

    init?(destination: URL, caption: String, directory: URL?) {
        guard destination.host == nil || destination.isFileURL && destination.host == "",
              destination.scheme == nil || destination.isFileURL,
              !destination.path.hasPrefix("//"), !destination.path.isEmpty else { return nil }
        if destination.path.hasPrefix("/") {
            url = URL(fileURLWithPath: destination.path)
        } else if let directory {
            url = directory.appendingPathComponent(destination.path).standardizedFileURL
        } else {
            return nil
        }
        guard let type = UTType(filenameExtension: url.pathExtension),
              [UTType.png, .jpeg, .gif, .webP, .heic, .tiff].contains(type) else { return nil }
        self.type = type
        self.caption = caption.isEmpty || caption == "\u{FFFC}" ? url.lastPathComponent : caption
    }

    func thumbnail(maxPixels: Int) async -> CGImage? {
        guard let source = source() else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }

    @MainActor
    func copy(to pasteboard: NSPasteboard) async throws {
        let data = try await original()
        guard let picture = NSImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([picture]) else { throw CocoaError(.fileWriteUnknown) }
    }

    func original() async throws -> Data {
        let data = try Data(contentsOf: localFile())
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), matchesFormat(source) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    func save(to destination: URL) async throws {
        try await original().write(to: destination, options: .atomic)
    }

    private func localFile() throws -> URL {
        let file = url.resolvingSymlinksInPath()
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .volumeIsLocalKey, .fileSizeKey])
        guard info.isRegularFile == true, info.volumeIsLocal == true,
              let bytes = info.fileSize, bytes <= 64 * 1024 * 1024 else { throw CocoaError(.fileReadUnsupportedScheme) }
        return file
    }

    private func source() -> CGImageSource? {
        guard let file = try? localFile(), let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              matchesFormat(source) else { return nil }
        return source
    }

    private func matchesFormat(_ source: CGImageSource) -> Bool {
        CGImageSourceGetType(source) as String? == type.identifier
    }
}
