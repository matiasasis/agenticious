import SwiftUI
import XCTest
@testable import Agenticious

final class MessageComposerTests: XCTestCase {
    private let file = URL(fileURLWithPath: "/tmp/Login error.png")

    func testFileListQuotesEachPathAndIsAbsentWithoutFiles() {
        let draft = MessageDraft()
        XCTAssertNil(draft.fileList)

        draft.attach([file, URL(fileURLWithPath: "/tmp/notes.txt")])

        XCTAssertEqual(draft.fileList, "Attached files (open these local paths):\n- \"/tmp/Login error.png\"\n- \"/tmp/notes.txt\"")
    }

    func testTaskPromptNamesAttachedFilesAndKeepsThemOutOfTheTitle() throws {
        let preset = TaskTemplate(name: "Review", titlePattern: "Review {{input}}", prompt: "Inspect {{input}}")
        let draft = MessageDraft()
        draft.text = "the login page"
        XCTAssertEqual(try TaskPrompt(template: preset, draft: draft, skillPaths: []).instructions, "Inspect the login page")

        draft.attach([file])
        let prompt = try TaskPrompt(template: preset, draft: draft, skillPaths: [])

        XCTAssertEqual(prompt.title, "Review the login page")
        XCTAssertEqual(prompt.instructions, "Inspect the login page\n\nAttached files (open these local paths):\n- \"/tmp/Login error.png\"")
        draft.text = " "
        XCTAssertThrowsError(try TaskPrompt(template: preset, draft: draft, skillPaths: []), "Files alone don't start an agent")
    }

    @MainActor
    func testSummonStartsOnceWhenReturnIsPressedTwice() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: folder.lastPathComponent) }
        let presets = TaskPresetStore(url: folder.appendingPathComponent("presets.json"), defaults: defaults)
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0, presets: presets)
        let history = PromptHistory(url: folder.appendingPathComponent("history.json"))
        let updates = UpdateCenter(checkShell: { nil }, check: { _, _ in throw CancellationError() }, defaults: defaults)
        let frame = CGRect(x: 0, y: 0, width: 1160, height: 1020)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var closes = 0
        let host = SummonWindowHost(window: window, visibleFrame: frame, showsNewAgent: { false }, close: { closes += 1 })
        var launches: [TaskLaunch] = []
        let sheet = NewTaskSheet(target: SummonTarget(presetID: "custom"), lastProject: .none, host: host) { launches.append($0) }
            .environmentObject(history).environmentObject(updates).agenticiousEnvironment(store)
        let view = NSHostingView(rootView: sheet)
        window.setContentSize(view.fittingSize)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let editor = try XCTUnwrap(findEditor(in: view))

        editor.keyDown(with: try returnKey())
        XCTAssertTrue(launches.isEmpty)
        editor.insertText("Fix the login page.", replacementRange: editor.selectedRange())
        editor.keyDown(with: try returnKey(shift: true))
        XCTAssertTrue(launches.isEmpty)
        editor.insertText("Keep the retry button.", replacementRange: editor.selectedRange())
        editor.keyDown(with: try returnKey())
        editor.keyDown(with: try returnKey())

        XCTAssertEqual(closes, 1)
        XCTAssertEqual(launches.first?.select, false)
        XCTAssertEqual(launches.map(\.prompt.instructions), ["Fix the login page.\nKeep the retry button."])
        XCTAssertEqual(history.recent(for: "custom", in: .none).map(\.text), [editor.string])
    }

    @MainActor
    func testTaskInputSubmitsOnReturnAndGrowsForAttachedFiles() throws {
        _ = NSApplication.shared
        let draft = MessageDraft()
        var submitted = 0
        var editorHeight: CGFloat = 0
        let composer = MessageComposer(draft: draft, voiceOverLabel: "Task input", minHeight: 100, maxHeight: 320,
                                       onEditorHeightChange: { editorHeight = $0 }, onSubmit: { submitted += 1 }) {
            ComposerSendButton(label: "Start agent", isEnabled: true, action: {})
        }
        let view = NSHostingView(rootView: composer.frame(width: 780).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 780, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let editor = try XCTUnwrap(findEditor(in: view))
        XCTAssertEqual(editorHeight, 100)
        let heightWithoutFiles = view.fittingSize.height

        editor.insertText("Fix the login page.", replacementRange: editor.selectedRange())
        editor.keyDown(with: try returnKey(shift: true))
        XCTAssertEqual(submitted, 0)
        XCTAssertEqual(draft.text, "Fix the login page.\n")
        editor.keyDown(with: try returnKey())
        XCTAssertEqual(submitted, 1)
        XCTAssertEqual(draft.text, "Fix the login page.\n", "Starting reads the draft; the box doesn't clear it")

        draft.attach([file])
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertGreaterThan(view.fittingSize.height, heightWithoutFiles)
        XCTAssertEqual(editorHeight, 100, "The file row is outside the text area's height")
    }

    @MainActor
    private func findEditor(in view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView { return editor }
        return view.subviews.lazy.compactMap { self.findEditor(in: $0) }.first
    }

    private func returnKey(shift: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                      timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
                                      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    }
}
