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
        @Bindable var draft = session.replyDraft
        VStack(alignment: .leading, spacing: 6) {
            if let attention = session.presentedStatus.attention {
                AttentionLabel(reason: attention.reason, symbol: attention.symbol, kind: session.statusKind)
                    .lineLimit(4)
            }
            VStack(spacing: 0) {
                SnippetEditor(text: $draft.text, placeholder: placeholder, font: .systemFont(ofSize: 14),
                              minHeight: 54, maxHeight: 160, focusOnAppear: session.isComposingFollowUp,
                              onPasteImages: { draft.images += $0 }, onSubmit: send)
                    .padding(.horizontal, 4)
                if !draft.images.isEmpty {
                    ImageAttachmentStrip(images: $draft.images, thumbnailSize: 56)
                }
                if !draft.files.isEmpty { attachments }
                controls
            }
            .background {
                RoundedRectangle(cornerRadius: 16).fill(AgenticiousStyle.panel)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.16)))
            if let attachmentError {
                Label(attachmentError, systemImage: "exclamationmark.triangle").scaledFont(.caption).foregroundStyle(.orange)
            }
            HStack {
                if !session.canReplyInline { Text("Send when the agent is ready.") }
                Spacer()
                Text("**Shift + Return** to add a new line")
            }
            .scaledFont(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var placeholder: String {
        session.isOngoing ? "Send a follow-up…" : "Reply to \(session.agent.displayName)…"
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button(action: attachFiles) {
                Image(systemName: "plus").scaledFont(.system(size: 15, weight: .medium))
                    .frame(width: 32, height: 32).contentShape(Circle())
            }
            .foregroundStyle(.secondary)
            .accessibilityLabel("Attach files").help("Attach files by local path")
            Spacer()
            if session.isComposingFollowUp {
                Button("Cancel") { session.isComposingFollowUp = false }
                    .help("Keep your draft and return to the completed task.")
            }
            ContextMeter(usage: session.contextUsage)
            Button(action: send) {
                Image(systemName: "arrow.up").scaledFont(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canSend ? AgenticiousStyle.ink : Color.secondary)
                    .frame(width: 32, height: 32)
                    .background(canSend ? AgenticiousStyle.lime : Color.white.opacity(0.1), in: Circle())
            }
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel("Send message").help("Send message (Return)")
        }
        .buttonStyle(.plain)
        .padding([.horizontal, .bottom], 8)
    }

    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(session.replyDraft.files, id: \.self) { file in
                    HStack(spacing: 6) {
                        Label(file.lastPathComponent, systemImage: "doc")
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
                        Button("Remove \(file.lastPathComponent)", systemImage: "xmark.circle.fill") {
                            session.replyDraft.remove(file)
                        }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                    .scaledFont(.callout).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(AgenticiousStyle.violet.opacity(0.15), in: Capsule())
                    .help(file.path)
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 6)
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        if panel.runModal() == .OK { session.replyDraft.attach(panel.urls) }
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
