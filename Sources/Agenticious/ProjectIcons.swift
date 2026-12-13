import AppKit
import SwiftUI

/// A project's own icon, from where projects usually keep one: a web app's favicon or touch icon, a logo at the
/// top of the repository, an Electron or Tauri app icon. Looked up once per folder; a folder without one keeps
/// the plain folder symbol.
@MainActor
final class ProjectIcons: ObservableObject {
    static let shared = ProjectIcons()
    @Published private var icons: [String: NSImage] = [:]
    private var looked: Set<String> = []

    func icon(for project: Project) -> NSImage? {
        guard let path = project.path else { return nil }
        if !looked.contains(path) {
            looked.insert(path)
            Task {
                let image = await Task.detached(priority: .utility) { Self.find(in: URL(fileURLWithPath: path)) }.value
                if let image { icons[path] = image }
            }
        }
        return icons[path]
    }

    /// Square, high-resolution icons before favicons, and favicons before logos, which are often wide.
    nonisolated static let candidates = [
        "public/apple-touch-icon.png", "public/apple-touch-icon-precomposed.png", "public/icon.png", "public/icon.svg",
        "public/logo192.png", "public/android-chrome-192x192.png",
        "app/icon.png", "app/icon.svg", "src/app/icon.png", "src/app/icon.svg", "app/apple-icon.png", "src/app/apple-icon.png",
        "build/icon.png", "src-tauri/icons/icon.png", "resources/icon.png", "assets/icon.png", "icon.png", "icon.svg",
        "public/favicon.svg", "public/favicon.png", "public/favicon.ico", "static/favicon.svg", "static/favicon.png",
        "static/favicon.ico", "app/favicon.ico", "src/app/favicon.ico", "src/favicon.ico", "web/favicon.png",
        "app/assets/images/favicon.png", "app/assets/images/favicon.ico", "assets/favicon.png", "assets/favicon.ico",
        "docs/favicon.ico", "docs/favicon.png", "favicon.svg", "favicon.png", "favicon.ico",
        ".github/logo.png", ".github/icon.png", "assets/logo.png", "docs/logo.png", "logo.svg", "logo.png",
    ]

    /// The first candidate that opens as an image; one that doesn't (a placeholder, an odd format) is skipped.
    nonisolated static func find(in folder: URL) -> NSImage? {
        candidates.lazy.map { folder.appendingPathComponent($0) }.filter { url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            // Skips empty placeholders and anything too big to be an icon.
            return size > 0 && size < 2_000_000
        }.compactMap(load).first
    }

    nonisolated static func load(_ url: URL) -> NSImage? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }
}

/// The project's icon when it has one, otherwise its folder (or light bulb, for No project) symbol.
struct ProjectSymbol: View {
    let project: Project
    var size: CGFloat = 16
    @ObservedObject private var icons = ProjectIcons.shared
    @Environment(\.textScale) private var textScale

    var body: some View {
        if let image = icons.icon(for: project) {
            Image(nsImage: image)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: size * textScale, height: size * textScale)
                .clipShape(RoundedRectangle(cornerRadius: size * textScale * 0.22))
                .accessibilityHidden(true)
        } else {
            Image(systemName: project.symbol).accessibilityHidden(true)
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
