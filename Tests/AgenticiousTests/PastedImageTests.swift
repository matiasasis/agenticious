import SwiftUI
import XCTest
@testable import Agenticious

final class PastedImageTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    }

    override func tearDownWithError() throws {
        pasteboard.releaseGlobally()
        try FileManager.default.removeItem(at: directory)
    }

    func testReadsScreenshotDataAsPNG() throws {
        pasteboard.clearContents()
        pasteboard.setData(try png(), forType: .png)

        let images = PastedImage.read(from: pasteboard)

        XCTAssertEqual(images.map(\.fileExtension), ["png"])
    }

    func testTextOnTheClipboardPastesAsText() throws {
        pasteboard.clearContents()
        pasteboard.setData(try png(), forType: .png)
        pasteboard.setString("a sentence", forType: .string)

        XCTAssertTrue(PastedImage.read(from: pasteboard).isEmpty)
    }

    func testReadsCopiedImageFilesButNotOtherFiles() throws {
        let image = directory.appendingPathComponent("shot.JPG")
        let text = directory.appendingPathComponent("notes.txt")
        try png().write(to: image)
        try Data("notes".utf8).write(to: text)
        pasteboard.clearContents()
        pasteboard.writeObjects([image as NSURL, text as NSURL])

        XCTAssertEqual(PastedImage.read(from: pasteboard).map(\.fileExtension), ["jpg"])
    }

    func testConvertsFormatsAgentsCannotReadToPNG() throws {
        let tiff = directory.appendingPathComponent("scan.tiff")
        try XCTUnwrap(NSImage(data: try png())?.tiffRepresentation).write(to: tiff)

        XCTAssertEqual(PastedImage(file: tiff)?.fileExtension, "png")
    }

    func testSavesNumberedFilesAndPointsThePromptAtThem() throws {
        pasteboard.clearContents()
        pasteboard.setData(try png(), forType: .png)
        let images = PastedImage.read(from: pasteboard) + PastedImage.read(from: pasteboard)

        let files = try PastedImage.save(images, into: directory.appendingPathComponent("images"))

        XCTAssertEqual(files.map(\.lastPathComponent), ["image-1.png", "image-2.png"])
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        XCTAssertTrue(PastedImage.instructions(for: files).contains("- " + files[1].path))
        XCTAssertEqual(PastedImage.instructions(for: []), "")
    }

    @MainActor
    func testCodexGetsEachImageAttached() throws {
        let files = [directory.appendingPathComponent("image-1.png"), directory.appendingPathComponent("image-2.png")]
        let session = AgentSession(task: "Match the mockup", agent: .codex, project: .none, directory: directory)

        let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock").spec(for: session, images: files)

        XCTAssertTrue(spec.arguments[1].contains(#"--image "$AD_IMAGE_0" --image "$AD_IMAGE_1""#))
        XCTAssertTrue(spec.environment.contains("AD_IMAGE_1=" + files[1].path))
    }

    @MainActor
    func testReplyEditorAcceptsAnImageAndKeepsTextPasteWorking() throws {
        _ = NSApplication.shared
        let session = AgentSession(task: "Review the icon", agent: .codex, project: .none, directory: directory)
        session.status = .yourTurn
        session.isRunning = true
        session.terminalView = AgentTerminalView(frame: .zero)
        let store = SessionStore(databaseURL: directory.appendingPathComponent("test.sqlite"), port: 0)
        let host = NSHostingView(rootView: ReplyComposer(session: session).environmentObject(store).frame(width: 620))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 620, height: 180),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        func editor(in view: NSView) -> NSTextView? {
            if let editor = view as? NSTextView { return editor }
            return view.subviews.lazy.compactMap { editor(in: $0) }.first
        }
        let field = try XCTUnwrap(editor(in: host))
        window.makeFirstResponder(field)
        pasteboard.setString("How does this icon look?", forType: .string)
        XCTAssertTrue(field.readSelection(from: pasteboard))
        XCTAssertEqual(field.string, "How does this icon look?")
        pasteboard.clearContents()
        pasteboard.setData(try png(), forType: .png)
        XCTAssertTrue(field.readSelection(from: pasteboard))
        XCTAssertEqual(session.replyDraft.images.count, 1)
        XCTAssertEqual(field.string, "How does this icon look?")

        host.layoutSubtreeIfNeeded()
        func imageStrip(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll != field.enclosingScrollView { return scroll }
            return view.subviews.lazy.compactMap { imageStrip(in: $0) }.first
        }
        let strip = try XCTUnwrap(imageStrip(in: host))
        let editor = try XCTUnwrap(field.enclosingScrollView)
        let frame = editor.convert(strip.bounds, from: strip)
        XCTAssertGreaterThan(frame.minX, editor.bounds.minX)
        XCTAssertLessThan(frame.maxX, editor.bounds.maxX)
    }

    @MainActor
    func testImageOnlyAndLaterRepliesReachTheTerminalWithoutOverwritingEarlierImages() throws {
        _ = NSApplication.shared
        let session = AgentSession(task: "Read the screenshots", agent: .codex, project: .none, directory: directory)
        let sessionFolder = try AgentLauncher.sessionDirectory(for: session.id)
        defer { try? FileManager.default.removeItem(at: sessionFolder) }
        let store = SessionStore(databaseURL: directory.appendingPathComponent("test.sqlite"), port: 0)
        let terminal = AgentTerminalView(frame: .init(x: 0, y: 0, width: 600, height: 200))
        session.terminalView = terminal
        session.isRunning = true
        session.status = .working
        pasteboard.setData(try png(), forType: .png)
        let images = PastedImage.read(from: pasteboard)
        XCTAssertFalse(try store.reply("", images: images, to: session))
        let output = directory.appendingPathComponent("received")
        terminal.startProcess(executable: "/usr/bin/tee", args: [output.path])
        defer { terminal.terminate() }
        for text in ["", "Compare this one"] {
            session.status = .yourTurn
            XCTAssertTrue(try store.reply(text, images: images, to: session))
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        }
        let received = try String(contentsOf: output, encoding: .utf8)
        let paths = received.components(separatedBy: .newlines).filter { $0.hasSuffix(".png") }
        XCTAssertEqual(Set(paths).count, 2)
        for path in paths { XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), images[0].data) }
        XCTAssertTrue(received.contains("Compare this one"))
        XCTAssertTrue(PastedImage.saved(for: session.id).isEmpty)
    }

    @MainActor
    func testClaudeCanReadReplyImagesAfterAStartOrResumeWithoutLaunchImages() throws {
        let session = AgentSession(task: "Review screenshots", agent: .claude, project: .none, directory: directory)
        let launcher = AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: directory)
        let images = try AgentLauncher.sessionDirectory(for: session.id, supportDirectory: directory).appendingPathComponent("images")
        for resuming in [false, true] {
            let spec = try launcher.spec(for: session, resuming: resuming)
            // `--add-dir` would stop at Claude's "Adding a new directory" trust question.
            XCTAssertFalse(spec.arguments[1].contains("--add-dir"))
            let settings = try XCTUnwrap(spec.environment.first { $0.hasPrefix("AD_SETTINGS=") }?.dropFirst("AD_SETTINGS=".count))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: String(settings)))) as? [String: Any])
            let permissions = try XCTUnwrap(json["permissions"] as? [String: Any])
            XCTAssertEqual(permissions["additionalDirectories"] as? [String], [images.path])
            XCTAssertTrue(FileManager.default.fileExists(atPath: images.path))
        }
    }

    private func png() throws -> Data {
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
