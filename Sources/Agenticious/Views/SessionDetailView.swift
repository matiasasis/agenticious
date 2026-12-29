import AppKit
import SwiftTerm
import SwiftUI

/// The selected agent, embedded in the main window: big title, step boxes, why it needs you, and its live terminal.
struct SessionDetailView: View {
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession
    @Environment(\.textScale) private var textScale
    @State private var showActivity = true

    var body: some View {
        GeometryReader { bounds in
            detail(headerLimit: session.showsReplyBox ? bounds.size.height / 2 : .infinity)
        }
    }

    private func detail(headerLimit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HugUpTo(limit: headerLimit) {
                ScrollView { header }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .background(AgenticiousStyle.panel)

            Divider()

            HStack(spacing: 8) {
                Button(session.isOngoing ? "Conversation" : "Activity", systemImage: "text.bubble") { showActivity = true }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: showActivity, isCompact: true))
                Button("Terminal", systemImage: "terminal") { showActivity = false }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: !showActivity, isCompact: true))
                Spacer()
                let hasQuestion = session.pendingQuestion != nil
                let hasCard = hasQuestion || !session.pendingPermissions.isEmpty
                if hasCard, !showActivity {
                    Button(hasQuestion ? "Answer in Activity" : "Review in Activity",
                           systemImage: hasQuestion ? "questionmark.bubble" : "lock.shield") { showActivity = true }
                        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                } else if !hasCard, session.presentedStatus.requiresSignIn {
                    if showActivity {
                        Button("Open terminal", systemImage: "terminal") { showActivity = false }
                            .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                    }
                } else if !hasCard, !session.canReplyInline,
                          session.presentedStatus.needsAttention || session.presentedStatus == .yourTurn {
                    let title = session.startupPrompt == nil ? "Approve in terminal"
                        : session.startupPrompt?.shellWait != nil ? "Answer in terminal" : "Review startup prompt"
                    Button(title, systemImage: "arrow.right") { showActivity = false }
                        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                }
            }.padding(12).background(AgenticiousStyle.panel)
            if showActivity {
                ActivityView(session: session) { showActivity = false }
            } else if session.terminalView == nil, let task = session.backgroundTask {
                ContentUnavailableView { Label(task, systemImage: "hourglass").scaledFont(.largeTitle.bold()) } description: {
                    Text("The terminal opens once \(session.agent.displayName) is running.").scaledFont(.body)
                }
            } else if session.terminalView == nil {
                ContentUnavailableView { Label("Not running", systemImage: "moon.zzz").scaledFont(.largeTitle.bold()) } description: {
                    Text(session.status.launchFailure == nil
                         ? "Resume to reopen \(session.agent.displayName)'s conversation, with everything it already knows."
                         : "\(session.agent.displayName) didn't start. Try again once what stopped it is fixed.").scaledFont(.body)
                }
            } else {
                TerminalContainer(session: session)
            }
            if session.isMarkedFinished || session.canMarkFinished {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        finishHint
                        Spacer()
                        finishActions
                    }
                    VStack(alignment: .trailing, spacing: 8) {
                        finishHint.frame(maxWidth: .infinity, alignment: .leading)
                        ViewThatFits(in: .horizontal) {
                            HStack { finishActions }
                            VStack(alignment: .trailing) { finishActions }
                        }
                    }
                }
                .padding(14).background(AgenticiousStyle.panel)
            }
        }
        .onChange(of: session.isComposingFollowUp, initial: true) { _, composing in
            if composing { showActivity = true }
        }
        .onChange(of: session.startupPrompt, initial: true) { _, prompt in
            if prompt != nil { showActivity = false }
        }
        .onChange(of: session.pendingQuestion?.toolUseID, initial: true) { _, id in
            if id != nil { showActivity = true }
        }
    }

    private var finishHint: some View {
        Text(session.isMarkedFinished ? "History saved in Finished." : "Finishing stops the agent and cleans up its worktree.")
            .scaledFont(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var finishActions: some View {
        if session.canContinue {
            ContinueTaskButton(session: session)
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
        }
        Button(session.archiveActionTitle, systemImage: session.archiveActionSymbol) {
            store.markFinished(session, finished: !session.isMarkedFinished)
        }
        .buttonStyle(AgenticiousButtonStyle())
        .disabled(session.isArchiving)
        .help("Keep history and clean up resources. Worktrees with uncommitted changes are preserved.")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            TaskHeading(type: session.displayedTaskType, task: session.task, size: .large)
                .textSelection(.enabled)

            if textScale == 1 {
                HStack(spacing: 12) { summary; actions; Spacer(); location }
            } else {
                // Larger text: the row wraps rather than make this view wider than its column, which would push
                // everything under it, a permission card included, past the column's left edge.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        summary; actions
                        HStack(spacing: 12) { location }.frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .trailing)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) { summary; actions }
                        HStack(spacing: 12) { location }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) { summary }
                        HStack(spacing: 12) { actions }
                        HStack(spacing: 12) { location }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) { summary }
                        VStack(alignment: .leading, spacing: 8) { actions }
                        HStack(spacing: 12) { location }
                    }
                }
            }

            if !session.pullRequests.isEmpty {
                PullRequestLinks(references: session.pullRequests).id(session.id)
            }
            CleanupTaskList(session: session)

            if !session.isOngoing, !session.startupSteps.isEmpty {
                StartupProgressView(steps: session.startupSteps)
            } else if !session.isOngoing, session.backgroundTask == nil, session.startupPrompt == nil, session.status.launchFailure == nil {
                ChunkStrip(chunks: session.chunks, style: .expanded, isRunning: session.isRunning)
            }
            if let task = session.backgroundTask {
                BackgroundTaskLabel(task: task)
            } else {
                statusBanner
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var summary: some View {
        AgentBadge(agent: session.agent, detail: session.modelSummary)
            // Larger text fills this row sooner; the branch and the folder give way before the provider's name.
            .layoutPriority(textScale > 1 ? 1 : 0)
        StatusPill(status: session.statusKind)
            .fixedSize()
        if !session.isOngoing, !session.chunks.isEmpty {
            Text("\(session.completedChunks)/\(session.chunks.count) steps")
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    @ViewBuilder
    private var actions: some View {
        if session.isOngoing && !session.isMarkedFinished {
            Button(session.isArchiving ? "Ending session…" : "End session", systemImage: "stop.circle") { store.endSession(session) }
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime))
                .disabled(!session.canEndSession)
                .help("Save this conversation in History. Worktrees with uncommitted changes are preserved.")
        } else {
            Button(session.isArchiving ? "Archiving…" : "Archive", systemImage: "archivebox") { store.archive(session) }
                .buttonStyle(PillButtonStyle())
                .disabled(session.isArchiving)
                .help(session.isArchiving ? "Archiving…" : "Stop the agent, clean up its worktree, and archive its history.")
        }
        if session.canStop && !session.isOngoing {
            Button("Pause", systemImage: "pause.fill") { store.pause(session) }
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.coral))
                .disabled(session.isArchiving)
                .help("Stop the process but keep its conversation and worktree. Resume continues where it left off.")
        }
        if session.canEnd {
            Button("End agent", systemImage: "stop.fill") { store.end(session) }
                .buttonStyle(PillButtonStyle(tint: .red))
                .help("Mark the work as ended, stop the agent, and clean up its worktree. History is kept.")
        }
        if session.showsResumeAction {
            let retries = session.status.launchFailure != nil
            Button(retries ? "Try again" : "Resume", systemImage: retries ? "arrow.clockwise" : "play.fill") { store.resume(session) }
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.lime))
                .disabled(!session.canResume)
                .help(retries ? "Start the agent again after fixing what stopped it." : "Reopen this conversation and continue unfinished work.")
        }
    }

    @ViewBuilder
    private var location: some View {
        if let worktree = session.worktree { BranchLabel(worktree: worktree, isRemoved: session.worktreeRemoved) }
        ProjectLabel(project: session.project, title: session.project.path ?? "No project")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.head)
    }

    @ViewBuilder
    private var statusBanner: some View {
        let kind = session.statusKind
        switch session.presentedStatus {
        case .needsYou, .signInRequired, .permissionRequired:
            if let attention = session.presentedStatus.attention {
                Banner(kind: kind, text: attention.reason, systemImage: attention.symbol)
            }
        case .waiting:
            Banner(kind: kind, text: "\(session.agent.displayName) has background work or a scheduled wakeup. No input needed.",
                   systemImage: "clock")
        case .yourTurn:
            let message = session.isOngoing ? "Continue whenever you like."
                : "\(session.agent.displayName) replied and is waiting for your next message."
            Banner(kind: kind, text: message, systemImage: "text.bubble")
        case let .done(summary):
            Banner(kind: kind, text: summary ?? "The agent marked the task complete.", systemImage: "checkmark.seal.fill")
        case let .ended(reason):
            Banner(kind: kind, text: reason, systemImage: "stop.circle.fill")
        case .notStarted:
            Banner(kind: kind, text: session.launchFailureSummary ?? "", systemImage: "exclamationmark.triangle.fill")
        case let .exited(code):
            Banner(kind: kind, text: "The agent process ended (code \(code.map(String.init) ?? "?")).",
                   systemImage: "stop.circle")
        case .paused:
            Banner(kind: kind, text: "You paused this agent. Resume to continue where it left off, or End agent to clean up.",
                   systemImage: "pause.circle")
        case .interrupted:
            Banner(kind: kind, text: session.isMarkedFinished
                   ? "This agent was interrupted. Resume to continue where it left off."
                   : "Agenticious closed while this agent was running. Resume to continue, or Archive to put it away.",
                   systemImage: "pause.circle")
        default:
            EmptyView()
        }
    }
}

