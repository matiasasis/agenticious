import AppKit
import SwiftUI

/// What a project folder says about itself: its own icon, and who owns the repository. Looked up once per folder
/// in the background; a folder without either keeps the folder symbol and shows no owner.
@MainActor
final class ProjectDetails: ObservableObject {
    static let shared = ProjectDetails()

    struct Details {
        var icon: NSImage?
        var owner: String?
        var remote: String?
    }

    @Published private var details: [String: Details] = [:]
    private var looked: Set<String> = []

    func icon(for project: Project) -> NSImage? { lookUp(project)?.icon }
    func owner(for project: Project) -> String? { lookUp(project)?.owner }
    func remote(for project: Project) -> String? { lookUp(project)?.remote }

    /// Looks again next time it's shown, for a folder whose icon just changed.
    func forget(_ path: String) {
        looked.remove(path)
        details[path] = nil
    }

    private func lookUp(_ project: Project) -> Details? {
        guard let path = project.path else { return nil }
        if !looked.contains(path) {
            looked.insert(path)
            Task {
                let found = await Task.detached(priority: .utility) { Self.details(of: URL(fileURLWithPath: path)) }.value
                details[path] = found
            }
        }
        return details[path]
    }

    nonisolated static func details(of folder: URL) -> Details {
        let remote = try? Worktrees.git(["config", "--get", "remote.origin.url"], in: folder.path)
        return Details(icon: icon(in: folder), owner: remote.flatMap(owner(ofRemote:)), remote: remote?.isEmpty == false ? remote : nil)
    }

    // MARK: - Icon

    /// Common icon directories relative to the project root.
    nonisolated static let folders = [
        "", "public", "public/images", "public/icons", "static", "static/images", "assets", "assets/images", "assets/icons",
        "app", "src", "src/app", "src/assets", "app/assets/images", "app/assets/images/logos", "app/assets/images/icons",
        "app/frontend/images", "resources", "build", "src-tauri/icons", ".github", "docs", "web",
    ]

    private nonisolated static func swiftResourceFolders(in folder: URL) -> [String] {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("Package.swift").path) else { return [] }
        let sources = folder.appendingPathComponent("Sources")
        let targets = (try? FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return targets.map { "Sources/" + $0.lastPathComponent + "/Resources" }
    }

    /// Square app icons first, then favicons, then logos (which are often wide), when two are equally recent.
    nonisolated static func kind(of name: String) -> Int? {
        let name = name.lowercased()
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        if name == "bundleicon.png" { return -1 }
        if base.hasPrefix("apple-touch-icon") || base.hasPrefix("android-chrome-"), ext == "png" { return 0 }
        if ["icon", "app-icon", "appicon", "icon-512", "icon-192", "logo192", "logo512"].contains(base), ["png", "svg"].contains(ext) { return 0 }
        if base == "favicon" || base.hasPrefix("favicon-"), ["ico", "png", "svg"].contains(ext) { return 1 }
        if base == "logo", ["png", "svg"].contains(ext) { return 2 }
        return nil
    }

