import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        VStack(spacing: 0) {
            SettingsTabBar()
            switch store.selection {
            case .shortcuts: ShortcutSettingsView()
            case .skills: SkillLibraryView()
            case .preferences: PreferencesView()
            case .updates: UpdatesView()
            default: TaskSettingsView()
            }
        }
    }
}

/// Settings' tabs, with Back to queue at the end.
struct SettingsTabBar: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        HStack(spacing: 8) {
            Text("SETTINGS").scaledFont(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1).foregroundStyle(.secondary).fixedSize().padding(.trailing, 12)
            // Short of room (larger text, a narrow window), Back to queue shrinks to its arrow first, then the tabs to
            // their icons, before a tab wraps.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { tabs(iconOnly: false); Spacer(minLength: 0); backToQueue }
                HStack(spacing: 8) { tabs(iconOnly: false); Spacer(minLength: 0); backToQueue(iconOnly: true) }
                HStack(spacing: 8) { tabs(iconOnly: true); Spacer(minLength: 0); backToQueue(iconOnly: true) }
            }
        }
        .padding(20).background(AgenticiousStyle.panel)
    }

    private func tabs(iconOnly: Bool) -> some View {
        HStack(spacing: 8) {
            tab("Task presets", symbol: "square.stack", selection: .settings, iconOnly: iconOnly)
            tab("Shortcuts", symbol: "keyboard", selection: .shortcuts, iconOnly: iconOnly)
            tab("Skills", symbol: "books.vertical", selection: .skills, iconOnly: iconOnly)
            tab("Preferences", symbol: "slider.horizontal.3", selection: .preferences, iconOnly: iconOnly)
            tab("Updates", symbol: "arrow.down.circle", selection: .updates, iconOnly: iconOnly)
        }
    }

    private var backToQueue: some View { backToQueue(iconOnly: false) }

    private func backToQueue(iconOnly: Bool) -> some View {
        Button { store.show(.queue) } label: { label("Back to queue", symbol: "arrow.left", iconOnly: iconOnly) }
            .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            .help(iconOnly ? "Back to queue" : "")
    }

    private func tab(_ title: String, symbol: String, selection: Selection, iconOnly: Bool) -> some View {
        Button { store.selection = selection } label: { label(title, symbol: symbol, iconOnly: iconOnly) }
            .buttonStyle(AgenticiousButtonStyle(isPrimary: store.selection == selection, isCompact: true))
            .accessibilityAddTraits(store.selection == selection ? .isSelected : [])
            .help(iconOnly ? title : "")
    }

    @ViewBuilder
    private func label(_ title: String, symbol: String, iconOnly: Bool) -> some View {
        if iconOnly { Label(title, systemImage: symbol).labelStyle(.iconOnly) } else { Label(title, systemImage: symbol) }
    }
}

enum PreferencesSection: String, CaseIterable, Identifiable {
    case general
    case agents
    case appearance
    case notifications
    case refresh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .agents: "Coding agents"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .refresh: "Background refresh"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .agents: "terminal"
        case .appearance: "paintpalette"
        case .notifications: "bell.badge"
        case .refresh: "arrow.triangle.2.circlepath"
        }
    }
}

