import XCTest
import AppKit
@testable import Agenticious

final class ProjectDetailsTests: XCTestCase {
    func testOwnerComesFromTheRemoteAddress() {
        XCTAssertEqual(ProjectDetails.owner(ofRemote: "git@github.com:acme/app.git"), "acme")
        XCTAssertEqual(ProjectDetails.owner(ofRemote: "https://github.com/acme/app"), "acme")
        XCTAssertEqual(ProjectDetails.owner(ofRemote: "https://someone@github.com/acme/app.git\n"), "acme")
        XCTAssertEqual(ProjectDetails.owner(ofRemote: "ssh://git@git.example.com:2222/acme/app.git"), "acme")
        XCTAssertEqual(ProjectDetails.owner(ofRemote: "https://gitlab.com/acme/tools/app.git"), "acme/tools")
        XCTAssertNil(ProjectDetails.owner(ofRemote: "/Users/someone/repos/app.git"))
        XCTAssertNil(ProjectDetails.owner(ofRemote: "file:///srv/app.git"))
        XCTAssertNil(ProjectDetails.owner(ofRemote: "github.com/app"))
    }

    func testOnlyIconLikeNamesCount() {
        XCTAssertEqual(ProjectDetails.kind(of: "apple-touch-icon-180x180.png"), 0)
        XCTAssertEqual(ProjectDetails.kind(of: "icon.png"), 0)
        XCTAssertEqual(ProjectDetails.kind(of: "favicon.ico"), 1)
        XCTAssertEqual(ProjectDetails.kind(of: "favicon-32x32.png"), 1)
        XCTAssertEqual(ProjectDetails.kind(of: "logo.svg"), 2)
        XCTAssertNil(ProjectDetails.kind(of: "logo_airbnb.png"))
        XCTAssertNil(ProjectDetails.kind(of: "info_icon.png"))
        XCTAssertNil(ProjectDetails.kind(of: "favicon.txt"))
    }

    func testSwiftPackageFindsItsBundledProjectIcon() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: project) }
        let resources = project.appendingPathComponent("Sources/Example/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let bundleIcon = resources.appendingPathComponent("BundleIcon.png")
        let appIcon = resources.appendingPathComponent("AppIcon.png")
        try png(.blue, size: 64).write(to: bundleIcon)
        try png(.green, size: 32).write(to: appIcon)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for icon in [bundleIcon, appIcon] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: icon.path)
        }

        XCTAssertNil(ProjectDetails.icon(in: project))
        try Data().write(to: project.appendingPathComponent("Package.swift"))
        XCTAssertEqual(ProjectDetails.icon(in: project)?.size.width, 64)
        try FileManager.default.removeItem(at: bundleIcon)
        XCTAssertEqual(ProjectDetails.icon(in: project)?.size.width, 32)
    }

    /// An old icon left in place after a rebrand loses to the one changed since, whatever folder each is in.
    func testTheMostRecentlyCommittedIconWins() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("public"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("app/assets/images/logos"), withIntermediateDirectories: true)

        func git(_ arguments: String..., date: String? = nil) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git", "-C", folder.path, "-c", "user.name=Test", "-c", "user.email=test@example.com"] + arguments
            var environment = ProcessInfo.processInfo.environment
            if let date { environment["GIT_AUTHOR_DATE"] = date; environment["GIT_COMMITTER_DATE"] = date }
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, arguments.joined(separator: " "))
        }

        try git("init", "-q")
        try png(.blue, size: 64).write(to: folder.appendingPathComponent("public/apple-touch-icon.png"))
        try git("add", ".")
        try git("commit", "-qm", "Old icon", date: "2016-06-21T12:00:00Z")
        try png(.green, size: 32).write(to: folder.appendingPathComponent("app/assets/images/logos/favicon.png"))
        try git("add", ".")
        try git("commit", "-qm", "New icon", date: "2024-01-19T12:00:00Z")
        try git("remote", "add", "origin", "git@github.com:acme/app.git")

        let details = ProjectDetails.details(of: folder)
        XCTAssertEqual(details.icon?.size.width, 32, "the newer favicon, not the older touch icon")
        XCTAssertEqual(details.owner, "acme")
        XCTAssertNil(ProjectDetails.icon(in: folder.appendingPathComponent("public/missing")))
    }

    private func png(_ color: NSColor, size: Int) throws -> Data {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        image.unlockFocus()
        let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
