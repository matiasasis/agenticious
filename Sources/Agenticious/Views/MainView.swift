import AppKit
import SwiftUI

/// One window: projects and their agents on the left; the selected agent (with its live terminal) or an overview on the right;
/// the footer below both.
struct MainView: View {
    @AppStorage(StatusPalette.key) private var palette = StatusPalette()
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var clients: AgentClients
    @EnvironmentObject private var modelNews: ModelNews
    @Environment(\.textScale) private var textScale

    var body: some View {
        // Stacked for the same reason as the sidebar: insets on macOS 27 make clicks land in the wrong place.
        VStack(spacing: 0) {
            NavigationSplitView {
                Sidebar()
                    // Wider with the text, or the project names and the wordmark are cut short.
                    .navigationSplitViewColumnWidth(min: 260 * textScale, ideal: 300 * textScale, max: 420 * textScale)
            } detail: {
                VStack(spacing: 0) {
                    ControlRoomBar()
                    detail
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(AgenticiousStyle.ink)
            }
            FooterBar()
        }
        .tint(AgenticiousStyle.lime)
        .environment(\.statusPalette, palette)
        .preferredColorScheme(.dark)
        .sheet(item: $store.composer) {
            NewTaskSheet(target: SummonTarget(project: $0.project, presetID: $0.template?.id),
                         lastProject: store.lastUsedProject, projectIsFixed: $0.isProjectFixed, launch: store.launch)
        }
        // Its own view, so the two sheets don't share one presentation slot.
        .background { Color.clear.sheet(isPresented: $clients.isShowingOnboarding) { OnboardingSheet() } }
        .background { Color.clear.sheet(isPresented: showsModelNews) { ModelNewsSheet() } }
        .background { Color.clear.sheet(item: $store.addingWorkspace) { AddWorkspaceSheet(step: $0) } }
        .background { Color.clear.sheet(item: $store.cleanupReview) { CleanupReviewView(review: $0) } }
        .background { Color.clear.sheet(isPresented: $store.showsWorkReport) { WorkReviewView() } }
        .background { Color.clear.sheet(item: $store.renamingSession) { RenameSessionSheet(session: $0) } }
        .appMessage($store.alert)
        .onAppear(perform: launchFromCommandLine)
    }

    /// New models wait while the Summon window, Add workspace or the welcome guide is open, then show.
    private var showsModelNews: Binding<Bool> {
        Binding(get: { !modelNews.pending.isEmpty && store.composer == nil && store.addingWorkspace == nil && !clients.isShowingOnboarding },
                set: { if !$0 { modelNews.pending = [] } })
    }

    @ViewBuilder
    private var detail: some View {
        if store.selection == .cleanup {
            CleanupInbox()
        } else if store.selection == .history {
            HistoryView()
        } else if store.selection == .providers {
            ProvidersView()
        } else if [.settings, .shortcuts, .skills, .preferences, .updates].contains(store.selection) {
            SettingsView()
        } else if let session = store.selectedSession {
            VStack(spacing: 0) {
                if session.isMarkedFinished {
                    HStack {
                        Button("Back to history", systemImage: "chevron.left") { store.selection = .history }
                            .buttonStyle(.plain)
                            .foregroundStyle(AgenticiousStyle.lime)
                        Spacer()
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                }
                SessionDetailView(session: session)
                    .id(session.id)
                    .overlay(alignment: .leading) {
                        if !session.isMarkedFinished {
                            palette.color(session.statusKind).opacity(0.5)
                                .frame(width: 2)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            }
        } else {
            OverviewView()
        }
    }

    /// New agents default to the project of whatever you're looking at.
    private var defaultProject: Project {
        store.composerProject
    }

    private func launchFromCommandLine() {
        guard let options = store.takeCommandLineOptions() else { return }
        if let template = options.newAgentTemplate { store.composer = Composer(project: defaultProject, template: store.presets.preset(id: template)) }
        if let template = options.summonPanelTemplate { store.summon.show(presetID: template, in: store) }
        if options.showSettings { store.selection = .settings }
        if options.showPreferences { store.selection = .preferences }
        if options.showSkills { store.selection = .skills }
        if options.showUpdates { store.selection = .updates }
        if options.showProviders { store.selection = .providers }
        if options.showFinished { store.show(.finished) }
        if let step = options.addWorkspaceStep { store.addingWorkspace = step }
        if let id = options.sessionToShow, store.session(id) != nil { store.selection = .session(id) }
        guard let task = options.task else { return }

        let project = options.directory.map { store.addFavorite($0) } ?? .none
        let menu = ModelCatalog.menu(for: options.agent)
        let model = options.model.map { id in
            menu.launchChoice(menu.all.first { $0.id == id } ?? ModelChoice(id: id, name: id, efforts: [], defaultEffort: nil))
        }
        _ = try? store.launch(task: task, agent: options.agent, model: model, effort: options.effort, project: project)
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @EnvironmentObject private var store: SessionStore
    @State private var collapsed: Set<Project.ID> = []
    @Namespace private var workspaceList
    @State private var frames: [Project: CGRect] = [:]
    @GestureState private var drag: WorkspaceDrag?
    private let spacing: CGFloat = 18

    // Stacked rather than set as the list's safe-area insets: on macOS 27 a click in a ScrollView with insets
    // lands as far below the button as the insets are tall, so Summon agent opened from the card underneath it.
    var body: some View {
        VStack(spacing: 0) {
            header
            WorkspaceScrollView { workspaces }
            footer
        }
        .background(AgenticiousStyle.ink)
    }

    private var workspaces: some View {
        let groups = store.visibleProjectGroups
        let projects = groups.map(\.project).filter { $0 != .none }
        return VStack(alignment: .leading, spacing: spacing) {
            if store.visibleSessions.isEmpty {
                Text("Queue clear. Summon an agent to get started.")
                    .scaledFont(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            HStack {
                Text("WORKSPACES").scaledFont(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1)
                Spacer()
                Button("Add workspace…", systemImage: "folder.badge.plus") { store.addingWorkspace = .choose }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .tooltip("Add a workspace: open a folder or create a new one")
            }.foregroundStyle(.secondary).padding(.horizontal, 4)
            ForEach(groups) { group in
                let isCollapsed = collapsed.contains(group.id)
                // No project isn't a folder like the rest, so a line sets it apart.
                if group.project == .none, !projects.isEmpty {
                    Rectangle().fill(AgenticiousStyle.violet.opacity(0.18)).frame(height: 1).padding(.horizontal, 4)
                }
                VStack(spacing: 8) {
                    ProjectHeader(group: group, projects: projects, isCollapsed: isCollapsed,
                                  reorder: reorder(group.project, in: projects)) {
                        if isCollapsed { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
                    }
                    if !isCollapsed {
                        ForEach(group.sessions) { session in
                            SessionRow(session: session, isSelected: store.selection == .session(session.id))
                                .contextMenu { SessionMenu(session: session) }
                        }
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(workspaceList)) } action: { frames[group.project] = $0 }
                .onDisappear { frames[group.project] = nil }
                .opacity(drag?.source == group.project ? 0.5 : 1)
                .overlay(alignment: drag?.down == true ? .bottom : .top) {
                    if let drag, drag.target == group.project {
                        Capsule().fill(AgenticiousStyle.lime).frame(height: 2)
                            .offset(y: drag.down ? spacing / 2 : -spacing / 2).allowsHitTesting(false)
                    }
                }
            }
        }
        .coordinateSpace(name: workspaceList)
        .padding(12)
    }

    private func reorder(_ project: Project, in projects: [Project]) -> some Gesture {
        func destination(at point: CGPoint) -> Project? {
            projects.first { $0 != project && frames[$0]?.insetBy(dx: 0, dy: -spacing / 2).contains(point) == true }
        }

        return DragGesture(minimumDistance: 5, coordinateSpace: .named(workspaceList))
            .updating($drag) { value, state, _ in
                state = WorkspaceDrag(source: project, target: destination(at: value.location), down: value.translation.height > 0)
            }
            .onEnded { value in
                if let target = destination(at: value.location) { store.moveWorkspace(project, to: target) }
            }
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("AGENTICIOUS").scaledFont(.system(size: 17, weight: .black, design: .rounded))
                        Text(store.updater.version)
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Version \(store.updater.version)")
                    }
                    Text("A LITTLE CHAOS. A LOT DONE.")
                        .scaledFont(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1).foregroundStyle(AgenticiousStyle.lime)
                }
                Spacer(minLength: 0)
            }
            AgentCounters()
        }
        .padding([.horizontal, .top], 16)
        .padding(.bottom, 8)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            // On every screen: while it shows, agents' plans and finished turns can't reach the app.
            if let error = store.serverError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(.caption)
                    .foregroundStyle(AgenticiousStyle.coral)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(AgenticiousStyle.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            UpdateReadyCard()
            ToolUpdateCards()
            if !store.sessionsToResume.isEmpty {
                Button("Resume all interrupted", systemImage: "play.fill", action: store.resumeAll)
                    .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime, fillsWidth: true))
                    .help("Resume interrupted agents across all workspaces")
            }
            Button("Mark all as finished", systemImage: "checkmark.circle", action: store.markAllFinished)
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime, fillsWidth: true))
                .disabled(store.sessionsToFinish.isEmpty)
                .help("Move all done agents across workspaces to History")
        }
        .padding([.horizontal, .bottom], 12)
        .padding(.top, 8)
        .background(AgenticiousStyle.ink)
    }
}