private struct PreferencesView: View {
    @AppStorage("preferencesSection") private var section = PreferencesSection.general
    @Environment(\.textScale) private var textScale

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PreferencesSection.allCases) { item in
                    Button { section = item } label: {
                        // Icons of different widths in one column, so every title starts at the same place.
                        Label { Text(item.title) } icon: { Image(systemName: item.symbol).scaledFrame(width: 18) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .foregroundStyle(section == item ? AgenticiousStyle.lime : Color.primary)
                            .background(section == item ? AgenticiousStyle.panel : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            // Wider with larger text, but by what its longest title needs, not by the whole factor: the pane beside it
            // needs the room more.
            .padding(20).frame(width: 230 + 80 * (textScale - 1))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(section.title).scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                    switch section {
                    case .general: GeneralPreferencesView()
                    case .agents: AgentPreferencesView()
                    case .appearance: AppearancePreferencesView()
                    case .notifications: NotificationPreferencesView()
                    case .refresh: RefreshPreferencesView()
                    }
                }
                .padding(28).frame(maxWidth: 760, alignment: .leading)
                // Narrower than the pane, the page keeps to the left beside the section list rather than centring.
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct GeneralPreferencesView: View {
    @AppStorage("useWorktree") private var useWorktree = true
    @AppStorage(SummonPosition.defaultsKey) private var summonPosition = SummonPosition.mainDisplay
    @Environment(\.textScale) private var textScale

    var body: some View {
        PreferencesPanel {
            Toggle("Give each new agent its own worktree (recommended)", isOn: $useWorktree)
            Text("A worktree is a private copy of your project for one agent, so agents working at the same time don't overwrite each other's changes. It applies to projects that use Git, and you can turn it off for a single task when you start it.")
                .scaledFont(.caption).foregroundStyle(.secondary)
            Divider()
            WorkspaceTrustToggle()
            Divider()
            PreferencesMenuRow(title: "Summon window opens", picker: Picker("Summon window opens", selection: $summonPosition) {
                ForEach(SummonPosition.allCases) { position in
                    Text(position.title + (position == .mainDisplay ? " (default)" : "")).scaledFont(.body, textScale).tag(position)
                }
            })
            Text("Where a shortcut or a Stream Deck key opens the floating Summon window. The main display is the one with the menu bar.")
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct AgentPreferencesView: View {
    @EnvironmentObject private var clients: AgentClients

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Only the assistants turned on here are offered when you summon an agent, checked under Providers and shown in the usage meters. Keep at least one on.")
                .scaledFont(.callout).foregroundStyle(.secondary)
            PreferencesPanel {
                ForEach(AgentKind.allCases) { agent in
                    AgentClientToggle(agent: agent, isOn: Binding { clients.isEnabled(agent) } set: { clients.setEnabled(agent, $0) })
                        .disabled(clients.enabled == [agent])
                        .help(clients.enabled == [agent] ? "Turn on another agent before turning this one off." : "")
                    if agent != AgentKind.allCases.last { Divider() }
                }
            }
            HStack(spacing: 12) {
                Button("Check again", systemImage: "arrow.clockwise") { Task { await clients.detect() } }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                    .disabled(clients.isDetecting)
                Button("Show welcome guide", systemImage: "hand.wave") { clients.isShowingOnboarding = true }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            }
        }
        .task { if clients.installed == nil { await clients.detect() } }
    }
}

private struct AppearancePreferencesView: View {
    @State private var location = TaskCardPreferences.Location.sidebar
    private var sidebar = TaskCardPreferences(.sidebar)
    private var home = TaskCardPreferences(.home)
    @AppStorage(TextScale.key) private var storedTextScale = 1.0
    @AppStorage(ConversationStyle.key) private var conversationStyle = ConversationStyle.simple
    @AppStorage(ConversationStyle.showsToolCallsKey) private var showsToolCalls = false
    @Environment(\.textScale) private var textScale

    /// A size between two steps (from `-textScale`) shows as the nearer one.
    private var textSize: Binding<Double> {
        Binding { TextScale.nearestStep(to: storedTextScale) } set: { TextScale.store($0) }
    }

    var body: some View {
        PreferencesPanel { ThemePicker() }
        PreferencesPanel {
            PreferencesMenuRow(title: "Text size", picker: Picker("Text size", selection: textSize) {
                ForEach(TextScale.steps, id: \.self) { step in
                    Text(TextScale.label(step) + (step == 1 ? " (default)" : "")).scaledFont(.body, textScale).tag(step)
                }
            })
            Text("Scales all text in Agenticious, the terminal included. ⌘+ and ⌘− change it too; ⌘0 puts it back.")
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
        PreferencesPanel {
            StatusColorSettings()
        }
        PreferencesPanel {
            Toggle(isOn: $showsToolCalls) { Text("Show tool calls").frame(maxWidth: .infinity, alignment: .leading) }
            Text("Shows what every agent does, such as running a command or reading a file, in a block between its messages. The checkbox above each conversation changes this too.")
                .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            PreferencesMenuRow(title: "Conversation style", picker: Picker("Conversation style", selection: $conversationStyle) {
                ForEach(ConversationStyle.allCases, id: \.self) { style in
                    Text(style.title).scaledFont(.body, textScale).tag(style)
                }
            })
            Text("Simple keeps each block closed, on one line. Click it for the details. Code is for software work: commands and file changes start open, with what they printed or changed.")
                .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        PreferencesPanel {
            HStack {
                Text("Task cards").scaledFont(.headline)
                Spacer()
                Picker("Customize cards in", selection: $location) {
                    Text("Sidebar").tag(TaskCardPreferences.Location.sidebar)
                    Text("Home").tag(TaskCardPreferences.Location.home)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            let cards = location == .sidebar ? sidebar : home
            HStack {
                Text("Card size")
                Spacer()
                Picker("Card size", selection: cards.$isCompact) {
                    Text("Regular").tag(false)
                    Text("Compact").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            Text("Each size remembers its own details. The task, status icon and requests for your attention always stay visible.")
                .scaledFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            let details = cardDetails(cards.selection)
            let previewWidth = (location == .sidebar ? 276 : 340) * textScale
            let preview = VStack(alignment: .leading, spacing: 12) {
                Text("Preview").scaledFont(.headline)
                Group {
                    if location == .sidebar {
                        SessionRow(session: Self.example, isSelected: false)
                    } else {
                        SessionCard(session: Self.example)
                    }
                }
                .frame(maxWidth: previewWidth)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // Beside the list, the preview stays in view while you change a detail; a narrow window puts it underneath.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    details.frame(minWidth: 250 * textScale, idealWidth: 250 * textScale, maxWidth: .infinity)
                    preview.frame(width: previewWidth)
                }
                VStack(alignment: .leading, spacing: 20) { details; Divider(); preview }
            }
        }
    }

    private static let example: AgentSession = {
        let session = AgentSession(task: "Add a search box", agent: .codex, project: .none,
                                   directory: URL(fileURLWithPath: "/example"),
                                   startedAt: Date().addingTimeInterval(-180),
                                   worktree: Worktree(repositoryRoot: "/example", path: "/example/search", branch: "feature/search"),
                                   effort: "high", taskType: TaskType(template: .custom))
        session.status = .working
        session.isRunning = true
        session.chunks = [Chunk(id: 1, title: "Search by title", status: .done),
                          Chunk(id: 2, title: "Show results", status: .inProgress),
                          Chunk(id: 3, title: "Test search", status: .pending)]
        session.addCleanup(CleanupTask(command: "dropdb search_test", isApproved: false))
        return session
    }()

    private func cardDetails(_ fields: Binding<TaskCardFields>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PreferencesMenuRow(title: "Agent", picker: Picker("Agent", selection: fields.agentStyle) {
                ForEach(TaskCardFields.AgentStyle.allCases, id: \.self) { style in
                    Text(style.title).scaledFont(.body, textScale).tag(style)
                }
            })
            cardDetail("Model and effort", isOn: fields[.model])
            cardDetail("Status text", isOn: fields[.status])
            cardDetail("Preset name and icon", isOn: fields[.preset])
            cardDetail("Startup activity", isOn: fields[.startup])
            cardDetail("Progress bar", isOn: fields[.progress])
            cardDetail("Step count", isOn: fields[.stepCount])
            cardDetail("Step list", isOn: fields[.steps])
            cardDetail("Branch name", isOn: fields[.branch])
            cardDetail("Worktree folder", isOn: fields[.worktree])
            cardDetail("Elapsed time", isOn: fields[.elapsed])
            cardDetail("Pending cleanup", isOn: fields[.cleanup])
            if location == .sidebar {
                cardDetail("Action buttons", isOn: fields[.actions])
            }
        }
    }

    private func cardDetail(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

/// The rounded panel a preferences page's rows sit in.
private struct PreferencesPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) { content }
            .toggleStyle(.switch).padding(20)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// A title with its pop-up beside it. With larger text in a narrow window the pop-up goes under its title instead
/// of squeezing it out.
private struct PreferencesMenuRow<Control: View>: View {
    let title: String
    let picker: Control
    @Environment(\.textScale) private var textScale

    var body: some View {
        let title = Text(title)
        let picker = picker.labelsHidden().pickerStyle(.menu).fixedSize(horizontal: textScale == 1, vertical: true)
        let sideBySide = HStack(alignment: .firstTextBaseline) { title; Spacer(); picker.fixedSize() }
        if textScale == 1 {
            sideBySide
        } else {
            ViewThatFits(in: .horizontal) {
                sideBySide
                VStack(alignment: .leading, spacing: 12) { title; picker }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct RefreshPreferencesView: View {
    @EnvironmentObject private var store: SessionStore
    @AppStorage(BackgroundCheck.worktrees.defaultsKey) private var worktrees = BackgroundCheck.worktrees.recommended
    @AppStorage(BackgroundCheck.providers.defaultsKey) private var providers = BackgroundCheck.providers.recommended
    @AppStorage(BackgroundCheck.usage.defaultsKey) private var usage = BackgroundCheck.usage.recommended
    @AppStorage(BackgroundCheck.models.defaultsKey) private var models = BackgroundCheck.models.recommended
    @Environment(\.textScale) private var textScale

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Checks only run while Agenticious is the app in front. When you come back to it, anything older than its interval refreshes right away; switching back and forth in between doesn't trigger extra checks.")
                .scaledFont(.callout).foregroundStyle(.secondary)
            Button("Use recommended for all", systemImage: "wand.and.stars") {
                providers = BackgroundCheck.providers.recommended
                usage = BackgroundCheck.usage.recommended
                models = BackgroundCheck.models.recommended
                worktrees = BackgroundCheck.worktrees.recommended
            }
            .buttonStyle(AgenticiousButtonStyle())
            .disabled(providers == BackgroundCheck.providers.recommended && usage == BackgroundCheck.usage.recommended
                      && models == BackgroundCheck.models.recommended && worktrees == BackgroundCheck.worktrees.recommended)
            row(.providers, selection: $providers)
            row(.usage, selection: $usage)
            row(.models, selection: $models)
            row(.worktrees, selection: $worktrees)
        }
    }

    private func row(_ check: BackgroundCheck, selection: Binding<TimeInterval>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let title = Text(check.title).scaledFont(.headline)
            let picker = Picker(check.title, selection: selection) {
                ForEach(check.options, id: \.self) { interval in
                    Text(BackgroundCheck.label(for: interval) + (interval == check.recommended ? " (recommended)" : ""))
                        .scaledFont(.body, textScale).tag(interval)
                }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize(horizontal: textScale == 1, vertical: true)
            let sideBySide = HStack(alignment: .firstTextBaseline) { title; Spacer(); picker.fixedSize() }
            // The pop-up never shrinks, so with larger text it goes under a title it would leave no room for.
            if textScale == 1 && check != .worktrees {
                sideBySide
            } else {
                ViewThatFits(in: .horizontal) {
                    sideBySide
                    VStack(alignment: .leading, spacing: 12) { title; picker }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Text(check.detail).scaledFont(.callout).foregroundStyle(.secondary)
            Label("Best fit: \(BackgroundCheck.label(for: check.recommended).lowercased()). \(check.reason)", systemImage: "star.fill")
                .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
            if check == .worktrees {
                HStack {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        store.checkWork()
                        store.showsWorkReport = true
                    }
                    .disabled(store.checkingWork)
                    if store.checkingWork {
                        ProgressView().controlSize(.small)
                    } else if store.workReport != nil {
                        Button("View results") { store.showsWorkReport = true }
                    }
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }
        }
        .padding(20)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}
