import AppKit
import SwiftUI

enum AddWorkspaceStep: String, Identifiable {
    case choose, create
    var id: String { rawValue }
}

/// Add workspace: open a folder that's already there, or create a new one for a topic, with its own icon and notes
/// that later agents read.
struct AddWorkspaceSheet: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var textScale
    @AppStorage("newWorkspaceLocation") private var locationPath = NewWorkspace.defaultLocation.path
    @AppStorage(FolderTrust.defaultsKey) private var trustsWorkspaces = true
    @State private var isCreating: Bool
    @State private var name = ""
    @State private var about = ""
    @State private var symbol = "lightbulb"
    @State private var colorIndex = 0
    @State private var image: NSImage?
    @State private var remembers = true
    @State private var choosesSymbol = false
    @State private var failure: String?
    @FocusState private var focusesName: Bool

    init(step: AddWorkspaceStep = .choose) {
        _isCreating = State(initialValue: step == .create)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            steps
            footer
        }
        .frame(width: 640)
        .background(AgenticiousStyle.ink)
        .tint(AgenticiousStyle.lime)
        .preferredColorScheme(.dark)
    }

    /// Both steps are always laid out, one of them hidden, so the sheet is the same height on either: macOS doesn't
    /// reliably resize a sheet when its content grows, and the taller step would be squeezed.
    private var steps: some View {
        ZStack(alignment: .top) {
            choices.frame(maxHeight: .infinity, alignment: .top).shown(!isCreating)
            createForm.shown(isCreating)
        }
        .padding(24)
    }

    private var location: URL { URL(fileURLWithPath: locationPath, isDirectory: true) }
    private var problem: NewWorkspace.Problem? { NewWorkspace.problem(name: name, in: location) }
    private var color: Color { NewWorkspace.colors[colorIndex].color }

    // MARK: - Header and footer

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .scaledFont(.system(size: 18, weight: .semibold))
                .foregroundStyle(AgenticiousStyle.lime)
                .scaledFrame(width: 38, height: 38)
                .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(isCreating ? "Create a workspace" : "Add a workspace")
                    .scaledFont(.system(size: 20, weight: .bold, design: .rounded))
                Text(isCreating ? "A new folder for a topic. Agents keep their notes in it."
                                : "A workspace is a folder agents work in.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isCreating {
                Button { failure = nil; isCreating = false } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                .keyboardShortcut(.cancelAction)
            if isCreating {
                Button("Create workspace", action: create)
                    .buttonStyle(AgenticiousButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .background(AgenticiousStyle.panel)
        .overlay(alignment: .top) { Rectangle().fill(AgenticiousStyle.violet.opacity(0.2)).frame(height: 1) }
    }

    // MARK: - Choose

    private var choices: some View {
        VStack(alignment: .leading, spacing: 14) {
            choiceCards
            if trustsWorkspaces { trustNote }
        }
    }

    private var choiceCards: some View {
        HStack(alignment: .top, spacing: 14) {
            WorkspaceChoice(symbol: "folder", title: "Open a folder",
                            detail: "Use a folder you already have, like a code project.",
                            points: ["Any folder on this Mac", "In a git project, each agent can work on its own copy",
                                     "Nothing is added to the folder"],
                            cue: "Choose a folder…", action: open)
            WorkspaceChoice(symbol: "plus.rectangle.on.folder", title: "Create a new one",
                            detail: "Start a fresh folder for a topic, so the next conversation picks up where the last one ended.",
                            points: ["Its own name, place and icon", "Notes that agents read first and keep up to date",
                                     "A history of the tasks finished there"],
                            cue: "Set it up") {
                isCreating = true
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var trustNote: some View {
        Label {
            Text("Adding a folder means you trust it. Agents can read, edit and run files in it without first asking whether you trust the folder. You can change this in Settings.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "checkmark.shield").foregroundStyle(AgenticiousStyle.lime)
        }
        .scaledFont(.caption).foregroundStyle(.secondary)
    }

    private func open() {
        guard let url = FolderPicker.choose() else { return }
        _ = store.addFavorite(url)
        dismiss()
    }

    // MARK: - Create

    private var createForm: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 20) {
                iconEditor
                VStack(alignment: .leading, spacing: 14) {
                    field("Name") {
                        TextField("e.g. Kitchen remodel", text: $name)
                            .textFieldStyle(.plain)
                            .scaledFont(.system(size: 15, weight: .semibold))
                            .focused($focusesName)
                            .onSubmit { if problem == nil { create() } }
                            .inputBox()
                    }
                    field("What's it about? (optional)") {
                        TextEditor(text: $about)
                            .scaledFont(.callout)
                            .scrollContentBackground(.hidden)
                            .scrollIndicators(.never)
                            .frame(height: 64 * textScale)
                            .inputBox()
                    }
                }
            }
            locationRow
            rememberToggle
            if let message = failure ?? (name.isEmpty ? nil : problem?.errorDescription) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(.callout).foregroundStyle(AgenticiousStyle.coral)
            }
        }
        .onChange(of: isCreating) { if isCreating { DispatchQueue.main.async { focusesName = true } } }
        .onAppear { if isCreating { focusesName = true } }
        .onChange(of: name) { failure = nil }
        .onChange(of: locationPath) { failure = nil }
    }

    private var iconEditor: some View {
        VStack(spacing: 14) {
            Button { if image == nil { choosesSymbol = true } } label: {
                Group {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFit()
                            .frame(width: 84 * textScale, height: 84 * textScale)
                            .clipShape(RoundedRectangle(cornerRadius: 84 * textScale * 0.22, style: .continuous))
                    } else {
                        WorkspaceIconTile(symbol: symbol, color: color, size: 84 * textScale)
                    }
                }
                .shadow(color: color.opacity(image == nil ? 0.3 : 0), radius: 10, y: 4)
                .overlay(alignment: .bottomTrailing) {
                    if image == nil {
                        Image(systemName: "pencil")
                            .scaledFont(.system(size: 10, weight: .bold))
                            .foregroundStyle(AgenticiousStyle.ink)
                            .scaledFrame(width: 22, height: 22)
                            .background(Circle().fill(.white))
                            .overlay(Circle().stroke(AgenticiousStyle.ink, lineWidth: 2))
                            .offset(x: 5, y: 5)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(image != nil)
            .help(image == nil ? "Choose a symbol" : "")
            .accessibilityLabel("Icon")
            .accessibilityValue(image == nil ? "\(symbol), \(NewWorkspace.colors[colorIndex].name)" : "Your image")
            .accessibilityHint(image == nil ? "Choose a symbol" : "")
            .popover(isPresented: $choosesSymbol) {
                PresetIconPicker(symbol: $symbol) { choosesSymbol = false }
            }

            if image == nil {
                HStack(spacing: 6) {
                    ForEach(NewWorkspace.colors.indices, id: \.self) { index in
                        let isSelected = index == colorIndex
                        Button { colorIndex = index } label: {
                            Circle().fill(NewWorkspace.colors[index].color)
                                .frame(width: 14 * textScale, height: 14 * textScale)
                                .overlay(Circle().stroke(.white.opacity(isSelected ? 0.9 : 0), lineWidth: 2).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NewWorkspace.colors[index].name)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 3)
                Button("Use an image…", action: chooseImage).buttonStyle(LinkLikeButtonStyle())
            } else {
                Button("Use a symbol instead") { image = nil }.buttonStyle(LinkLikeButtonStyle())
            }
        }
        .frame(width: 128 * textScale)
    }

    private var locationRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(AgenticiousStyle.violet)
            VStack(alignment: .leading, spacing: 2) {
                Text("SAVED IN").scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).tracking(0.8)
                    .foregroundStyle(.secondary)
                Text((location.appendingPathComponent(NewWorkspace.cleanName(name).isEmpty ? "…" : NewWorkspace.cleanName(name)).path
                      as NSString).abbreviatingWithTildeInPath)
                    .scaledFont(.system(size: 12, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button("Change…", action: chooseLocation)
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
        }
        .padding(12)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private var rememberToggle: some View {
        Toggle(isOn: $remembers) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Remember what agents learn (recommended)").scaledFont(.system(size: 13, weight: .semibold))
                Text("""
                    Adds a NOTES.md that every agent here reads first and keeps up to date, and a history of finished \
                    tasks. Claude Code and Codex both pick it up on their own, so the next conversation starts with the context.
                    """)
                    .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .padding(14)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).scaledFont(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Use"
        NSApp.activateForChildWindow()
        guard panel.runModal() == .OK, let url = panel.url, let picked = NSImage(contentsOf: url),
              picked.size.width > 0 else { return }
        image = picked
    }

    private func chooseLocation() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where to create the workspace folder."
        let existing = FileManager.default.fileExists(atPath: locationPath)
        panel.directoryURL = existing ? location : FileManager.default.homeDirectoryForCurrentUser
        NSApp.activateForChildWindow()
        if panel.runModal() == .OK, let url = panel.url { locationPath = url.standardizedFileURL.path }
    }

    private func create() {
        failure = nil
        let icon = image.flatMap(NewWorkspace.iconData(image:)) ?? NewWorkspace.iconData(symbol: symbol, color: color)
        do {
            let folder = try NewWorkspace.create(name: name, about: about, in: location, icon: icon, remembers: remembers)
            ProjectDetails.shared.forget(folder.standardizedFileURL.path)
            _ = store.addFavorite(folder)
            dismiss()
        } catch {
            failure = "Couldn't create the folder: \(error.localizedDescription)"
        }
    }
}

/// One of the two big choices: a symbol, a title and a line on what it does. Green under the pointer.
private struct WorkspaceChoice: View {
    let symbol: String
    let title: String
    let detail: String
    let points: [String]
    let cue: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .scaledFont(.system(size: 22, weight: .semibold))
                    .foregroundStyle(AgenticiousStyle.lime)
                Text(title).scaledFont(.system(size: 15, weight: .bold))
                    .foregroundStyle(isHovered ? AgenticiousStyle.lime : .primary)
                Text(detail).scaledFont(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(points, id: \.self) { point in
                        Label {
                            Text(point).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "checkmark").foregroundStyle(AgenticiousStyle.lime)
                        }
                        .scaledFont(.system(size: 12))
                    }
                }
                .padding(.top, 6)
                Spacer(minLength: 12)
                HStack(spacing: 4) {
                    Text(cue)
                    Image(systemName: "chevron.right").scaledFont(.system(size: 10, weight: .bold))
                }
                .scaledFont(.system(size: 13, weight: .semibold))
                .foregroundStyle(AgenticiousStyle.lime.opacity(isHovered ? 1 : 0.8))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(18)
            .background(isHovered ? AgenticiousStyle.lime.opacity(0.08) : AgenticiousStyle.panel,
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(isHovered ? AgenticiousStyle.lime.opacity(0.6) : AgenticiousStyle.violet.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Small green text that brightens under the pointer, for the icon's secondary actions.
private struct LinkLikeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hover { isHovered in
            configuration.label
                .scaledFont(.system(size: 11, weight: .semibold))
                .foregroundStyle(AgenticiousStyle.lime.opacity(configuration.isPressed ? 0.6 : isHovered ? 1 : 0.8))
                .underline(isHovered)
                .contentShape(Rectangle())
        }
    }

    private struct Hover<Content: View>: View {
        @ViewBuilder let content: (Bool) -> Content
        @State private var isHovered = false

        var body: some View { content(isHovered).onHover { isHovered = $0 } }
    }
}

private extension View {
    /// Hidden but still taking its room, and out of reach of the pointer, the keyboard and VoiceOver.
    func shown(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).allowsHitTesting(isShown).disabled(!isShown).accessibilityHidden(!isShown)
    }

    func inputBox() -> some View {
        padding(10)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
    }
}