private struct WorkspaceDrag {
    let source: Project
    let target: Project?
    let down: Bool
}

private struct ProjectHeader<Reorder: Gesture>: View {
    @EnvironmentObject private var store: SessionStore
    let group: ProjectGroup
    let projects: [Project]
    let isCollapsed: Bool
    let reorder: Reorder
    let toggle: () -> Void
    @State private var editsCleanup = false

    var body: some View {
        HStack(spacing: 6) {
            if group.project == .none || projects.count < 2 {
                title
                Spacer()
            } else {
                title
                    .highPriorityGesture(reorder)
                    .accessibilityActions { moveActions }
            }

            // Short, so long project names keep their room; the tooltip and VoiceOver say the rest.
            Button { store.composer = Composer(project: group.project, isProjectFixed: true) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus").scaledFont(.system(size: 11, weight: .heavy))
                    Text("Agent")
                }
            }
            .buttonStyle(SummonAgentButtonStyle())
            .fixedSize()
            .tooltip("Summon an agent in \(group.project.name)")
            .accessibilityLabel("Summon agent in \(group.project.name)")
        }
        .padding(.horizontal, 2)
        .contextMenu {
            if group.project != .none, projects.count > 1 {
                moveActions
                Divider()
            }
            if group.isFavorite {
                Button("Remove workspace") { store.removeFavorite(group.project) }
            } else if let path = group.project.path {
                Button("Add workspace") { _ = store.addFavorite(URL(fileURLWithPath: path)) }
            }
            if group.project.path != nil {
                Button("Cleanup commands…") { editsCleanup = true }
            }
        }
        .sheet(isPresented: $editsCleanup) { WorkspaceCleanupSheet(project: group.project) }
    }

    @ViewBuilder
    private var moveActions: some View {
        if let index = projects.firstIndex(of: group.project) {
            if index > 0 {
                Button("Move up") { store.moveWorkspace(group.project, to: projects[index - 1]) }
            }
            if index + 1 < projects.count {
                Button("Move down") { store.moveWorkspace(group.project, to: projects[index + 1]) }
            }
        }
    }

    private var title: some View {
        Button { if !group.sessions.isEmpty { toggle() } } label: {
            HStack(spacing: 6) {
                // Always laid out, even with nothing to fold, so every project name lines up.
                Image(systemName: "chevron.right")
                    .scaledFont(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .frame(width: 12)
                    .opacity(group.sessions.isEmpty ? 0 : 1)
                HStack(spacing: 8) {
                    ProjectSymbol(project: group.project, size: 20)
                        .scaledFont(.system(size: 15, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        if group.project.path == nil {
                            Text("IDEAS & QUESTIONS")
                                .scaledFont(.system(size: 9, weight: .bold, design: .monospaced))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                        }
                        ProjectOwner(project: group.project)
                        Text(group.project.name)
                            .scaledFont(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                }
                if group.project != .none, projects.count > 1 {
                    Spacer(minLength: 0)
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .accessibilityHidden(true).help("Drag to reorder")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(group.project.path ?? "Ideas and questions that don't need a codebase")
    }
}

struct ContinueTaskButton: View {
    @EnvironmentObject private var store: SessionStore
    let session: AgentSession

    var body: some View {
        Button("Continue", systemImage: "text.bubble") { store.continueTask(session) }
            .help("Ask a follow-up in the same conversation.")
    }
}

struct SessionRow: View {
    @Environment(\.statusPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession
    let isSelected: Bool
    var preferences = TaskCardPreferences(.sidebar)
    @State private var isHovered = false

    var body: some View {
        let color = palette.color(session.statusKind)
        VStack(alignment: .leading, spacing: preferences.isCompact ? 4 : 7) {
            Button { store.selection = .session(session.id) } label: {
                TaskCardContent(session: session, fields: preferences.fields, compact: preferences.isCompact, sidebar: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if preferences.fields[.actions], session.hasCardActions {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        branchButton.frame(idealWidth: 80, maxWidth: .infinity, alignment: .leading)
                        rowActions
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 7) {
                        branchButton
                        HStack(spacing: 8) { rowActions }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, preferences.isCompact ? 6 : 10)
        .background(color.opacity(isSelected ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 12))
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(color.opacity(isSelected ? 1 : isHovered ? 0.8 : 0.45), lineWidth: isSelected ? 2 : 1))
        .backgroundTask(session.backgroundTask, isCompact: true)
        .overlay(alignment: .trailing) { selectionPointer(color: color) }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { isHovered = $0 }
        .help(session.displayTitle)
    }

    private func selectionPointer(color: Color) -> some View {
        Path { path in
            path.move(to: .zero)
            path.addQuadCurve(to: CGPoint(x: 10, y: 10), control: CGPoint(x: 1, y: 5))
            path.addQuadCurve(to: CGPoint(x: 10, y: 14), control: CGPoint(x: 14, y: 12))
            path.addQuadCurve(to: CGPoint(x: 0, y: 24), control: CGPoint(x: 1, y: 19))
            path.closeSubpath()
        }
        .fill(color)
        .frame(width: 12, height: 24)
        .offset(x: 12)
        .opacity(isSelected ? 1 : 0)
        .animation(reduceMotion || !isSelected ? nil : .easeOut(duration: 0.15), value: isSelected)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var branchButton: some View {
        if preferences.fields[.branch], let branch = session.worktree {
            Button { store.selection = .session(session.id) } label: {
                BranchLabel(worktree: branch, isRemoved: session.worktreeRemoved).truncationMode(.middle)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var rowActions: some View {
        if session.showsResumeAction {
            Button("Resume", systemImage: "play.fill") { store.resume(session) }
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime))
                .disabled(!session.canResume)
                .help("Reopen this conversation and continue unfinished work.")
        }
        if session.canContinue {
            ContinueTaskButton(session: session)
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.violet))
        }
        if session.isMarkedFinished || session.canMarkFinished {
            Spacer(minLength: 0)
            Button(session.archiveActionTitle, systemImage: session.archiveActionSymbol) {
                store.markFinished(session, finished: !session.isMarkedFinished)
            }
            .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime))
            .disabled(session.isArchiving)
            .help("Keep history and clean up resources. Worktrees with uncommitted changes are preserved.")
        }
    }
}

private extension AgentSession {
    var hasCardActions: Bool { showsResumeAction || isMarkedFinished || canMarkFinished }
}

struct SessionMenu: View {
    @EnvironmentObject private var store: SessionStore
    let session: AgentSession

    var body: some View {
        Button("Rename", systemImage: "pencil") { store.renamingSession = session }
        Button(session.isMarkedFinished ? "Retry archive cleanup" : "Archive agent", systemImage: "archivebox") { store.archive(session) }
            .disabled(session.isArchiving)
        if !session.status.isFinished && !session.isMarkedFinished {
            Button("Mark as ended", systemImage: "stop.circle") { store.markEnded(session) }
                .disabled(session.isArchiving)
                .help("Record that work was stopped or handed off. Archive to stop processes and clean up resources.")
        }
        if session.canEnd {
            Button("End agent", systemImage: "stop.fill") { store.end(session) }
                .help("Mark the work as ended, stop the agent, and clean up its worktree. History is kept.")
        }
        if session.canStop {
            Button("Pause agent") { store.pause(session) }
                .disabled(session.isArchiving)
        } else if session.showsResumeAction {
            Button("Resume") { store.resume(session) }
                .disabled(!session.canResume)
        }
        if session.worktree != nil && !session.worktreeRemoved {
            Button("Delete worktree") { store.deleteWorktree(of: session) }
                .disabled(!session.canDeleteWorktree)
                .help("Stop the agent and resolve pending cleanup first. Git keeps uncommitted changes.")
        }
        Button("Remove", role: .destructive) { store.remove(session) }
            .disabled(session.isArchiving)
    }
}

// MARK: - Overview

private struct OverviewView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.textScale) private var textScale

    /// Cards widen with the text, so the provider badge and the status still fit on one line.
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 320 * textScale), spacing: 16, alignment: .top)] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ControlRoomHero(isEmpty: store.visibleSessions.isEmpty)
                if store.visibleSessions.isEmpty {
                    Label("No agents in your queue. Finished work is saved in History.", systemImage: "sparkles")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                }
                ForEach(store.visibleProjectGroups.filter { !$0.sessions.isEmpty }) { group in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            ProjectLabel(project: group.project, iconSize: 20)
                                .scaledFont(.title3.bold())
                            Rectangle().fill(AgenticiousStyle.violet.opacity(0.25)).frame(height: 1)
                            Text("\(group.sessions.count) AGENTS")
                                .scaledFont(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(group.sessions) { session in
                                Button { store.selection = .session(session.id) } label: {
                                    SessionCard(session: session)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { SessionMenu(session: session) }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}

struct SessionCard: View {
    @Environment(\.statusPalette) private var palette
    @ObservedObject var session: AgentSession
    var preferences = TaskCardPreferences(.home)
    @State private var isHovered = false

    var body: some View {
        let color = palette.color(session.statusKind)
        let shape = RoundedRectangle(cornerRadius: preferences.isCompact ? 12 : 18)
        TaskCardContent(session: session, fields: preferences.fields, compact: preferences.isCompact, sidebar: false)
            .padding(preferences.isCompact ? 10 : 20)
            .background(color.opacity(isHovered ? 0.16 : 0.1), in: shape)
            .background(AgenticiousStyle.panel, in: shape)
            .overlay(shape.stroke(color.opacity(isHovered ? 0.8 : 0.45), lineWidth: 1))
            .shadow(color: color.opacity(isHovered ? 0.14 : 0), radius: 16)
            .backgroundTask(session.backgroundTask, isCompact: preferences.isCompact)
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .help(session.displayTitle)
    }
}

private struct TaskCardContent: View {
    @Environment(\.statusPalette) private var palette
    @ObservedObject var session: AgentSession
    let fields: TaskCardFields
    let compact: Bool
    let sidebar: Bool

    private var small: Bool { sidebar || compact }
    private var spacing: CGFloat { compact ? 4 : sidebar ? 7 : 12 }
    private var status: StatusKind { session.statusKind }
    private var model: String? { fields[.model] ? session.modelSummary : nil }
    private var showsHeader: Bool { fields[.agent] || model != nil || fields[.status] }
    private var showsCount: Bool { fields[.stepCount] && !session.chunks.isEmpty && !session.isOngoing }
    private var showsProgress: Bool { fields[.progress] && (!small || !session.chunks.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if showsHeader { header }
            heading
            progress
            if let attention = session.presentedStatus.attention {
                notice(attention.reason, symbol: attention.symbol, color: palette.foreground(status))
            } else if let summary = session.launchFailureSummary {
                notice(summary, symbol: "exclamationmark.triangle.fill", color: palette.foreground(status))
            }
            if fields[.cleanup], !session.unapprovedCleanup.isEmpty {
                Label { Text("Cleanup pending · \(session.unapprovedCleanup.count)") } icon: { BroomIcon(size: 14) }
                    .scaledFont(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            if let tree = session.worktree { location(tree) }
            if fields[.elapsed] || (!sidebar && showsCount) { footer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dot: some View {
        StatusDot(status: status).accessibilityLabel(status.label)
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                agentLabel.fixedSize()
                Spacer(minLength: 0)
                statusLabel.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                agentLabel
                statusLabel
            }
        }
    }

    @ViewBuilder
    private var agentLabel: some View {
        if fields.agentStyle == .badge {
            AgentBadge(agent: session.agent, detail: model)
        } else if let agentText = fields.agentText(agent: session.agent, model: model) {
            Text(agentText).scaledFont(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        if !fields[.status] {
            dot
        } else if small {
            StatusLabel(status: status, showsWorkingDots: true)
                .foregroundStyle(palette.foreground(status))
                .scaledFont(.system(size: 10, weight: .semibold))
        } else {
            StatusPill(status: status, showsWorkingDots: true)
        }
    }

    private var heading: some View {
        HStack(spacing: 7) {
            if !showsHeader { dot }
            TaskHeading(type: fields[.preset] ? session.displayedTaskType : nil,
                        title: session.displayTitle,
                        details: session.cardDetails, size: small ? .compact : .regular)
        }
    }

    @ViewBuilder
    private var progress: some View {
        if !session.startupSteps.isEmpty {
            if fields[.startup] { StartupProgressView(steps: session.startupSteps, isCompact: small) }
        } else if !session.isOngoing, session.startupPrompt == nil {
            if showsProgress || (sidebar && showsCount) {
                HStack(spacing: 8) {
                    if showsProgress {
                        ChunkStrip(chunks: session.chunks, style: .compact, isRunning: session.isRunning)
                    }
                    if sidebar && showsCount {
                        Text("\(session.completedChunks)/\(session.chunks.count)")
                            .scaledFont(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
            }
            if fields[.steps], !session.chunks.isEmpty {
                ChunkList(chunks: session.chunks, limit: compact ? 2 : 5)
            }
        }
    }

    private func notice(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol)
            .scaledFont(small ? .caption : .callout)
            .foregroundStyle(color)
            .lineLimit(2)
            .help(text)
    }

    @ViewBuilder
    private func location(_ tree: Worktree) -> some View {
        if fields[.worktree] {
            Label(URL(fileURLWithPath: tree.path).lastPathComponent, systemImage: "folder")
                .scaledFont(.caption).foregroundStyle(.secondary)
                .strikethrough(session.worktreeRemoved)
                .lineLimit(1).truncationMode(.middle).help(tree.path)
        }
        if fields[.branch], !(sidebar && fields[.actions] && session.hasCardActions) {
            BranchLabel(worktree: tree, isRemoved: session.worktreeRemoved).truncationMode(.middle)
        }
    }

    private var footer: some View {
        HStack {
            if fields[.elapsed] { Text(session.startedAt, style: .relative) }
            Spacer()
            if !sidebar && showsCount { Text("\(session.completedChunks)/\(session.chunks.count) steps") }
        }
        .scaledFont(.caption)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Menu bar

@MainActor
enum FolderPicker {
    static func choose(startingAt path: String? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Add"
        panel.directoryURL = path.map { URL(fileURLWithPath: $0) }
        NSApp.activateForChildWindow()
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// A small "+ Agent" pill in the app's green, brighter under the pointer.
private struct SummonAgentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hover { isHovered in
            configuration.label
                .scaledFont(.system(size: 12, weight: .bold))
                .foregroundStyle(AgenticiousStyle.ink)
                .padding(.horizontal, 10)
                .scaledFrame(height: 26)
                .background(AgenticiousStyle.lime.opacity(configuration.isPressed ? 0.7 : isHovered ? 1 : 0.85), in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .contentShape(Capsule())
        }
    }

    private struct Hover<Content: View>: View {
        @ViewBuilder let content: (Bool) -> Content
        @State private var isHovered = false

        var body: some View { content(isHovered).onHover { isHovered = $0 } }
    }
}
