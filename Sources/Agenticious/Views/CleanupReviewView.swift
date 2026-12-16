import SwiftUI

struct CleanupReviewView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.textScale) private var scale
    let review: CleanupReview
    @State private var selected: Set<CleanupReview.Choice>

    init(review: CleanupReview) {
        self.review = review
        _selected = State(initialValue: review.choices)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Review cleanup", systemImage: "checklist")
                .scaledFont(.title2.bold())
            Text("Selected commands run on your Mac outside the agent’s sandbox. Deferred commands stay in Cleanup. Approved and workspace commands still run.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(review.sessions) { session in
                        let tasks = session.unapprovedCleanup.filter { review.choices.contains(.init(session, $0)) }
                        if !tasks.isEmpty {
                            CleanupHeading(session: session)
                            ForEach(tasks) { task in
                                let choice = CleanupReview.Choice(session, task)
                                Toggle(isOn: Binding(get: { selected.contains(choice) }, set: { checked in
                                    if checked { selected.insert(choice) } else { selected.remove(choice) }
                                })) {
                                    CleanupCommand(task: task)
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(maxHeight: 320)
            Text("\(selected.count) of \(review.choices.count) selected")
                .scaledFont(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Divider()
            HStack {
                Button("Cancel") { store.cleanupReview = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if review.action != .retry {
                    Button("Finish without cleanup") { store.resolveCleanup(review, approving: []) }
                        .help("Defer pending commands. Approved and workspace commands still run.")
                }
                Button(review.action == .retry ? "Approve & retry" : "Approve & finish") {
                    store.resolveCleanup(review, approving: selected)
                }
                .buttonStyle(AgenticiousButtonStyle())
                .disabled(selected.isEmpty)
            }
            .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
        }
        .padding(24)
        .frame(width: 620 * min(scale, 1.4))
        .background(AgenticiousStyle.ink)
    }
}

struct CleanupButton: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = store.cleanupProgress
        let count = progress?.remaining ?? store.cleanupCount
        let selected = store.selection == .cleanup
        if count > 0 || selected || progress != nil || store.isCleaningUp {
            Button(action: store.showCleanup) {
                label(count)
                    .foregroundStyle(selected ? AgenticiousStyle.lime : .orange)
                    .background(AgenticiousStyle.panel)
                    .overlay {
                        if let progress {
                            label(count)
                                .environment(\.colorScheme, .light)
                                .foregroundStyle(AgenticiousStyle.ink)
                                .background(.orange)
                                .mask {
                                    Rectangle()
                                        .scaleEffect(x: progress.fractionRemaining, anchor: .leading)
                                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: count)
                                }
                                .accessibilityHidden(true)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(progress.map { "\(count) of \($0.total) remaining" } ?? "\(count)")
        }
    }

    private func label(_ count: Int) -> some View {
        HStack(spacing: 12) {
            Label("Cleanup", systemImage: "checklist")
            if store.isCleaningUp {
                ProgressView().controlSize(.small).accessibilityLabel("Cleaning up")
            }
            Spacer()
            Text("\(count)").monospacedDigit()
        }
        .scaledFont(.callout.weight(.semibold))
        .padding(14)
    }
}

struct CleanupInbox: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Cleanup").scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                if store.isCleaningUp {
                    ProgressView().controlSize(.small).accessibilityLabel("Cleaning up")
                }
                Spacer()
                Button("Back", systemImage: "arrow.left", action: store.leaveCleanup)
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                if !store.cleanupSessions.isEmpty {
                    let choices = store.cleanupChoices
                    Button("Approve and run") { store.approveAllCleanup(choices) }
                        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                        .disabled(choices.isEmpty || store.cleanupProgress != nil)
                }
            }
            if store.cleanupSessions.isEmpty {
                ContentUnavailableView("Cleanup is up to date", systemImage: "checkmark.circle")
            } else {
                Text("Review every command first. **Approve and run** applies across workspaces. Commands run on your Mac outside the agent’s sandbox. Archived commands and retries run in the background. Others wait until their agents finish.")
                    .foregroundStyle(.secondary)
                    // A fixed height at the split view’s minimum width can push both columns offscreen.
                    .layoutPriority(1)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(store.projectGroups) { group in
                            let sessions = group.sessions.filter { !$0.cleanupForReview.isEmpty }
                            if !sessions.isEmpty {
                                ProjectLabel(project: group.project)
                                    .scaledFont(.headline)
                                ForEach(sessions) { session in
                                    CleanupSessionCard(session: session)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(24)
    }
}

private struct CleanupSessionCard: View {
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CleanupHeading(session: session)
                Spacer()
                Text(session.isMarkedFinished ? "Archived" : "On finish")
                    .scaledFont(.caption.weight(.semibold))
                    .foregroundStyle(AgenticiousStyle.violet)
            }
            if session.cleanupWorktreeMissing {
                Label(missingWorktreeNotice, systemImage: "exclamationmark.triangle")
                    .scaledFont(.callout).foregroundStyle(.orange)
            }
            ForEach(session.cleanupForReview) { task in
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        CleanupCommand(task: task).frame(minWidth: 260)
                        actions(task)
                    }
                    VStack(alignment: .leading) {
                        CleanupCommand(task: task)
                        actions(task)
                    }
                }
            }
        }
        .disabled(!session.canReviewCleanup)
        .padding(16)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private var missingWorktreeNotice: String {
        if let original = session.worktree, session.cleanupForReview.allSatisfy({ $0.scratchWorktreeFolder(original: original) != nil }) {
            return "Original worktree removed. Cleanup checks whether the temporary worktrees are already gone."
        }
        return "Worktree removed. Commands run in an empty temporary folder."
    }

    private func actions(_ task: CleanupTask) -> some View {
        HStack {
            Button("Discard") {
                store.discardCleanup(task, in: session)
            }
            .help("Forget this item without running it. The last item releases an archived task’s clean worktree.")
            .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            Button(task.isApproved ? "Retry" : session.isMarkedFinished ? "Approve & run" : "Approve") {
                store.approveOrRetry(task, in: session)
            }
            .buttonStyle(AgenticiousButtonStyle(isCompact: true))
        }
        .fixedSize()
    }
}

private struct CleanupHeading: View {
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: session.task).scaledFont(.headline).lineLimit(2)
            Text(verbatim: PermissionText.visible(session.directory.path))
                .scaledFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct CleanupCommand: View {
    let task: CleanupTask

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: PermissionText.visible(task.title, prose: true))
                .scaledFont(.callout.weight(.semibold)).foregroundStyle(.primary)
            Text(verbatim: PermissionText.visible(task.command))
                .scaledFont(.system(size: 12, design: .monospaced))
                .foregroundStyle(AgenticiousStyle.lime)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let failure = task.failureMessage {
                Text(verbatim: failure).scaledFont(.caption).foregroundStyle(AgenticiousStyle.coral)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.09)))
    }
}
