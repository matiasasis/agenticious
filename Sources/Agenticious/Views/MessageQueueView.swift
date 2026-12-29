import SwiftUI

/// The messages waiting for the agent's turn to end, above the reply box.
struct MessageQueueView: View {
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession
    @State private var isOpen = true
    @Environment(\.textScale) private var textScale

    private var title: String {
        session.queue.count == 1 ? "1 queued message" : "\(session.queue.count) queued messages"
    }

    /// Why nothing is moving, when that isn't simply because the agent is still working.
    private var note: String? {
        if session.status.requiresSignIn { return "These wait until you sign in and the agent finishes its turn." }
        if let problem = session.queueProblem { return problem }
        if !session.isRunning { return "These go out once you resume the agent and it finishes its turn." }
        return session.presentedStatus.needsAttention ? "These wait until you answer the agent." : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { isOpen.toggle() } label: {
                    Label(title, systemImage: isOpen ? "chevron.down" : "chevron.right").contentShape(Rectangle())
                }
                .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
                Spacer()
                Button("Clear all") {
                    session.queue = []
                    session.queueProblem = nil
                }
                .foregroundStyle(.secondary).help("Remove every queued message (⌥⌘⌫)")
                .keyboardShortcut(.delete, modifiers: [.command, .option])
            }
            .buttonStyle(.plain).scaledFont(.callout)
            .padding(.horizontal, 14).padding(.vertical, 8)
            if let note {
                Text(note).scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if isOpen {
                Divider()
                // One line each, so a few need no scrolling.
                if session.queue.count <= 4 {
                    rows
                } else {
                    HugUpTo(limit: 160 * textScale) { ScrollView { rows } }
                }
            }
            Divider()
        }
        .background(AgenticiousStyle.panel)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(session.queue) { message in
                row(message)
                if message.id != session.queue.last?.id { Divider().padding(.leading, 14) }
            }
        }
    }

    private func row(_ message: QueuedMessage) -> some View {
        HStack(spacing: 10) {
            Circle().fill(AgenticiousStyle.violet).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(verbatim: message.summary).scaledFont(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                .help(String(message.message.prefix(600)))
            if !message.images.isEmpty || !message.files.isEmpty {
                Image(systemName: "paperclip").scaledFont(.caption).foregroundStyle(.secondary).accessibilityLabel("Has attachments")
            }
            Spacer(minLength: 8)
            Group {
                Button("Delete", systemImage: "trash") { remove(message) }.help("Delete this message")
                Button("Edit", systemImage: "pencil") {
                    remove(message)
                    session.replyDraft.restore(message)
                }
                .help("Move this message back to the reply box")
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            Button("Send now") { store.sendQueued(message.id, to: session) }
                .disabled(session.status.requiresSignIn)
                .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.violet))
                .help("\(session.agent.displayName) reads it at its next step, without stopping its work")
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
    }

    private func remove(_ message: QueuedMessage) {
        session.queue.removeAll { $0.id == message.id }
        session.queueProblem = nil
    }
}
