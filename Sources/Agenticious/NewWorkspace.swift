import AppKit
import SwiftUI

/// Makes a fresh workspace folder for a topic: the folder, its icon, and the files that let later agents pick up
/// where earlier ones stopped. Claude Code reads `CLAUDE.md` and Codex reads `AGENTS.md` from their folder on their
/// own, so the instructions reach both without Agenticious adding anything to their commands.
enum NewWorkspace {
    /// Where new workspaces go unless the person picks another place.
    static var defaultLocation: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Agenticious", isDirectory: true)
    }

    /// Agenticious's own files in a workspace: the icon and the history of finished tasks.
    static let dataFolder = ".agenticious"
    static let iconFile = "icon.png"
    static let notesFile = "NOTES.md"
    static let historyFile = "history.md"

    enum Problem: LocalizedError, Equatable {
        case noName, badName, exists

        var errorDescription: String? {
            switch self {
            case .noName: "Give it a name."
            case .badName: "Names can't contain / or :, or start with a dot."
            case .exists: "There's already a folder with this name there."
            }
        }
    }

    static func cleanName(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func problem(name: String, in location: URL) -> Problem? {
        let name = cleanName(name)
        guard !name.isEmpty else { return .noName }
        guard !name.contains("/"), !name.contains(":"), !name.hasPrefix(".") else { return .badName }
        return FileManager.default.fileExists(atPath: location.appendingPathComponent(name).path) ? .exists : nil
    }

    /// Creates the folder and everything in it, and returns it. `icon` is PNG data.
    static func create(name: String, about: String, in location: URL, icon: Data?, remembers: Bool) throws -> URL {
        if let problem = problem(name: name, in: location) { throw problem }
        let name = cleanName(name)
        let folder = location.appendingPathComponent(name, isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: location, withIntermediateDirectories: true)
        // Not with intermediates: this fails if the folder appeared since the check, so it is certainly ours to undo.
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let data = folder.appendingPathComponent(dataFolder, isDirectory: true)
            if icon != nil || remembers { try files.createDirectory(at: data, withIntermediateDirectories: false) }
            if let icon { try icon.write(to: data.appendingPathComponent(iconFile)) }
            if remembers {
                try instructions(name: name, about: about).write(to: folder.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
                // Claude Code reads CLAUDE.md, and `@` brings in another file, so both agents follow one set of instructions.
                try "@AGENTS.md\n".write(to: folder.appendingPathComponent("CLAUDE.md"), atomically: true, encoding: .utf8)
                try notes(name: name).write(to: folder.appendingPathComponent(notesFile), atomically: true, encoding: .utf8)
                try history.write(to: data.appendingPathComponent(historyFile), atomically: true, encoding: .utf8)
            }
        } catch {
            // A half-made folder would block trying again under the same name.
            try? files.removeItem(at: folder)
            throw error
        }
        return folder
    }

    static func instructions(name: String, about: String) -> String {
        let about = about.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        # \(name)
        \(about.isEmpty ? "" : "\n\(about)\n")
        This folder is an Agenticious workspace. People come back to it for new tasks and conversations about the same \
        topic, so it keeps what earlier agents learned.

        ## Remember what you learn

        - Before you start, read `\(notesFile)`. It holds what earlier agents found out and decided here.
        - Before you finish a task, and after any answer worth keeping, update `\(notesFile)` with decisions, findings, \
        open questions and where things are. Rewrite what is out of date instead of only adding to it, and keep it short \
        enough to read in a minute.
        - `\(dataFolder)/\(historyFile)` lists earlier tasks and how each one ended. Agenticious writes it; read it, but \
        don't edit it.
        - Keep the files you make for this topic in this folder, so the next agent finds them.

        """
    }

    static func notes(name: String) -> String {
        """
        # Notes

        What agents have learned about \(name). Agents read this first and keep it up to date; you can edit it too.

        """
    }

    static let history = """
    # History

    Tasks finished in this workspace, newest last. Agenticious adds to this file; agents read it.

    """

    // MARK: - History

    /// Adds a finished task to the workspace's history, if it is a workspace Agenticious set up to remember.
    static func recordFinished(_ task: String, by agent: AgentKind, summary: String?, in project: Project, at date: Date = .now) {
        guard let path = project.path else { return }
        let file = URL(fileURLWithPath: path).appendingPathComponent(dataFolder).appendingPathComponent(historyFile)
        let entry = historyEntry(task, by: agent, summary: summary, at: date)
        historyQueue.async { append(entry, to: file) }
    }

    /// One at a time, so two tasks finishing together both land in the file.
    private static let historyQueue = DispatchQueue(label: "agenticious.workspace-history", qos: .utility)

    static func historyEntry(_ task: String, by agent: AgentKind, summary: String?, at date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // The task as the person typed it; its first line, kept short, is enough to recognize it.
        let line = task.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        let title = line.isEmpty ? "Task" : line.count > 80 ? String(line.prefix(79)) + "…" : line
        return "\n## \(format.string(from: date)) · \(title)\n\n\(agent.displayName): \(summary.isEmpty ? "Finished." : summary)\n"
    }

    /// Only adds to a history file that is already there, so folders Agenticious didn't set up stay untouched.
    /// Links are refused, so the entry can't end up in a file outside the workspace.
    static func append(_ entry: String, to file: URL) {
        let data = file.deletingLastPathComponent()
        guard (try? data.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { return }
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try? handle.write(contentsOf: Data(entry.utf8))
    }

    // MARK: - Icon

    static let colors: [(name: String, color: Color)] = [
        ("Green", AgenticiousStyle.lime), ("Violet", AgenticiousStyle.violet), ("Coral", AgenticiousStyle.coral),
        ("Blue", Color(red: 0.42, green: 0.70, blue: 0.98)), ("Yellow", Color(red: 0.98, green: 0.80, blue: 0.36)),
        ("Pink", Color(red: 0.96, green: 0.52, blue: 0.80)),
    ]

    /// A 512-pixel PNG of the symbol on its color, the same tile the sheet previews.
    @MainActor
    static func iconData(symbol: String, color: Color) -> Data? {
        let renderer = ImageRenderer(content: WorkspaceIconTile(symbol: symbol, color: color, size: 256))
        renderer.scale = 2
        return renderer.nsImage.flatMap(png)
    }

    /// The person's own picture, made square-safe and small enough for the icon search (under 2 MB) as a PNG.
    static func iconData(image: NSImage) -> Data? {
        let side: CGFloat = 512
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(side / size.width, side / size.height, 1)
        let target = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(target.width), pixelsHigh: Int(target.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: target))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func png(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

/// A symbol on a rounded tile of its color: a new workspace's icon.
struct WorkspaceIconTile: View {
    let symbol: String
    let color: Color
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(LinearGradient(colors: [color, color.opacity(0.78)], startPoint: .top, endPoint: .bottom))
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(AgenticiousStyle.ink)
            )
            .frame(width: size, height: size)
    }
}
