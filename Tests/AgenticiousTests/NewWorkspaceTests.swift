@testable import Agenticious
import AppKit
import XCTest

final class NewWorkspaceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("new-workspace-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testNamesAreChecked() throws {
        XCTAssertEqual(NewWorkspace.problem(name: "  ", in: root), .noName)
        XCTAssertEqual(NewWorkspace.problem(name: "a/b", in: root), .badName)
        XCTAssertEqual(NewWorkspace.problem(name: ".hidden", in: root), .badName)
        XCTAssertNil(NewWorkspace.problem(name: " Kitchen remodel ", in: root), "The location doesn't have to exist yet")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Taken"), withIntermediateDirectories: true)
        XCTAssertEqual(NewWorkspace.problem(name: "Taken", in: root), .exists)
        XCTAssertThrowsError(try NewWorkspace.create(name: "Taken", about: "", in: root, icon: nil, remembers: true))
    }

    func testRememberingWritesInstructionsBothAgentsRead() throws {
        let folder = try NewWorkspace.create(name: " Kitchen remodel ", about: "Plans and quotes for the kitchen.",
                                             in: root, icon: Data([1, 2, 3]), remembers: true)
        XCTAssertEqual(folder.lastPathComponent, "Kitchen remodel")
        let agents = try String(contentsOf: folder.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        XCTAssertTrue(agents.hasPrefix("# Kitchen remodel\n\nPlans and quotes for the kitchen.\n"))
        XCTAssertTrue(agents.contains("read `NOTES.md`"))
        XCTAssertTrue(agents.contains("`.agenticious/history.md`"))
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("CLAUDE.md"), encoding: .utf8), "@AGENTS.md\n")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("NOTES.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(".agenticious/history.md").path))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(".agenticious/icon.png")), Data([1, 2, 3]))
    }

    func testWithoutRememberingOnlyTheIconIsWritten() throws {
        let folder = try NewWorkspace.create(name: "Plain", about: "ignored", in: root, icon: Data([1]), remembers: false)
        let top = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(top, [".agenticious"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(".agenticious").path), ["icon.png"])
    }

    func testHistoryOnlyGrowsInWorkspacesSetUpToRemember() throws {
        let remembering = try NewWorkspace.create(name: "Remembers", about: "", in: root, icon: nil, remembers: true)
        let plain = try NewWorkspace.create(name: "Plain", about: "", in: root, icon: Data([1]), remembers: false)
        let entry = NewWorkspace.historyEntry("Compare quotes\nfrom three builders", by: .codex, summary: " Picked B. ",
                                              at: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(entry.contains("· Compare quotes\n\nCodex: Picked B.\n"))
        XCTAssertEqual(NewWorkspace.historyEntry("", by: .claude, summary: nil, at: .now).components(separatedBy: "\n\n").last,
                       "Claude Code: Finished.\n")

        let history = remembering.appendingPathComponent(".agenticious/history.md")
        NewWorkspace.append(entry, to: history)
        NewWorkspace.append(entry, to: plain.appendingPathComponent(".agenticious/history.md"))
        XCTAssertTrue(try String(contentsOf: history, encoding: .utf8).hasSuffix(entry))
        XCTAssertFalse(FileManager.default.fileExists(atPath: plain.appendingPathComponent(".agenticious/history.md").path))
    }

    @MainActor func testTheChosenIconIsTheOneTheSidebarFinds() throws {
        let png = try XCTUnwrap(NewWorkspace.iconData(symbol: "lightbulb", color: AgenticiousStyle.lime))
        let image = try XCTUnwrap(NSImage(data: png))
        XCTAssertEqual(image.representations.first?.pixelsWide, 512)
        let folder = try NewWorkspace.create(name: "Lit", about: "", in: root, icon: png, remembers: false)
        XCTAssertNotNil(ProjectDetails.icon(in: folder))

        let wide = NSImage(size: NSSize(width: 2000, height: 1000), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let scaled = try XCTUnwrap(NewWorkspace.iconData(image: wide).flatMap(NSImage.init(data:)))
        XCTAssertEqual(scaled.representations.first?.pixelsWide, 512)
        XCTAssertEqual(scaled.representations.first?.pixelsHigh, 256)
    }
}

extension NewWorkspaceTests {
    func testTheChosenIconBeatsNewerImagesAgentsSave() throws {
        let red = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let blue = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { NSColor.blue.setFill(); $0.fill(); return true }
        let folder = try NewWorkspace.create(name: "Pinned", about: "", in: root, icon: NewWorkspace.iconData(image: red), remembers: false)
        try XCTUnwrap(NewWorkspace.iconData(image: blue)).write(to: folder.appendingPathComponent("logo.png"))
        let found = try XCTUnwrap(ProjectDetails.icon(in: folder))
        XCTAssertEqual(found.representations.first?.pixelsWide, 8)
    }

    func testHistoryRefusesLinks() throws {
        let workspace = try NewWorkspace.create(name: "Linked", about: "", in: root, icon: nil, remembers: true)
        let outside = root.appendingPathComponent("outside.md")
        try "".write(to: outside, atomically: true, encoding: .utf8)
        let history = workspace.appendingPathComponent(".agenticious/history.md")
        try FileManager.default.removeItem(at: history)
        try FileManager.default.createSymbolicLink(at: history, withDestinationURL: outside)
        NewWorkspace.append("entry", to: history)
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), "")
    }
}
