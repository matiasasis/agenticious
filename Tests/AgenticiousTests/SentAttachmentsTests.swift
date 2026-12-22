import SwiftUI
import XCTest
@testable import Agenticious

final class SentAttachmentsTests: XCTestCase {
    private let folder = "/Users/me/Library/Application Support/Agenticious/sessions/A/images/replies/B"
    private let note = "Please inspect the attached images for this reply:"

    private func line(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func claude(_ text: String, numbers: [Int], sources: [String]) -> [ActivityEntry] {
        let images: [[String: Any]] = numbers.map { _ in ["type": "image", "source": ["type": "base64", "data": ""]] }
        return ActivityTranscript.parse(lines: [
            line(["type": "user", "uuid": "a", "origin": ["kind": "human"], "imagePasteIds": numbers,
                  "message": ["role": "user", "content": [["type": "text", "text": text]] + images]]),
            line(["type": "user", "uuid": "b", "parentUuid": "a", "isMeta": true,
                  "message": ["role": "user", "content": sources.map { ["type": "text", "text": "[Image: source: \($0)]"] }]])
        ], agent: .claude, chatPrompt: "")
    }

    private func codex(_ text: String) throws -> ActivityEntry {
        try XCTUnwrap(ActivityTranscript.parse(lines: [
            line(["type": "response_item", "payload": ["type": "message", "role": "user", "id": "a",
                                                       "content": [["type": "input_text", "text": text]]]])
        ], agent: .codex, chatPrompt: "").first)
    }

    func testClaudeShowsYourWordsAndTheImagesBesideThem() {
        let entries = claude("[Image #1] [Image #2] also, queue messages\n\(note)", numbers: [1, 2],
                             sources: ["\(folder)/image-1.png", "\(folder)/image-2.png"])
        XCTAssertEqual(entries.map(\.body), ["also, queue messages"])
        XCTAssertEqual(entries.first?.attachments.images.map { $0?.path }, ["\(folder)/image-1.png", "\(folder)/image-2.png"])
    }

    func testAnImageAloneHasNoText() {
        for text in ["[Image #4]\n\(note)", "[Image #4] \(note)", "\(note)\n[Image #4]"] {
            let entries = claude(text, numbers: [4], sources: [])
            XCTAssertEqual(entries.map(\.body), [""], text)
            XCTAssertEqual(entries.first?.attachments.images, [nil], "Without its location, the image still shows as attached")
        }
    }

    func testAQueuedMessageIsCleanedUpHoweverItsImageIsLogged() {
        let text = "[Image #2] this one\n\(note)"
        let prompts: [Any] = [text, [["type": "text", "text": text]], [["type": "text", "text": text], ["type": "image", "source": [:]]]]
        for prompt in prompts {
            for numbers in [[2], []] {
                let entries = ActivityTranscript.parse(lines: [
                    line(["type": "attachment", "uuid": "a", "attachment": ["type": "queued_command", "commandMode": "prompt",
                                                                            "origin": ["kind": "human"], "prompt": prompt, "imagePasteIds": numbers]])
                ], agent: .claude, chatPrompt: "")
                XCTAssertEqual(entries.map(\.body), ["this one"])
                XCTAssertEqual(entries.first?.attachments.images, [nil])
            }
        }
    }

    func testALabelYouTypedStays() {
        XCTAssertEqual(claude("[Image #4] [Image #3] was clearer\n\(note)", numbers: [4], sources: []).map(\.body), ["[Image #3] was clearer"])
        XCTAssertEqual(claude("[Image #1] pasted in the terminal", numbers: [1], sources: []).map(\.body), ["[Image #1] pasted in the terminal"])
    }

    func testTextThatOnlyLooksLikeANoteStays() {
        for text in ["Why does it say \"\(note)\"", note, "\(note)\nthe one from yesterday", "\(note)\n/etc/hosts",
                     "Attached files (open these local paths):", "Attached files (open these local paths):\n- none"] {
            let sent = SentAttachments.split(text)
            XCTAssertEqual(sent.text, text)
            XCTAssertTrue(sent.attachments.isEmpty)
        }
    }

    /// Reads back exactly what the reply box sends, so the two can't drift apart.
    func testCodexShowsWhatTheReplyBoxSent() throws {
        let session = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: session) }
        let picture = session.appendingPathComponent("picture.png")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        try png().write(to: picture)
        let image = try XCTUnwrap(PastedImage(file: picture))
        let files = ["/tmp/a \"quoted\" \\ name.txt", "/tmp/café 👩‍💻.md"].map { URL(fileURLWithPath: $0) }

        for words in ["make it shorter\n\nplease", ""] {
            for attached in [files, []] {
                let draft = MessageDraft()
                draft.text = words
                draft.images = [image, image]
                draft.attach(attached)
                var message = ""
                try draft.submit { message = try PastedImage.replyMessage($0, images: draft.images, sessionDirectory: session); return true }
                let entry = try codex(message)
                XCTAssertEqual(entry.body, words)
                XCTAssertEqual(entry.attachments.files.map(\.path), attached.map(\.path))
                XCTAssertEqual(entry.attachments.images.compactMap { $0?.lastPathComponent }, ["image-1.png", "image-2.png"])
            }
        }
        let draft = MessageDraft()
        draft.attach(files)
        var message = ""
        draft.submit { message = $0; return true }
        XCTAssertEqual(try codex("read these\n\n" + message).body, "read these")
        XCTAssertEqual(try codex(message).attachments.files.map(\.path), files.map(\.path))
    }

    private func png() throws -> Data {
        let image = NSImage(size: NSSize(width: 160, height: 100), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill(); return true
        }
        return try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
    }

    /// Writes a picture of the message to look at when AGENTICIOUS_SNAPSHOTS names a folder.
    @MainActor
    func testAttachmentsTakeRoomUnderTheMessage() async throws {
        _ = NSApplication.shared
        let picture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try png().write(to: picture)
        defer { try? FileManager.default.removeItem(at: picture) }
        var entry = ActivityEntry(id: "a", kind: .userMessage, title: "You", body: "also, let’s queue messages while the agent is thinking")
        func height(_ entry: ActivityEntry, name: String) async throws -> CGFloat {
            let host = NSHostingView(rootView: ActivityCard(entry: entry, agent: .claude).padding(24).frame(width: 620)
                .background(AgenticiousStyle.ink).environment(\.colorScheme, .dark))
            let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 620, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.orderBack(nil)
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(400))
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            if let folder = ProcessInfo.processInfo.environment["AGENTICIOUS_SNAPSHOTS"] {
                host.setFrameSize(size)
                host.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
            }
            return size.height
        }
        let plain = try await height(entry, name: "text")
        entry.attachments = SentAttachments(images: [picture, nil], files: [URL(fileURLWithPath: "/tmp/notes.md")])
        let attached = try await height(entry, name: "attachments")
        XCTAssertGreaterThan(attached, plain + 72)
        entry.body = ""
        let alone = try await height(entry, name: "attachments-only")
        XCTAssertLessThan(alone, attached)
    }
}
