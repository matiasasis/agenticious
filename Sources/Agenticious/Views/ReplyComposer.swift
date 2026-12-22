import SwiftUI

struct AttentionLabel: View {
    @Environment(\.statusPalette) private var palette
    let reason: String
    let symbol: String
    let kind: StatusKind

    var body: some View {
        Label(reason, systemImage: symbol)
            .scaledFont(.system(size: 14, weight: .semibold))
            .foregroundStyle(palette.foreground(kind))
    }
}

struct ReplyComposer: View {
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession

    @State private var attachmentError: String?

    private var canSend: Bool { session.canReplyInline && !session.replyDraft.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let attention = session.presentedStatus.attention {
                AttentionLabel(reason: attention.reason, symbol: attention.symbol, kind: session.statusKind)
                    .lineLimit(4).padding(.horizontal, 14).padding(.top, 10)
            }
            MessageComposer(draft: session.replyDraft, voiceOverLabel: "Reply", placeholder: placeholder,
                            focusOnAppear: session.isComposingFollowUp, isFlat: true, onSubmit: send) {
                if !session.canReplyInline {
                    Text("Send when the agent is ready.").scaledFont(.caption).foregroundStyle(.secondary)
                }
                if session.isComposingFollowUp {
                    Button("Cancel") { session.isComposingFollowUp = false }
                        .help("Keep your draft and return to the completed task.")
                }
                ContextMeter(usage: session.contextUsage)
                ComposerSendButton(label: "Send message", isEnabled: canSend, action: send)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            if let attachmentError {
                Label(attachmentError, systemImage: "exclamationmark.triangle").scaledFont(.caption).foregroundStyle(.orange)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
        }
        .background(Color.black.opacity(0.3))
        .overlay(alignment: .top) { Divider() }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var placeholder: String {
        "Message \(session.agent.displayName) — Shift + Return for a new line"
    }

    private func send() {
        guard canSend else { return }
        do {
            try session.replyDraft.submit { try store.reply($0, images: session.replyDraft.images, to: session) }
            attachmentError = nil
        } catch {
            attachmentError = "Couldn’t save the attached images. " + error.localizedDescription
        }
    }
}

private struct ContextMeter: View {
    let usage: ContextUsage?

    private var label: String {
        guard let usage else { return "Context usage unavailable" }
        return "\(Int(usage.percent.rounded()))% of context used"
    }

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.22), lineWidth: 2)
            if let usage {
                Circle().trim(from: 0, to: usage.percent / 100)
                    .stroke(AgenticiousStyle.usageColor(usedPercent: usage.percent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            } else {
                Image(systemName: "questionmark").scaledFont(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityElement(children: .ignore).accessibilityLabel(label).help(label)
    }
}