    /// Every icon-like file in those folders, the most recently changed one first: an old icon left behind after a
    /// rebrand loses to the new one. Changes are dated by git when the project uses it, else by the file.
    nonisolated static func icon(in folder: URL) -> NSImage? {
        // The icon picked when Agenticious created the workspace wins over any image an agent saves there later.
        let chosen = folder.appendingPathComponent(NewWorkspace.dataFolder).appendingPathComponent(NewWorkspace.iconFile)
        if let image = load(chosen) { return image }
        let files = FileManager.default
        var found: [(relative: String, kind: Int)] = []
        for sub in folders + swiftResourceFolders(in: folder) {
            let directory = sub.isEmpty ? folder : folder.appendingPathComponent(sub)
            for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? [] {
                guard let kind = kind(of: name) else { continue }
                let relative = sub.isEmpty ? name : sub + "/" + name
                let size = (try? folder.appendingPathComponent(relative).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                // Skips empty placeholders and anything too big to be an icon.
                if size > 0 && size < 2_000_000 { found.append((relative, kind)) }
            }
        }
        guard !found.isEmpty else { return nil }
        let committed = commitDates(of: found.map(\.relative), in: folder)
        func date(_ relative: String) -> Date {
            committed[relative] ?? (try? folder.appendingPathComponent(relative).resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
        }
        let ranked = found.sorted { a, b in
            let (dateA, dateB) = (date(a.relative), date(b.relative))
            return dateA != dateB ? dateA > dateB : (a.kind, a.relative) < (b.kind, b.relative)
        }
        return ranked.lazy.compactMap { load(folder.appendingPathComponent($0.relative)) }.first
    }

    /// The last commit that touched each file, from one `git log` walking back until it has seen them all.
    nonisolated static func commitDates(of paths: [String], in folder: URL) -> [String: Date] {
        guard let log = try? Worktrees.git(["log", "--format=@%ct", "--name-only", "--"] + paths, in: folder.path) else { return [:] }
        var dates: [String: Date] = [:]
        var current: Date?
        for line in log.split(separator: "\n") {
            if line.hasPrefix("@"), let seconds = TimeInterval(line.dropFirst()) {
                current = Date(timeIntervalSince1970: seconds)
            } else if let current, dates[String(line)] == nil {
                dates[String(line)] = current
            }
        }
        return dates
    }

    nonisolated static func load(_ url: URL) -> NSImage? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }

    // MARK: - Owner

    /// The account or organization in a remote's address: `git@github.com:acme/app.git`, `https://github.com/acme/app`
    /// and `ssh://git@host/acme/app.git` all give "acme". A nested group (`gitlab.com/acme/tools/app`) gives "acme/tools".
    nonisolated static func owner(ofRemote remote: String) -> String? {
        var address = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        // A remote that's a folder on this Mac has no owner to show.
        guard !address.hasPrefix("/"), !address.hasPrefix("."), !address.hasPrefix("~"), !address.hasPrefix("file:") else { return nil }
        if let scheme = address.range(of: "://") { address = String(address[scheme.upperBound...]) }
        if let at = address.firstIndex(of: "@"), address[..<at].allSatisfy({ $0 != "/" }) { address = String(address[address.index(after: at)...]) }
        // `host:owner/repo` (scp style) or `host/owner/repo`, possibly with a port.
        if let colon = address.firstIndex(of: ":"), !address[..<colon].contains("/") {
            let rest = address[address.index(after: colon)...]
            address = String(address[..<colon]) + "/" + (rest.first?.isNumber == true ? String(rest.drop { $0 != "/" }.dropFirst()) : String(rest))
        }
        let parts = address.split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return nil }
        let owner = parts[1..<(parts.count - 1)].joined(separator: "/")
        return owner.isEmpty ? nil : owner
    }
}

/// The project's icon when it has one, otherwise its folder (or light bulb, for No project) symbol.
struct ProjectSymbol: View {
    let project: Project
    var size: CGFloat = 16
    @ObservedObject private var details = ProjectDetails.shared
    @Environment(\.textScale) private var textScale

    var body: some View {
        if let image = details.icon(for: project) {
            Image(nsImage: image)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: size * textScale, height: size * textScale)
                .clipShape(RoundedRectangle(cornerRadius: size * textScale * 0.22))
                .accessibilityHidden(true)
        } else {
            // A tile like a real icon, so projects without one still line up with those that have one.
            let tint = project.path == nil ? AgenticiousStyle.violet : Color.secondary
            let side = size * textScale
            RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                .fill(tint.opacity(0.16))
                .overlay(RoundedRectangle(cornerRadius: side * 0.22, style: .continuous).strokeBorder(tint.opacity(0.35)))
                .overlay(Image(systemName: project.symbol + ".fill").font(.system(size: side * 0.52, weight: .semibold)).foregroundStyle(tint))
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        }
    }
}

/// `Label(project.name, systemImage: project.symbol)`, with the project's own icon when it has one.
struct ProjectLabel: View {
    let project: Project
    var title: String?
    var iconSize: CGFloat = 16

    var body: some View {
        Label { Text(title ?? project.name) } icon: { ProjectSymbol(project: project, size: iconSize) }
    }
}

/// The repository's owner as a small label over a project's name, the way the app labels its sections. Nothing
/// for a folder without a remote.
struct ProjectOwner: View {
    let project: Project
    @ObservedObject private var details = ProjectDetails.shared

    var body: some View {
        if let owner = details.owner(for: project) {
            Text(owner.uppercased())
                .scaledFont(.system(size: 9, weight: .bold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(AgenticiousStyle.violet)
                .lineLimit(1)
                .help(details.remote(for: project).map { "Owned by \(owner) · \($0)" } ?? "Owned by \(owner)")
                .accessibilityLabel("Owned by \(owner)")
        }
    }
}
