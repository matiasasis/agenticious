import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class AppThemeTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var saved: String?

    override func setUp() async throws { saved = UserDefaults.standard.string(forKey: ThemeStore.key) }

    override func tearDown() async throws {
        ThemeStore.shared.theme = .agenticious
        UserDefaults.standard.set(saved, forKey: ThemeStore.key)
    }

    func testTheChoiceIsSavedAndAnUnknownOneIsTheDefault() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(ThemeStore(defaults: defaults).theme, .agenticious)
        ThemeStore(defaults: defaults).theme = .blackfox
        XCTAssertEqual(ThemeStore(defaults: defaults).theme, .blackfox)
        defaults.set("gone", forKey: ThemeStore.key)
        XCTAssertEqual(ThemeStore(defaults: defaults).theme, .agenticious)
    }

    /// Everything on screen follows a new theme: a page that was open looks the same as one opened afterwards.
    func testSwitchingRedrawsWhatIsAlreadyOpen() throws {
        let session = AgentSession(task: "Chat", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.status = .needsYou("Which one?")
        session.replyDraft.text = "Use `main`"
        let open = host(SamplePage(session: session), size: CGSize(width: 520, height: 760))
        let before = try png(open)
        ThemeStore.shared.theme = .blackfox
        settle(open)
        let switched = try png(open)
        XCTAssertNotEqual(switched, before)
        let fresh = host(SamplePage(session: session), size: CGSize(width: 520, height: 760))
        XCTAssertEqual(switched, try png(fresh))
        ThemeStore.shared.theme = .agenticious
        settle(open)
        XCTAssertEqual(try png(open), before)
    }

    func testTheTerminalTakesTheThemeAndGivesItBack() {
        let terminal = AgentTerminalView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        let original = (terminal.nativeBackgroundColor, terminal.nativeForegroundColor)
        terminal.apply(ThemePalette.blackfox.terminal)
        XCTAssertEqual(terminal.nativeBackgroundColor, ThemePalette.blackfox.terminal.background)
        terminal.apply(ThemePalette.agenticious.terminal)
        XCTAssertEqual(terminal.nativeBackgroundColor, original.0)
        XCTAssertEqual(terminal.nativeForegroundColor, original.1)
        for theme in AppTheme.allCases { XCTAssertEqual(theme.palette.terminal.ansi.count, 16) }
    }

    func testPickingAThemeInSettings() throws {
        let view = host(ThemePicker().padding(20), size: CGSize(width: 520, height: 260))
        func choice(_ title: String) -> AnyObject? { elements(view).first { ($0.accessibilityLabel?() as String?) == title } }
        XCTAssertEqual(try XCTUnwrap(choice("BlackFox")).accessibilityPerformPress?(), true)
        XCTAssertEqual(ThemeStore.shared.theme, .blackfox)
        try save(view, "picker")
    }

    /// The agent page as the app shows it, read from a log.
    func testConversationPageSnapshot() async throws {
        guard let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] else { return }
        let folder = URL(fileURLWithPath: path).appendingPathComponent("claude")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("projects/x"), withIntermediateDirectories: true)
        setenv("CLAUDE_CONFIG_DIR", folder.path, 1)
        defer { unsetenv("CLAUDE_CONFIG_DIR") }
        func line(_ object: [String: Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self) }
        func assistant(_ id: String, _ block: [String: Any]) throws -> String {
            try line(["cwd": "/Users/sam/storefront", "uuid": id, "message": ["id": id, "role": "assistant", "content": [block]]])
        }
        func result(_ id: String, _ text: String) throws -> String {
            try line(["uuid": "r" + id, "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": id, "content": text]]]])
        }
        let long = "export PATH=\"$HOME/.local/bin:/opt/homebrew/bin:$PATH\"; for n in 118 121; do echo $n; gh pr checks $n --json name,state,link --jq '[(group_by(.state)|map([.[0].state,length])),[.[]|select(.name==\"Run migrations\" or .name==\"Lint\")|[.name,.state]]]'; done; gh pr view 118 --json title,mergeable,reviewDecision,statusCheckRollup --jq '.title,.mergeable'; gh pr view 121 --json title,mergeable,reviewDecision --jq '.title,.mergeable'; date -u"
        let log = try [
            assistant("m1", ["type": "text", "text": "I’ll check both pull requests, then see whether anything still blocks a review."]),
            assistant("m2", ["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": long]]),
            result("t1", (1...24).map { "check \($0) SUCCESS" }.joined(separator: "\n")),
            assistant("m3", ["type": "tool_use", "id": "t2", "name": "Read", "input": ["file_path": "/Users/sam/storefront/Sources/Search.swift"]]),
            result("t2", "import Foundation"),
            assistant("m4", ["type": "tool_use", "id": "t3", "name": "Edit", "input": ["file_path": "/Users/sam/storefront/Sources/Search.swift", "old_string": "let limit = 20", "new_string": "let limit = 50\nlet sort = \"relevance\""]]),
            result("t3", "updated"),
            assistant("m5", ["type": "text", "text": "Both checks pass and [#118](https://example.com/118) is **ready for review**."]),
            line(["uuid": "u1", "message": ["role": "user", "content": "cool, ask for review and when reviewed merge it"]]),
            assistant("m6", ["type": "text", "text": "Asking now."]),
            assistant("m7", ["type": "tool_use", "id": "t4", "name": "mcp__slack__post_message", "input": ["title": "Review request"]])
        ].joined(separator: "\n")
        try log.write(to: folder.appendingPathComponent("projects/x/chat.jsonl"), atomically: true, encoding: .utf8)
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        let session = AgentSession(task: "Can you check the open pull requests?", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/Users/sam/storefront"),
                                   taskType: TaskType(template: TaskTemplate(name: "Chat", sessionMode: .ongoing), input: "Can you check the open pull requests?"))
        session.conversationID = "chat"
        session.isRunning = true
        session.status = .working
        ThemeStore.shared.theme = .blackfox
        let view = host(SessionDetailView(session: session).environmentObject(store).environmentObject(store.updates), size: CGSize(width: 900, height: 1250))
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(50)); settle(view) }
        try save(view, "page")
    }

    // MARK: Helpers

    private func host(_ view: some View, size: CGSize) -> NSView {
        let host = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height, alignment: .top).background(ThemedBackground())
            .themed().environment(\.colorScheme, .dark).environment(\.accessibilityEnabled, true)))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        windows.append(window)
        settle(host)
        return host
    }

    private struct SamplePage: View {
        let session: AgentSession

        var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ActivityCard(entry: ActivityEntry(id: "1", kind: .message, title: "Codex", body: "See [the reply](https://example.com) and `code`.\n\n# Title\n\n> Quote"), agent: .codex)
            ActivityCard(entry: ActivityEntry(id: "2", kind: .tool, title: "Bash", body: "ls", output: "a", directory: "/tmp", state: .failed), agent: .codex)
            ActivityCard(entry: ActivityEntry(id: "3", kind: .tool, title: "Edit", body: "- a\n+ b", isDiff: true), agent: .codex)
            ActivityCard(entry: ActivityEntry(id: "4", kind: .userMessage, title: "You", body: "Thanks"), agent: .codex)
            ActivityCard(entry: ActivityEntry(id: "5", kind: .compaction, title: "Context compacted", body: "Summary"), agent: .codex)
            Button("Go") {}.buttonStyle(AgenticiousButtonStyle())
            Button("Stop") {}.buttonStyle(PillButtonStyle(tint: AgenticiousStyle.coral))
            ReplyComposer(session: session)
        }
        }
    }

    private struct ThemedBackground: View { var body: some View { AgenticiousStyle.ink } }

    private func settle(_ view: NSView) {
        for _ in 0..<3 {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
    }

    private func png(_ view: NSView) throws -> Data {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func save(_ view: NSView, _ name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] else { return }
        try png(view).write(to: URL(fileURLWithPath: path + "/\(name).png"))
    }

    private func elements(_ root: AnyObject) -> [AnyObject] {
        [root] + (root.accessibilityChildren?() as? [AnyObject] ?? []).flatMap { elements($0) }
    }
}