private struct Banner: View {
    @Environment(\.statusPalette) private var palette
    let kind: StatusKind
    let text: String
    let systemImage: String

    var body: some View {
        Label {
            Text(kind.label).fontWeight(.semibold) + Text(" · ") + Text(text)
        } icon: {
            Image(systemName: systemImage)
        }
        .scaledFont(.callout)
        .foregroundStyle(palette.foreground(kind))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.color(kind).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// An agent's terminal. SwiftTerm's font setter soft-resets the emulator: it would show a caret the CLI had hidden
/// and drop its cursor-key mode, so a text size change puts both back.
final class AgentTerminalView: LocalProcessTerminalView {
    private var caretHidden = false

    override func showCursor(source: Terminal) {
        caretHidden = false
        super.showCursor(source: source)
    }

    override func hideCursor(source: Terminal) {
        caretHidden = true
        super.hideCursor(source: source)
    }

    /// Does nothing at the size it already has, which at the normal text size is always.
    func setFontSize(_ size: CGFloat) {
        guard font.pointSize != size else { return }
        let emulator = getTerminal()
        let (hidden, applicationCursor) = (caretHidden, emulator.applicationCursor)
        font = .monospacedSystemFont(ofSize: size, weight: .regular)
        emulator.applicationCursor = applicationCursor
        if hidden { emulator.hideCursor() }
        // The setter sizes the grid from the full width; this takes the scroller off again.
        setFrameSize(frame.size)
    }
}

/// Hosts the session's long-lived terminal view. The view is owned by the session, so switching agents
/// in the sidebar re-attaches to the same running process instead of starting a new one.
struct TerminalContainer: NSViewRepresentable {
    @ObservedObject var session: AgentSession
    @Environment(\.textScale) private var textScale

    func makeNSView(context: Context) -> PaddedTerminalHost {
        PaddedTerminalHost()
    }

    func updateNSView(_ container: PaddedTerminalHost, context: Context) {
        guard let terminal = session.terminalView else { return }
        // The terminal outlives this view, so one started at another text size catches up when it is shown.
        terminal.setFontSize(NSFont.systemFontSize * textScale)
        terminal.apply(context.environment.appTheme.palette.terminal)
        container.layer?.backgroundColor = terminal.nativeBackgroundColor.cgColor
        guard terminal.superview !== container else { return }

        // Resuming swaps in a new terminal; drop the one whose process ended.
        container.subviews.forEach { $0.removeFromSuperview() }
        container.addSubview(terminal)
        container.needsLayout = true
        DispatchQueue.main.async { terminal.window?.makeFirstResponder(terminal) }
    }
}

/// Insets the terminal from the pane edges and fills the margin with the terminal's background,
/// so the text gets breathing room without a visible seam.
final class PaddedTerminalHost: NSView {
    private let padding = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 8)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        let inner = NSRect(
            x: padding.left, y: padding.bottom,
            width: max(0, bounds.width - padding.left - padding.right),
            height: max(0, bounds.height - padding.top - padding.bottom)
        )
        subviews.forEach { $0.frame = inner }
    }
}
