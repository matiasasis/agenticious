import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class SessionDetailLayoutTests: XCTestCase {
    private func all(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + all($0) } }

    func testRenameSheetEditsOnlyTheTitleOfAnArchivedRun() throws {
        let preset = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "chat" })
        let session = AgentSession(task: "Chat: Compare releases", agent: .claude, project: .none,
                                   directory: FileManager.default.temporaryDirectory, taskType: TaskType(template: preset))
        session.isMarkedFinished = true
        session.suggestTitle("Compare the latest releases")
        let host = NSHostingView(rootView: RenameSessionSheet(session: session).environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(all(host).compactMap { $0 as? NSTextField }.first(where: \.isEditable))
        XCTAssertEqual(field.stringValue, "Compare the latest releases")
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("Migration notes", replacementRange: editor.selectedRange())
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        let controls = host.accessibilityChildren() as? [AnyObject] ?? []
        let save = try XCTUnwrap(controls.first { $0.accessibilityLabel?() == "Save" })
        XCTAssertEqual(save.accessibilityPerformPress?(), true)
        XCTAssertEqual(session.displayTitle, "CHAT - Migration notes")
        XCTAssertTrue(session.isMarkedFinished)
    }

    func testSessionDescriptionExpandsOnlyWhenItExceedsTwoLines() throws {
        let twoLines = "Review the release notes.\nCheck the download links."
        let long = twoLines + "\nVerify the screenshots.\nCheck the installation steps.\nReport any issues."
        for scale: CGFloat in [1, 1.5] {
            func heading(_ task: String, width: CGFloat = 560) -> some View {
                TaskHeading(type: TaskType(template: .custom), title: "Review release", details: task, size: .large)
                    .textSelection(.enabled)
                    .frame(width: width)
                    .environment(\.textScale, scale)
                    .environment(\.accessibilityEnabled, true)
            }
            let host = NSHostingView(rootView: heading("Review the release notes."))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host

            func button(_ label: String) -> AnyObject? {
                host.layoutSubtreeIfNeeded()
                let controls = host.accessibilityChildren() as? [AnyObject] ?? []
                return controls.first { $0.accessibilityLabel?() == label }
            }

            XCTAssertNil(button("Show more"))
            let singleLineHeight = host.fittingSize.height
            host.rootView = heading(twoLines)
            XCTAssertNil(button("Show more"))
            let collapsedHeight = host.fittingSize.height
            XCTAssertGreaterThan(collapsedHeight, singleLineHeight)

            host.rootView = heading(long)
            let more = try XCTUnwrap(button("Show more"))
            XCTAssertEqual(host.fittingSize.height, collapsedHeight)
            XCTAssertEqual(more.accessibilityPerformPress?(), true)
            let less = try XCTUnwrap(button("Show less"))
            XCTAssertGreaterThan(host.fittingSize.height, collapsedHeight)
            XCTAssertEqual(less.accessibilityPerformPress?(), true)
            XCTAssertNotNil(button("Show more"))
            XCTAssertEqual(host.fittingSize.height, collapsedHeight)

            let wrapped = "Review the release notes and verify that all the download links and screenshots are up to date before publishing."
            host.rootView = heading(wrapped, width: 290)
            XCTAssertNotNil(button("Show more"))
            host.rootView = heading(wrapped, width: 900)
            XCTAssertNil(button("Show more"))
        }
    }

    /// The agent page is never wider than its column: if it were, everything under its header would shift past the
    /// column's left edge, the start of a command on a permission card included, with Allow still enabled.
    func testThePageStaysWithinANarrowColumnAtLargeTextWithACardUp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        let rule: [String: Any] = ["type": "addRules", "rules": [["toolName": "Bash", "ruleContent": "make:*"]],
                                   "behavior": "allow", "destination": "session"]
        for (scale, widths) in [(1.0, [540.0, 620]), (1.25, [400.0, 480, 525]), (1.5, [330.0, 360, 480, 560])] as [(CGFloat, [CGFloat])] {
            for width in widths {
                let session = AgentSession(task: "Tidy the build", agent: .claude, project: Project(path: "/code/a-project-with-a-long-name/app"),
                                           directory: URL(fileURLWithPath: "/code/app"))
                session.isRunning = true
                session.status = .working
                PermissionInterpreter.hold(["tool_name": "Bash", "tool_input": ["command": "touch build/ready", "description": "Mark the build ready"],
                                            "cwd": "/code/app", "permission_suggestions": [rule]], in: session, respond: { _ in })
                let host = NSHostingView(rootView: SessionDetailView(session: session)
                    .frame(width: width, height: 1400).environmentObject(store).environment(\.textScale, scale))
                host.frame = CGRect(x: 0, y: 0, width: width, height: 1400)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                host.layoutSubtreeIfNeeded()
                let scrollers = all(host).compactMap { $0 as? NSScrollView }.map { host.convert($0.bounds, from: $0) }
                XCTAssertFalse(scrollers.isEmpty, "the card is drawn at \(scale)x, \(width) pt")
                for frame in scrollers {
                    XCTAssertGreaterThanOrEqual(frame.minX, -0.5, "\(scale)x, \(width) pt: \(frame)")
                    XCTAssertLessThanOrEqual(frame.maxX, width + 0.5, "\(scale)x, \(width) pt: \(frame)")
                }
            }
        }
    }
}
