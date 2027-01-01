import SwiftUI
import XCTest
@testable import Agenticious

final class ReplyImageTests: XCTestCase {
    func testBothSessionModesAskForVisibleImageReferences() {
        for prompt in [ChunkingPrompt.text, ChunkingPrompt.ongoingText] {
            XCTAssertTrue(prompt.contains("![Description](</absolute/path/to/image.png>)"))
        }
    }

    func testBothProvidersGroupLocalImagesAndKeepCopyReplyIntact() {
        let directory = URL(fileURLWithPath: "/project", isDirectory: true)
        let text = "Options\n![First](<one image.png>)\n![](/tmp/two.jpg)\n\n![Last](file:///tmp/3.webp)\nPick one."
        for agent in AgentKind.allCases {
            let reply = MarkdownBlocks.reply(text, agent: agent, directory: directory)
            XCTAssertEqual(reply.copyText, text)
            guard reply.blocks.count == 3 else { return XCTFail("Unexpected blocks: \(reply.blocks)") }
            guard case let .gallery(items) = reply.blocks[1] else { return XCTFail("Missing gallery") }
            XCTAssertEqual(items.map(\.url.path), ["/project/one image.png", "/tmp/two.jpg", "/tmp/3.webp"])
            XCTAssertEqual(items.map(\.caption), ["First", "two.jpg", "Last"])
            XCTAssertEqual(reply.blocks.first, .paragraph("Options"))
            XCTAssertEqual(reply.blocks.last, .paragraph("Pick one."))
        }
    }

    func testExamplesLinksAndRemoteImagesDoNotReadFiles() {
        for example in ["![A](https://example.com/a.jpg)", "![A](file://host/a.jpg)", "![A](//host/a.jpg)",
                        "[A](/tmp/a.jpg)", "![A](/tmp/a.app)", "`![A](/tmp/a.png)`", "![A](data:image/png;base64,abc)"] {
            XCTAssertEqual(MarkdownBlocks.reply(example, agent: .claude).blocks, [.paragraph(example)])
        }
        let text = "![A](/tmp/a.png)"
        XCTAssertEqual(MarkdownBlocks.parse(text), [.paragraph(text)])
        XCTAssertEqual(MarkdownBlocks.reply("~~~\n\(text)\n~~~", agent: .codex).blocks, [.code(text)])
    }

    @MainActor
    func testThumbnailIsBoundedAndOriginalKeepsAllPixels() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        let pixels = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100,
                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let data = try XCTUnwrap(pixels.representation(using: .png, properties: [:]))
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let image = try XCTUnwrap(ReplyImage(destination: file, caption: "", directory: nil))
        let preview = await image.thumbnail(maxPixels: 50)
        XCTAssertEqual(preview?.width, 50)
        XCTAssertEqual(preview?.height, 25)
        let saved = file.appendingPathExtension("copy.png")
        defer { try? FileManager.default.removeItem(at: saved) }
        try await image.save(to: saved)
        XCTAssertEqual(try Data(contentsOf: saved), data)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try await image.copy(to: pasteboard)
        let copied = try XCTUnwrap(NSImage(pasteboard: pasteboard))
        XCTAssertEqual(copied.representations.first?.pixelsWide, 200)
        try Data("Invalid image".utf8).write(to: file)
        let invalid = await image.thumbnail(maxPixels: 50)
        XCTAssertNil(invalid)
        do {
            _ = try await image.original()
            XCTFail("An invalid file cannot be copied as an image")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadCorruptFile)
        }
        try FileManager.default.removeItem(at: file)
        let missing = await image.thumbnail(maxPixels: 50)
        XCTAssertNil(missing)
    }
}
