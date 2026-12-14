import SwiftUI

struct ShortcutSettingsView: View {
    @EnvironmentObject private var hotkeys: SummonHotkeys
    @EnvironmentObject private var presets: TaskPresetStore
    @State private var editing: ShortcutDraft?
    @State private var deleting: SummonShortcut?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Shortcuts").scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                    Spacer()
                    Button("New shortcut", systemImage: "plus") { editing = ShortcutDraft() }
                        .buttonStyle(AgenticiousButtonStyle())
                        .disabled(hotkeys.loadError != nil)
                }
                Text("Open Summon from any app. Give the same preset different keys for different projects or agents.")
                    .foregroundStyle(.secondary)
                if let problem = hotkeys.loadError {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button("Show saved shortcuts") { NSWorkspace.shared.activateFileViewerSelecting([presets.shortcutFile.url]) }
                } else if hotkeys.shortcuts.isEmpty {
                    ContentUnavailableView("No shortcuts yet", systemImage: "keyboard",
                                           description: Text("Choose New shortcut to record your first key combination."))
                        .padding(32)
                }
                ForEach(hotkeys.shortcuts) { shortcut in
                    row(shortcut)
                }
            }
            .padding(28)
        }
        .sheet(item: $editing) { draft in ShortcutEditor(draft: draft) }
        .confirmationDialog("Delete this shortcut?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { shortcut in
            Button("Delete \(shortcut.hotkey.display)", role: .destructive) {
                do { try hotkeys.remove(shortcut) }
                catch { self.error = error.localizedDescription }
            }
        }
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} }
    }

    private func row(_ shortcut: SummonShortcut) -> some View {
        let target = shortcut.target
        let preset = presets.allPresets.first { $0.id == target.presetID }
        return HStack(spacing: 18) {
            Text(shortcut.hotkey.display)
                .scaledFont(.title3.monospaced().bold()).foregroundStyle(AgenticiousStyle.lime)
                .padding(12).frame(minWidth: 92)
                .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Text(preset?.name ?? (target.presetID == nil ? "Project’s last preset" : "Missing preset"))
                    .scaledFont(.headline)
                Label(target.project?.name ?? "Last project", systemImage: target.project?.symbol ?? "clock")
                    .help(target.project?.path ?? "")
                Text(target.configurationSummary).scaledFont(.callout).foregroundStyle(.secondary)
                if let problem = hotkeys.problems[shortcut.id] ?? target.modelProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").scaledFont(.caption).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
            Button("Edit", systemImage: "pencil") { editing = ShortcutDraft(shortcut) }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            Button("Delete shortcut", systemImage: "trash", role: .destructive) { deleting = shortcut }
                .labelStyle(.iconOnly).buttonStyle(.borderless).tint(.red)
        }
        .padding(18).background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ShortcutDraft: Identifiable {
    let id: UUID
    var hotkey: Hotkey?
    var target: SummonTarget

    init(_ shortcut: SummonShortcut? = nil) {
        id = shortcut?.id ?? UUID()
        hotkey = shortcut?.hotkey
        target = shortcut?.target ?? SummonTarget()
    }

    var shortcut: SummonShortcut? { hotkey.map { SummonShortcut(id: id, hotkey: $0, target: target) } }
}

struct ShortcutEditor: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var clients: AgentClients
    @EnvironmentObject private var presets: TaskPresetStore
    @EnvironmentObject private var hotkeys: SummonHotkeys
    @Environment(\.dismiss) private var dismiss
    @State var draft: ShortcutDraft
    @State private var error: String?

    private var problem: String? { draft.shortcut.flatMap(hotkeys.problem) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(hotkeys.shortcuts.contains { $0.id == draft.id } ? "Edit shortcut" : "New shortcut", systemImage: "keyboard")
                .scaledFont(.title2.bold()).foregroundStyle(AgenticiousStyle.lime)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HotkeyRecorder(hotkey: $draft.hotkey)
                    Text("Press the keys together. Include ⌘, ⌃ or ⌥, or use a function key. Esc cancels recording.")
                        .scaledFont(.callout).foregroundStyle(.secondary)
                    Divider()
                    Form {
                        destination
                        configuration
                    }
                    .formStyle(.columns)
                    Text("Worktrees apply to Git projects only and are skipped for Chat.")
                        .scaledFont(.caption).foregroundStyle(.secondary)
                }
                .padding(20)
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
            }
            if let message = error ?? problem {
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                Button("Save shortcut", systemImage: "checkmark") {
                    guard let shortcut = draft.shortcut else { return }
                    do { try hotkeys.save(shortcut); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(AgenticiousButtonStyle())
                .disabled(draft.hotkey == nil || problem != nil)
            }
        }
        .padding(24)
        .frame(width: 560, height: min(520, (NSScreen.main?.visibleFrame.height ?? 700) - 90))
        .background(AgenticiousStyle.ink)
        .tint(AgenticiousStyle.lime)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var destination: some View {
        Picker("Project", selection: $draft.target.project) {
            Text("Last project").tag(Project?.none)
            Text("No project").tag(Optional(Project.none))
            ForEach(store.favorites) { project in
                Text(project.path ?? project.name).tag(Optional(project))
            }
            if let project = draft.target.project, project != .none, !store.favorites.contains(project) {
                Text("\(project.name) (removed)").tag(Optional(project))
            }
        }
        Picker("Preset", selection: $draft.target.presetID) {
            Text("Project’s last preset").tag(String?.none)
            ForEach(presets.allPresets) { preset in Text(preset.name).tag(Optional(preset.id)) }
            if let id = draft.target.presetID, !presets.allPresets.contains(where: { $0.id == id }) {
                Text("Missing preset").tag(Optional(id))
            }
        }
    }

    @ViewBuilder
    private var configuration: some View {
        Picker("Agent", selection: Binding(get: { draft.target.agent }, set: { draft.target.chooseAgent($0) })) {
            Text("Last agent, model and effort").tag(AgentKind?.none)
            ForEach(AgentKind.allCases) { agent in
                Text(clients.isEnabled(agent) ? agent.displayName : "\(agent.displayName) (disabled)")
                    .tag(Optional(agent)).disabled(!clients.isEnabled(agent))
            }
        }
        if let agent = draft.target.agent {
            modelOptions(ModelCatalog.menu(for: agent))
        }
        Picker("Own worktree", selection: $draft.target.useWorktree) {
            Text("Use preference").tag(Bool?.none)
            Text("On").tag(Optional(true))
            Text("Off").tag(Optional(false))
        }
    }

    @ViewBuilder
    private func modelOptions(_ menu: ModelMenu) -> some View {
        let selected = menu.all.first { $0.id == draft.target.modelID }
        Picker("Model", selection: Binding(get: { draft.target.modelID }, set: { draft.target.chooseModel($0) })) {
            ForEach(menu.latest) { model in
                Text(model.isDefault ? model.name : "\(model.name) (latest)").tag(model.id)
            }
            ForEach(menu.families.filter { !$0.versions.isEmpty }) { family in
                Section(family.newest.name) {
                    ForEach(family.versions) { model in Text(model.name).tag(model.id) }
                }
            }
            if selected == nil { Text("Unavailable · \(draft.target.modelID)").tag(draft.target.modelID) }
        }
        let efforts = selected?.efforts ?? []
        Picker("Thinking effort", selection: $draft.target.effort) {
            Text("Default").tag("")
            ForEach(efforts, id: \.self) { Text(ModelCatalog.effortName($0)).tag($0) }
            if !draft.target.effort.isEmpty && !efforts.contains(draft.target.effort) {
                Text("Unavailable · \(draft.target.effort)").tag(draft.target.effort)
            }
        }
        .disabled(efforts.isEmpty && draft.target.effort.isEmpty)
    }
}
